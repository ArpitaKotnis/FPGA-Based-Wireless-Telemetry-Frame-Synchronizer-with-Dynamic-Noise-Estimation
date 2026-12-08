`timescale 1ns/1ps

// Compares audio_frontend with the bit-exact Python model (gen_fe.py).
//   fe_in.hex   8000 microphone samples
//   fe_out.hex  400 expected envelope samples (one per 20 inputs)

module tb_audio_frontend;

    localparam integer N_IN  = 8000;
    localparam integer N_OUT = 400;

    reg clk = 0;
    always #5 clk = ~clk;

    reg                 rst, in_valid;
    reg  signed [15:0]  in_sample;
    wire                out_valid;
    wire signed [15:0]  out_sample;

    audio_frontend dut (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_sample(in_sample),
        .out_valid(out_valid), .out_sample(out_sample)
    );

    reg [15:0] xin  [0:N_IN-1];
    reg [15:0] yexp [0:N_OUT-1];

    integer n_got, mism, i, first_bad;
    reg signed [15:0] got_val, exp_val;

    always @(negedge clk) begin
        if (out_valid) begin
            got_val = out_sample;
            exp_val = yexp[n_got];
            if (got_val !== exp_val) begin
                mism = mism + 1;
                if (first_bad < 0) first_bad = n_got;
                if (mism <= 5)
                    $display("[MISMATCH] output %0d: rtl=%0d expected=%0d", n_got, got_val, exp_val);
            end
            n_got = n_got + 1;
        end
    end

    initial begin
        $readmemh("fe_in.hex", xin);
        $readmemh("fe_out.hex", yexp);

        n_got = 0; mism = 0; first_bad = -1;
        rst = 1'b1; in_valid = 1'b0; in_sample = 16'sd0;
        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        for (i = 0; i < N_IN; i = i + 1) begin
            @(negedge clk);
            in_sample = xin[i];
            in_valid  = 1'b1;
            @(negedge clk);
            in_valid  = 1'b0;
        end
        repeat (10) @(posedge clk);

        $display("\n=== audio_frontend vs Python golden model ===");
        $display("[CHECK] outputs produced: %0d (expected %0d)", n_got, N_OUT);
        $display("[CHECK] mismatches: %0d", mism);
        if (n_got == N_OUT && mism == 0)
            $display("[RESULT] PASS - bit-exact with the Python model");
        else
            $display("[RESULT] FAIL (first mismatch at output %0d)", first_bad);
        $finish;
    end

endmodule
