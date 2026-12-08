`timescale 1ns/1ps
// Integration test for audio_core against the golden model (gen_core.py).
// Feeds the envelope stream from env_b.hex one sample every GAP clocks and checks:
//   - the FIFO bytes, in order, equal the payloads of the accepted frames
//   - ok / bad_start / bad_crc counts equal the golden verdicts
//   - frame_id (every lock the FSM accepted) equals the golden lock count
//   - no overrun, no FIFO overflow
module tb_audio_core_b;
    localparam integer N_TICKS  = 3013;
    localparam integer N_BYTES  = 6;
    localparam integer EXP_OK   = 3;
    localparam integer EXP_BS   = 0;
    localparam integer EXP_BC   = 0;
    localparam integer EXP_LOCK = 3;
    localparam integer GAP      = 260;

    reg clk = 0;
    always #10 clk = ~clk;                       // 50 MHz

    reg                rst;
    reg                env_valid;
    reg  signed [15:0] env_in;
    reg                fifo_rd_en;
    wire               ready, overrun;
    wire [7:0]         fifo_rd_data;
    wire               fifo_empty, fifo_full, fifo_overflow;
    wire [4:0]         fifo_count;
    wire [7:0]         ok_count, bad_start_count, bad_crc_count, frame_id;
    wire               fsm_lock;

    audio_core dut (
        .clk(clk), .rst(rst),
        .env_valid(env_valid), .env_in(env_in),
        .ready(ready), .overrun(overrun),
        .fifo_rd_en(fifo_rd_en), .fifo_rd_data(fifo_rd_data),
        .fifo_empty(fifo_empty), .fifo_full(fifo_full),
        .fifo_count(fifo_count), .fifo_overflow(fifo_overflow),
        .ok_count(ok_count), .bad_start_count(bad_start_count), .bad_crc_count(bad_crc_count),
        .fsm_lock(fsm_lock), .frame_id(frame_id)
    );

    reg [15:0] env_mem [0:N_TICKS-1];
    reg [7:0]  exp_bytes [0:N_BYTES-1];
    reg [7:0]  got_bytes [0:N_BYTES-1];
    integer i, n_got, errs, locks_seen;

    // count FSM locks as they happen
    always @(posedge clk)
        if (fsm_lock) locks_seen = locks_seen + 1;

    initial begin
        $readmemh("env_b.hex", env_mem);
        $readmemh("expbytes_b.hex", exp_bytes);
        errs = 0; locks_seen = 0; n_got = 0;
        rst = 1'b1; env_valid = 1'b0; env_in = 0; fifo_rd_en = 1'b0;
        repeat (5) @(posedge clk);
        rst = 1'b0;

        // wait for the coefficient loader
        wait (ready);
        repeat (20) @(posedge clk);

        // feed the envelope
        for (i = 0; i < N_TICKS; i = i + 1) begin
            @(negedge clk);
            env_in    = env_mem[i];
            env_valid = 1'b1;
            @(negedge clk);
            env_valid = 1'b0;
            repeat (GAP - 2) @(negedge clk);
        end
        repeat (2000) @(posedge clk);

        // read the FIFO
        for (i = 0; i < N_BYTES; i = i + 1) begin
            @(negedge clk);
            got_bytes[i] = fifo_rd_data;
            fifo_rd_en = 1'b1;
            @(negedge clk);
            fifo_rd_en = 1'b0;
            if (got_bytes[i] !== exp_bytes[i]) begin
                errs = errs + 1;
                $display("[MISMATCH] byte %0d: got %h expected %h", i, got_bytes[i], exp_bytes[i]);
            end
        end
        @(negedge clk);

        $display("\n=== audio_core integration vs golden model ===");
        $display("[CHECK] FIFO bytes: %0d mismatches (of %0d)", errs, N_BYTES);
        $display("[CHECK] ok %0d (expected %0d) | bad_start %0d (expected %0d) | bad_crc %0d (expected %0d)",
                 ok_count, EXP_OK, bad_start_count, EXP_BS, bad_crc_count, EXP_BC);
        $display("[CHECK] frame_id %0d (expected %0d) | fsm locks seen %0d", frame_id, EXP_LOCK, locks_seen);
        $display("[CHECK] overrun %0d | fifo overflow %0d | fifo empty %0d (expected 1)", overrun, fifo_overflow, fifo_empty);

        if (errs == 0 && ok_count == EXP_OK && bad_start_count == EXP_BS && bad_crc_count == EXP_BC &&
            frame_id == EXP_LOCK && overrun == 1'b0 && fifo_overflow == 1'b0 && fifo_empty == 1'b1)
            $display("[RESULT] PASS - audio core reproduces the golden model");
        else
            $display("[RESULT] FAIL");
        $finish;
    end
endmodule
