`timescale 1ns/1ps

// Unit test for manchester_dec.
//   bits sent: 1 0 1 1 0 0 1 0 (8 bits), each 8 core samples
//   bit 1 -> HHHHLLLL, bit 0 -> LLLLHHHH, amplitude 100, plus a DC offset and noise
//   a short run with reading low must produce no bits
//   a lock in the middle of a bit must restart the grouping

module tb_manchester;

    reg clk = 0;
    always #5 clk = ~clk;

    reg                rst, lock_pulse, reading, sample_valid;
    reg  signed [15:0] sample_in;
    wire               bit_valid, bit_out;

    manchester_dec #(.SAMPLE_W(16), .HALF(4)) dut (
        .clk(clk), .rst(rst), .lock_pulse(lock_pulse), .reading(reading),
        .sample_valid(sample_valid), .sample_in(sample_in),
        .bit_valid(bit_valid), .bit_out(bit_out)
    );

    integer sent [0:7];
    integer got  [0:31];
    integer n_got, i, j, k, errors, seed, noise, rnd;
    reg [7:0] exp_all;

    // record bits on the falling edge
    always @(negedge clk)
        if (bit_valid) begin
            got[n_got] = bit_out;
            n_got = n_got + 1;
        end

    task push;
        input signed [15:0] v;
    begin
        @(negedge clk);
        sample_in = v; sample_valid = 1'b1;
        @(negedge clk);
        sample_valid = 1'b0;
    end
    endtask

    task send_bit;
        input b;
        input integer dc;
        integer q;
        integer amp;
    begin
        amp = 100;
        for (q = 0; q < 8; q = q + 1) begin
            // first 4 samples: ON for bit 1, OFF for bit 0; last 4: the opposite
            rnd   = {$random(seed)} % 61 - 30;                   // noise +/-30
            noise = rnd;
            if ((q < 4) == (b == 1'b1))
                push(amp + dc + noise);
            else
                push(dc + noise);
        end
    end
    endtask

    initial begin
        seed = 777; n_got = 0; errors = 0;
        sent[0]=1; sent[1]=0; sent[2]=1; sent[3]=1; sent[4]=0; sent[5]=0; sent[6]=1; sent[7]=0;

        rst = 1'b1; lock_pulse = 1'b0; reading = 1'b0; sample_valid = 1'b0; sample_in = 0;
        repeat (3) @(negedge clk);
        rst = 1'b0;
        repeat (2) @(negedge clk);

        // ---- 1. gating: samples while reading=0 must not produce bits ----
        for (i = 0; i < 16; i = i + 1) push(100);
        if (n_got != 0) begin errors = errors + 1; $display("[FAIL] bits produced while reading=0: %0d", n_got); end
        else $display("[ok]   no bits while reading is low");

        // ---- 2. lock, then payload with DC offset +500 and noise ----
        @(negedge clk); lock_pulse = 1'b1; @(negedge clk); lock_pulse = 1'b0;
        reading = 1'b1;
        n_got = 0;
        for (i = 0; i < 8; i = i + 1) send_bit(sent[i], 500);

        // ---- 3. check ----
        for (i = 0; i < 8; i = i + 1)
            if (got[i] !== sent[i]) begin
                errors = errors + 1;
                $display("[FAIL] bit %0d: got %0d expected %0d", i, got[i], sent[i]);
            end
        if (n_got != 8) begin errors = errors + 1; $display("[FAIL] bit count %0d expected 8", n_got); end
        else $display("[ok]   8 bits decoded with DC offset 500 and noise +/-30");

        // ---- 4. restart: lock in the middle of a bit, then one full bit must decode correctly ----
        n_got = 0;
        push(100); push(100); push(100);                          // 3 stray samples
        @(negedge clk); lock_pulse = 1'b1; @(negedge clk); lock_pulse = 1'b0;
        send_bit(1'b0, 0);
        if (n_got != 1 || got[0] !== 0) begin
            errors = errors + 1;
            $display("[FAIL] after restart: bits %0d first %0d (expected 1 bit, value 0)", n_got, got[0]);
        end else $display("[ok]   restart on lock: one bit decoded correctly");

        // ---- 5. a bit decision must not depend on the absolute level ----
        n_got = 0;
        @(negedge clk); lock_pulse = 1'b1; @(negedge clk); lock_pulse = 1'b0;
        send_bit(1'b1, -800);                                     // large negative offset, same pattern
        if (n_got != 1 || got[0] !== 1) begin
            errors = errors + 1;
            $display("[FAIL] negative offset: bits %0d value %0d (expected 1 bit, 1)", n_got, got[0]);
        end else $display("[ok]   negative offset -800 decodes correctly");

        if (errors == 0) $display("[RESULT] PASS");
        else             $display("[RESULT] FAIL (%0d problems)", errors);
        $finish;
    end

endmodule
