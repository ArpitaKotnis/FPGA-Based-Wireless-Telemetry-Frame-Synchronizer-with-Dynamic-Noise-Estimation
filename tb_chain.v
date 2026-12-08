`timescale 1ns/1ps
// Full RTL chain: mic model -> i2s_rx -> audio_frontend -> audio_core -> FIFO.
// The receiver runs with CLK_DIV = 2 (same logic, faster simulation); the audio samples and
// all expected results are identical to the design's 50 MHz / CLK_DIV = 49 timing.
// Checks each stage against the golden model:
//   - every i2s sample equals the mic sample (in order)
//   - every front-end output equals the golden envelope (in order)
//   - audio_core: accepted frames, lock count, FIFO bytes
module tb_chain;
    localparam integer N_AUD = 19200;
    localparam integer N_ENV = 960;
    localparam integer N_OK  = 2;
    localparam integer N_BYTES = 4;

    reg clk = 0;
    always #10 clk = ~clk;
    reg rst = 1'b1;

    // ---------------- mic model ----------------
    reg [15:0] aud [0:N_AUD-1];
    reg [15:0] env_exp [0:N_ENV-1];
    reg [7:0]  bytes_exp [0:N_BYTES-1];
    reg        mic_en = 1'b0;
    reg        sd = 1'b0;
    reg [5:0]  mic_k;
    reg        ws_last;
    integer    mic_frame;
    reg [23:0] mic_word;
    wire       sck, ws;

    always @(negedge sck) begin
        #1;
        if (mic_en) begin
            if (ws != ws_last) begin
                mic_k = 6'd0;
                if (ws == 1'b0) begin
                    mic_word  = {aud[mic_frame % N_AUD], 8'h00};
                    mic_frame = mic_frame + 1;
                end
            end else
                mic_k = mic_k + 1'b1;
            ws_last = ws;
            sd = (ws == 1'b0 && mic_k >= 6'd1 && mic_k <= 6'd24) ? mic_word[24 - mic_k] : 1'b0;
        end else begin
            ws_last = ws;
            mic_k   = 6'd0;
        end
    end

    // ---------------- receiver ----------------
    wire               i2s_sv;
    wire signed [15:0] i2s_s;
    i2s_rx #(.CLK_DIV(2), .HIGH(1)) u_i2s (
        .clk(clk), .rst(rst), .sd(sd), .sck(sck), .ws(ws),
        .sample_valid(i2s_sv), .sample_out(i2s_s)
    );

    // ---------------- front end ----------------
    wire               fe_ov;
    wire signed [15:0] fe_s;
    audio_frontend u_fe (
        .clk(clk), .rst(rst), .in_valid(i2s_sv), .in_sample(i2s_s),
        .out_valid(fe_ov), .out_sample(fe_s)
    );

    // ---------------- core ----------------
    wire ready, overrun, fifo_empty, fifo_full, fifo_overflow;
    wire [7:0] fifo_rd_data, ok_count, bs_count, bc_count, frame_id;
    wire [4:0] fifo_count;
    reg  fifo_rd_en = 1'b0;
    audio_core u_core (
        .clk(clk), .rst(rst),
        .env_valid(fe_ov), .env_in(fe_s),
        .ready(ready), .overrun(overrun),
        .fifo_rd_en(fifo_rd_en), .fifo_rd_data(fifo_rd_data),
        .fifo_empty(fifo_empty), .fifo_full(fifo_full),
        .fifo_count(fifo_count), .fifo_overflow(fifo_overflow),
        .ok_count(ok_count), .bad_start_count(bs_count), .bad_crc_count(bc_count),
        .fsm_lock(), .frame_id(frame_id)
    );

    // ---------------- checks ----------------
    integer n_i2s, n_fe, errs_i2s, errs_fe, locks, i, errs_fifo;
    reg [15:0] exp_s;

    always @(posedge clk) if (!rst) begin
        if (i2s_sv && n_i2s < N_AUD) begin
            exp_s = aud[n_i2s];
            if (i2s_s !== $signed(exp_s)) begin
                errs_i2s = errs_i2s + 1;
                if (errs_i2s <= 5) $display("[I2S] sample %0d: got %h expected %h", n_i2s, i2s_s, exp_s);
            end
            n_i2s = n_i2s + 1;
        end
        if (fe_ov && n_fe < N_ENV) begin
            exp_s = env_exp[n_fe];
            if (fe_s !== $signed(exp_s)) begin
                errs_fe = errs_fe + 1;
                if (errs_fe <= 5) $display("[FE] envelope %0d: got %0d expected %0d", n_fe, fe_s, $signed(exp_s));
            end
            n_fe = n_fe + 1;
        end
    end

    initial begin
        $readmemh("chain_audio.hex", aud);
        $readmemh("chain_env.hex", env_exp);
        $readmemh("chain_bytes.hex", bytes_exp);
        n_i2s = 0; n_fe = 0; errs_i2s = 0; errs_fe = 0; errs_fifo = 0;
        mic_frame = 1; mic_word = {aud[0], 8'h00}; mic_k = 0; ws_last = 0;
        repeat (5) @(posedge clk);
        rst = 1'b0;
        mic_en = 1'b1;                       // enabled as reset releases, before the first SCK fall

        // run until every envelope sample has been produced and the core has finished
        wait (n_fe == N_ENV);
        repeat (1000) @(posedge clk);            // the last envelope is at the end of the stream; let the core finish

        // read the FIFO
        for (i = 0; i < N_BYTES; i = i + 1) begin
            @(negedge clk);
            if (fifo_rd_data !== bytes_exp[i]) begin
                errs_fifo = errs_fifo + 1;
                $display("[FIFO] byte %0d: got %h expected %h", i, fifo_rd_data, bytes_exp[i]);
            end
            fifo_rd_en = 1'b1;
            @(negedge clk);
            fifo_rd_en = 1'b0;
        end
        @(negedge clk);

        $display("\n=== full RTL chain: mic -> i2s_rx -> audio_frontend -> audio_core -> FIFO ===");
        $display("[CHECK] i2s samples  %0d of %0d, mismatches %0d", n_i2s, N_AUD, errs_i2s);
        $display("[CHECK] envelopes    %0d of %0d, mismatches %0d", n_fe, N_ENV, errs_fe);
        $display("[CHECK] accepted frames %0d (expected %0d), frame_id (locks) %0d (expected %0d)",
                 ok_count, N_OK, frame_id, N_OK);
        $display("[CHECK] bad_start %0d, bad_crc %0d (expected 0, 0)", bs_count, bc_count);
        $display("[CHECK] FIFO byte mismatches %0d, empty after read %0d (expected 1), overflow %0d, overrun %0d",
                 errs_fifo, fifo_empty, fifo_overflow, overrun);
        if (n_i2s == N_AUD && n_fe == N_ENV && errs_i2s == 0 && errs_fe == 0 &&
            ok_count == N_OK && frame_id == N_OK && bs_count == 0 && bc_count == 0 &&
            errs_fifo == 0 && fifo_empty && !fifo_overflow && !overrun)
            $display("[RESULT] PASS - the full chain reproduces the golden model at every stage");
        else
            $display("[RESULT] FAIL");
        $finish;
    end

    initial begin
        #1;
        // expected envelope values are loaded into env_exp (the same file as chain_env.hex)
    end
endmodule
