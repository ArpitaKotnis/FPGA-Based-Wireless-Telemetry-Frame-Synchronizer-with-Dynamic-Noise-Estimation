`timescale 1ns/1ps

// Testbench for i2s_rx with an INMP441 model.
// The mic model drives SD on the falling edge of SCK (one clock after it, so WS is settled),
// counts the SCK cycles since the last WS change, and sends 24 bits MSB first in the left slot.
// Its word is {16-bit sample, 8'h00}, so the receiver should recover the 16-bit sample exactly.

module tb_i2s_rx;

    localparam integer N_FRAMES = 12;

    reg clk = 0;
    always #10 clk = ~clk;                 // 50 MHz

    reg  rst;
    wire sck, ws, sample_valid;
    wire signed [15:0] sample_out;
    reg  sd;

    i2s_rx dut (
        .clk(clk), .rst(rst), .sd(sd),
        .sck(sck), .ws(ws), .sample_valid(sample_valid), .sample_out(sample_out)
    );

    // ---------------- expected samples ----------------
    reg signed [15:0] words [0:N_FRAMES-1];

    // ---------------- mic model ----------------
    reg [5:0]  mic_k;
    reg        ws_last;
    integer    mic_frame;
    reg [23:0] mic_word;

    reg mic_en = 1'b0;                     // off during reset: sck goes X->0 at time 0, which is not a real edge
    always @(negedge sck) begin
        #1;
        if (mic_en) begin
        if (ws != ws_last) begin
            mic_k = 6'd0;
            if (ws == 1'b0) begin
                mic_word  = {words[mic_frame % N_FRAMES], 8'h00};
                mic_frame = mic_frame + 1;
            end
        end else begin
            mic_k = mic_k + 1'b1;
        end
        ws_last = ws;
        if (ws == 1'b0 && mic_k >= 6'd1 && mic_k <= 6'd24)
            sd = mic_word[24 - mic_k];
        else
            sd = 1'b0;
        end else begin
            ws_last = ws;
            mic_k   = 6'd0;
        end
    end

    // ---------------- checks ----------------
    integer n_got, errors, last_t, t_now, spacing_bad;
    integer spacing_sum;
    reg signed [15:0] exp_v;

    always @(posedge clk) begin
        if (rst) begin
            // nothing
        end else if (sample_valid) begin
            t_now = $time;
            exp_v = words[n_got % N_FRAMES];
            if (sample_out !== exp_v) begin
                errors = errors + 1;
                if (errors <= 5)
                    $display("[MISMATCH] frame %0d: got %h expected %h", n_got, sample_out, exp_v);
            end
            if (n_got > 0) begin
                spacing_sum = spacing_sum + (t_now - last_t);
                if ((t_now - last_t) != 3136*20) spacing_bad = spacing_bad + 1;   // $time is in ns, clock is 20 ns
            end
            last_t = t_now;
            n_got = n_got + 1;
        end
    end

    initial begin
        words[0]=16'h1234; words[1]=16'h8001; words[2]=16'h7FFF; words[3]=16'h8000;
        words[4]=16'h0000; words[5]=16'hFFFF; words[6]=16'h00FF; words[7]=16'h4321;
        words[8]=16'hABCD; words[9]=16'h0100; words[10]=16'hFE00; words[11]=16'h5A5A;

        n_got = 0; errors = 0; spacing_bad = 0; spacing_sum = 0; mic_k = 0; ws_last = 0;
        sd = 0; last_t = 0;
        mic_word  = {words[0], 8'h00};     // frame 0 is loaded here; WS is already low at reset
        mic_frame = 1;
        rst = 1'b1;
        repeat (5) @(posedge clk);
        rst = 1'b0;
        #200 mic_en = 1'b1;               // before the first SCK falling edge (570 ns)

        // N_FRAMES frames of 64 SCK cycles of 49 clocks each, plus margin
        repeat (N_FRAMES * 64 * 49 + 500) @(posedge clk);

        $display("\n=== i2s_rx vs INMP441 model ===");
        $display("[CHECK] samples received: %0d (expected about %0d)", n_got, N_FRAMES);
        $display("[CHECK] value mismatches: %0d", errors);
        if (n_got > 1)
            $display("[CHECK] sample period: %0d clocks (expected 3136 = 49 x 64); off-period count %0d",
                     spacing_sum/(n_got-1)/20, spacing_bad);
        if (n_got >= N_FRAMES - 1 && errors == 0 && spacing_bad == 0)
            $display("[RESULT] PASS");
        else
            $display("[RESULT] FAIL");
        $finish;
    end

endmodule
