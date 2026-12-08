`timescale 1ns/1ps

// ============================================================
// Unit test for frame_checker (no radio, no correlator).
// Bytes are fed directly, as the payload sampler would deliver them.
//
// CRC-8 values were computed independently in Python (poly 0x07, init 0x00):
//   A5 4F C5 -> 0x45
//   A5 9A 54 -> 0x40
//
// Cases:
//   1  good frame 1                              -> accepted, writes 4F C5
//   2  wrong start byte (5A)                     -> dropped at once, abort pulses
//   3  good start, CRC off by one bit            -> rejected by CRC, no abort
//   4  good frame 2 (recovery after rejections)  -> accepted, writes 9A 54
//   5  good start, one payload bit flipped       -> rejected by CRC
//   6  new lock in the middle of a frame         -> restarts cleanly, then frame 1 accepted
//   7  start byte one bit off (A4)               -> dropped at once
// ============================================================
module tb_frame_checker;

    localparam [7:0] CRC1 = 8'h45;
    localparam [7:0] CRC2 = 8'h40;

    reg clk = 0;
    always #5 clk = ~clk;

    reg        rst, lock_pulse, byte_valid;
    reg  [7:0] byte_data;

    wire       abort, wr_en, frame_ok, bad_start, bad_crc;
    wire [7:0] wr_data, ok_count, bad_start_count, bad_crc_count;

    frame_checker #(.PAYLOAD_BYTES(2), .START_BYTE(8'hA5)) dut (
        .clk(clk), .rst(rst),
        .lock_pulse(lock_pulse), .byte_valid(byte_valid), .byte_data(byte_data),
        .abort(abort),
        .wr_en(wr_en), .wr_data(wr_data),
        .frame_ok(frame_ok), .bad_start(bad_start), .bad_crc(bad_crc),
        .ok_count(ok_count), .bad_start_count(bad_start_count), .bad_crc_count(bad_crc_count)
    );

    // ---------------- monitors (falling edge) ----------------
    reg [7:0] got [0:31];
    integer n_got, n_abort, n_ok_p, n_bs_p, n_bc_p;

    always @(negedge clk) begin
        if (wr_en)     begin got[n_got] = wr_data; n_got = n_got + 1; end
        if (abort)     n_abort = n_abort + 1;
        if (frame_ok)  n_ok_p  = n_ok_p  + 1;
        if (bad_start) n_bs_p  = n_bs_p  + 1;
        if (bad_crc)   n_bc_p  = n_bc_p  + 1;
    end

    // ---------------- helpers ----------------
    task pulse_lock;
    begin
        @(negedge clk); lock_pulse = 1'b1;
        @(negedge clk); lock_pulse = 1'b0;
        repeat (3) @(negedge clk);
    end
    endtask

    task send_byte;
        input [7:0] b;
    begin
        @(negedge clk); byte_data = b; byte_valid = 1'b1;
        @(negedge clk); byte_valid = 1'b0;
        repeat (3) @(negedge clk);
    end
    endtask

    task send_frame;
        input [7:0] s, p0, p1, c;
    begin
        pulse_lock;
        send_byte(s);
        send_byte(p0);
        send_byte(p1);
        send_byte(c);
        repeat (6) @(negedge clk);       // let the release finish
    end
    endtask

    // ---------------- checks ----------------
    integer fails;
    integer ok0, bs0, bc0, ab0, wr0;

    task snapshot;
    begin
        ok0 = ok_count; bs0 = bad_start_count; bc0 = bad_crc_count; ab0 = n_abort; wr0 = n_got;
    end
    endtask

    task expect_case;
        input integer id;
        input integer d_ok, d_bs, d_bc, d_ab, d_wr;
    begin
        if ((ok_count - ok0) != d_ok || (bad_start_count - bs0) != d_bs ||
            (bad_crc_count - bc0) != d_bc || (n_abort - ab0) != d_ab || (n_got - wr0) != d_wr) begin
            fails = fails + 1;
            $display("case %0d FAIL: ok %0d bs %0d bc %0d abort %0d writes %0d (expected %0d %0d %0d %0d %0d)",
                     id, ok_count - ok0, bad_start_count - bs0, bad_crc_count - bc0, n_abort - ab0, n_got - wr0,
                     d_ok, d_bs, d_bc, d_ab, d_wr);
        end else
            $display("case %0d ok   : ok %0d bad_start %0d bad_crc %0d abort %0d fifo writes %0d",
                     id, d_ok, d_bs, d_bc, d_ab, d_wr);
    end
    endtask

    integer k;
    reg [7:0] exp_seq [0:5];

    initial begin
        n_got = 0; n_abort = 0; n_ok_p = 0; n_bs_p = 0; n_bc_p = 0; fails = 0;
        rst = 1'b1; lock_pulse = 1'b0; byte_valid = 1'b0; byte_data = 8'd0;
        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (3) @(posedge clk);

        $display("\n=== frame_checker unit test ===");

        // 1 good frame
        snapshot;  send_frame(8'hA5, 8'h4F, 8'hC5, CRC1);          expect_case(1, 1, 0, 0, 0, 2);

        // 2 wrong start byte: only the first byte is delivered, because the FSM drops the lock
        snapshot;  pulse_lock; send_byte(8'h5A); repeat (6) @(negedge clk);
                                                                     expect_case(2, 0, 1, 0, 1, 0);

        // 3 CRC off by one bit
        snapshot;  send_frame(8'hA5, 8'h4F, 8'hC5, CRC1 ^ 8'h01);   expect_case(3, 0, 0, 1, 0, 0);

        // 4 good frame 2
        snapshot;  send_frame(8'hA5, 8'h9A, 8'h54, CRC2);          expect_case(4, 1, 0, 0, 0, 2);

        // 5 one payload bit flipped, CRC computed for the original payload
        snapshot;  send_frame(8'hA5, 8'h4F, 8'hC4, CRC1);          expect_case(5, 0, 0, 1, 0, 0);

        // 6 a new lock in the middle of a frame restarts it
        snapshot;  pulse_lock; send_byte(8'hA5); send_byte(8'h4F);
                   send_frame(8'hA5, 8'h4F, 8'hC5, CRC1);          expect_case(6, 1, 0, 0, 0, 2);

        // 7 start byte one bit off
        snapshot;  pulse_lock; send_byte(8'hA4); repeat (6) @(negedge clk);
                                                                     expect_case(7, 0, 1, 0, 1, 0);

        // overall: FIFO contents in order, pulse counts agree with the counters
        exp_seq[0] = 8'h4F; exp_seq[1] = 8'hC5; exp_seq[2] = 8'h9A;
        exp_seq[3] = 8'h54; exp_seq[4] = 8'h4F; exp_seq[5] = 8'hC5;
        if (n_got != 6) begin
            fails = fails + 1;
            $display("FIFO writes: %0d (expected 6)", n_got);
        end else begin
            for (k = 0; k < 6; k = k + 1)
                if (got[k] !== exp_seq[k]) begin
                    fails = fails + 1;
                    $display("FIFO byte %0d = %02h (expected %02h)", k, got[k], exp_seq[k]);
                end
        end
        if (ok_count != 3 || bad_start_count != 2 || bad_crc_count != 2) begin
            fails = fails + 1;
            $display("counters: ok %0d bad_start %0d bad_crc %0d (expected 3 2 2)", ok_count, bad_start_count, bad_crc_count);
        end
        if (n_ok_p != 3 || n_bs_p != 2 || n_bc_p != 2) begin
            fails = fails + 1;
            $display("pulse counts: ok %0d bad_start %0d bad_crc %0d (expected 3 2 2)", n_ok_p, n_bs_p, n_bc_p);
        end

        $display("FIFO content: %02h %02h %02h %02h %02h %02h (expected 4f c5 9a 54 4f c5)",
                 got[0], got[1], got[2], got[3], got[4], got[5]);
        if (fails == 0) $display("\n[RESULT] PASS");
        else            $display("\n[RESULT] FAIL (%0d problems)", fails);
        $display("=== DONE ===\n");
        $finish;
    end

endmodule
