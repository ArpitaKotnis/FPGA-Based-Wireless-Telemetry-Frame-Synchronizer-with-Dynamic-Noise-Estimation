`timescale 1ns/1ps
// Unit tests for peak_pick and dual_threshold against the Python models in gen_units.py
module tb_units;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1'b1;

    // ---------------- peak_pick ----------------
    reg         pp_in_valid, pp_hit;
    reg  [55:0] pp_sq;
    wire        pp_lock_valid;
    wire [55:0] pp_lock_sq;
    wire [3:0]  pp_lock_age;
    peak_pick #(.W(3), .C_W(56), .AGE_W(4)) u_pp (
        .clk(clk), .rst(rst), .in_valid(pp_in_valid), .hit(pp_hit), .corr_sq(pp_sq),
        .lock_valid(pp_lock_valid), .lock_sq(pp_lock_sq), .lock_age(pp_lock_age));

    reg [16:0] pp_mem [0:399];
    reg [63:0] pp_exp_tick [0:199];
    reg [63:0] pp_exp_sq   [0:199];
    reg [63:0] pp_exp_age  [0:199];
    integer pp_n_exp, pp_n_got, pp_err, cur_i, i;
    reg [63:0] tmp;

    // ---------------- dual_threshold ----------------
    reg         dt_in_valid;
    reg [171:0] dt_word;
    wire        dt_out_valid, dt_hit;
    dual_threshold #(.C_W(56), .P_W(36), .A_W(22), .T_W(60)) u_dt (
        .clk(clk), .rst(rst), .in_valid(dt_in_valid),
        .corr_sq(dt_word[171:116]),
        .p_prev(dt_word[115:80]), .p_cur(dt_word[79:44]),
        .a1(dt_word[43:22]), .a2(dt_word[21:0]),
        .out_valid(dt_out_valid), .hit(dt_hit));

    reg [171:0] dt_mem [0:299];
    reg         dt_exp  [0:299];
    integer dt_n_got, dt_err, dt_i;
    reg [171:0] word_tmp;

    // peak_pick monitor: a lock is attributed to the tick applied last
    always @(posedge clk) begin
        #2;
        if (pp_lock_valid) begin
            if (pp_n_got >= pp_n_exp) begin
                pp_err = pp_err + 1;
                $display("[PP] unexpected lock at tick %0d", cur_i);
            end else begin
                if (cur_i !== pp_exp_tick[pp_n_got] || pp_lock_sq !== pp_exp_sq[pp_n_got] || pp_lock_age !== pp_exp_age[pp_n_got]) begin
                    pp_err = pp_err + 1;
                    if (pp_err <= 5)
                        $display("[PP] emit %0d: got tick %0d sq %0d age %0d, expected tick %0d sq %0d age %0d",
                                 pp_n_got, cur_i, pp_lock_sq, pp_lock_age,
                                 pp_exp_tick[pp_n_got], pp_exp_sq[pp_n_got], pp_exp_age[pp_n_got]);
                end
            end
            pp_n_got = pp_n_got + 1;
        end
    end

    // dual_threshold monitor
    always @(posedge clk) begin
        #2;
        if (dt_out_valid) begin
            if (dt_hit !== dt_exp[dt_n_got]) begin
                dt_err = dt_err + 1;
                if (dt_err <= 5) $display("[DT] vector %0d: got %b expected %b", dt_n_got, dt_hit, dt_exp[dt_n_got]);
            end
            dt_n_got = dt_n_got + 1;
        end
    end

    initial begin
        $readmemh("pp_in.hex", pp_mem);
        $readmemh("pp_tick.hex", pp_exp_tick);
        $readmemh("pp_sq.hex", pp_exp_sq);
        $readmemh("pp_age.hex", pp_exp_age);
        pp_n_exp = 54;                       // set after the reset of the counters, not before
        $readmemh("dt_in.hex", dt_mem);
        $readmemh("dt_exp.hex", dt_exp);
        pp_n_got = 0; pp_err = 0; cur_i = 0;
        dt_n_got = 0; dt_err = 0;
        pp_in_valid = 0; pp_hit = 0; pp_sq = 0; dt_in_valid = 0; dt_word = 0;
        rst = 1'b1; repeat (4) @(posedge clk); #1 rst = 1'b0;
        repeat (2) @(posedge clk);

        // peak_pick: 400 ticks, two clocks each
        for (i = 0; i < 400; i = i + 1) begin
            @(posedge clk); #1;
            cur_i = i;
            pp_in_valid = 1'b1;
            pp_hit = pp_mem[i][16];
            pp_sq  = {40'd0, pp_mem[i][15:0]};
            @(posedge clk); #1;
            pp_in_valid = 1'b0;
        end
        repeat (4) @(posedge clk);

        // dual_threshold: one vector per clock
        for (dt_i = 0; dt_i < 300; dt_i = dt_i + 1) begin
            @(posedge clk); #1;
            dt_in_valid = 1'b1;
            dt_word = dt_mem[dt_i];
        end
        @(posedge clk); #1 dt_in_valid = 1'b0;
        repeat (4) @(posedge clk);

        $display("\n=== unit tests: peak_pick and dual_threshold ===");
        $display("[PP] emits seen %0d, mismatches %0d", pp_n_got, pp_err);
        $display("[DT] vectors checked %0d, mismatches %0d", dt_n_got, dt_err);
        if (pp_err == 0 && pp_n_got > 0 && dt_err == 0 && dt_n_got == 300)
            $display("[RESULT] PASS");
        else
            $display("[RESULT] FAIL");
        $finish;
    end
endmodule
