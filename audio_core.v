`timescale 1ns/1ps
// ============================================================
// audio_core
// Detection and decoding for the speaker-to-microphone link.
// Input: envelope samples from audio_frontend (one per core tick, ~797/s).
//
//   correlator   47-tap dsp_top (mode 10), matched template T (coeff_loader_audio)
//   noise        47-tap dsp_top (mode 11), P = sum(e^2)/32 over the same window
//   history      P delayed by 47 ticks (noise window before the correlator window)
//   threshold    dual_threshold: hit = Q >= max(A1*P_prev, A2*P_cur, FLOOR)
//   lock         peak_pick: strongest point 3 ticks after the first hit
//   frame sync   frame_sync_fsm (accepts a lock only while searching)
//   payload      manchester_dec (4+4 samples per bit, decoder reads the sample from
//                D ticks ago) -> payload_sampler -> frame_checker -> payload_fifo
//
// Decoder start: after a lock at tick e with age a, the decoder starts at tick
// e + (OFF + D - a), where OFF = -1 and D = 4 (fixed by the golden model).
// ============================================================
module audio_core (
    input  wire               clk,
    input  wire               rst,

    input  wire               env_valid,      // one envelope sample per core tick
    input  wire signed [15:0] env_in,

    output wire               ready,
    output reg                overrun,

    input  wire               fifo_rd_en,
    output wire [7:0]         fifo_rd_data,
    output wire               fifo_empty,
    output wire               fifo_full,
    output wire [4:0]         fifo_count,
    output wire               fifo_overflow,

    output wire [7:0]         ok_count,
    output wire [7:0]         bad_start_count,
    output wire [7:0]         bad_crc_count,
    output wire               fsm_lock,
    output wire [7:0]         frame_id
);
    localparam integer NT   = 47;
    localparam integer WARM = 94;               // 2 x NT
    localparam integer PAYLOAD_LEN = 264;       // 256 frame samples + margin
    localparam integer D    = 4;                // decoder reads the sample from D ticks ago
    localparam integer OFF  = -1;
    localparam [55:0] FLOOR = 56'd1073741824;   // 2^30

    // ---------------- coefficient loader ----------------
    wire        ld_we, ld_mw_c, ld_mw_n;
    wire [5:0]  ld_waddr;
    wire signed [15:0] ld_wdata;
    wire [1:0]  ld_min_c, ld_min_n;

    coeff_loader_audio u_ld (
        .clk(clk), .rst(rst),
        .c_we(ld_we), .c_waddr(ld_waddr), .c_wdata(ld_wdata),
        .c_mode_write(ld_mw_c), .c_mode_in(ld_min_c),
        .n_mode_write(ld_mw_n), .n_mode_in(ld_min_n),
        .ready(ready)
    );

    // ---------------- two MACs ----------------
    reg                 dv, st;
    reg signed [15:0]   s_reg;
    wire signed [39:0]  res_c, res_n;
    wire                rv_c, rv_n;

    dsp_top #(.N_TAPS(NT)) u_corr (
        .clk(clk), .rst(rst),
        .data_in_a(s_reg), .data_valid(dv), .start(st),
        .mode_write(ld_mw_c), .mode_in(ld_min_c),
        .coeff_we(ld_we), .coeff_waddr(ld_waddr), .coeff_wdata(ld_wdata),
        .result(res_c), .result_valid(rv_c),
        .cycle_count(), .cycle_done(), .switch_latency(), .latency_done()
    );

    dsp_top #(.N_TAPS(NT)) u_noise (
        .clk(clk), .rst(rst),
        .data_in_a(s_reg), .data_valid(dv), .start(st),
        .mode_write(ld_mw_n), .mode_in(ld_min_n),
        .coeff_we(1'b0), .coeff_waddr(6'd0), .coeff_wdata(16'sd0),
        .result(res_n), .result_valid(rv_n),
        .cycle_count(), .cycle_done(), .switch_latency(), .latency_done()
    );

    // ---------------- sample controller ----------------
    localparam [2:0] C_WAIT = 3'd0, C_START = 3'd1, C_RUN = 3'd2, C_FINISH = 3'd3, C_FEED = 3'd4;
    reg [2:0]        cs;
    reg              got_c, got_n;
    reg [26:0]       corr_lat;                  // correlation, 27-bit signed
    reg [35:0]       p_lat;                     // noise power P = S/32
    reg [31:0]       idx;                       // 0-based index of the sample being processed
    reg              elig_cur, elig_d;
    reg [35:0]       p_prev_d, p_cur_d;
    reg signed [15:0] sh [0:D];                 // sh[0] = newest sample, sh[D] = D ticks ago
    reg [35:0]       p_hist [0:NT-1];           // p_hist[NT-1] = P from NT ticks ago
    integer          q;

    always @(posedge clk) begin
        if (rst) begin
            cs <= C_WAIT; dv <= 1'b0; st <= 1'b0; got_c <= 1'b0; got_n <= 1'b0;
            s_reg <= 16'sd0; corr_lat <= 27'd0; p_lat <= 36'd0; idx <= 32'd0;
            elig_cur <= 1'b0; elig_d <= 1'b0; p_prev_d <= 36'd0; p_cur_d <= 36'd0;
            overrun <= 1'b0;
            for (q = 0; q <= D; q = q + 1) sh[q] <= 16'sd0;
            for (q = 0; q < NT; q = q + 1) p_hist[q] <= 36'd0;
        end else begin
            dv <= 1'b0;
            st <= 1'b0;
            if (env_valid && ready && cs != C_WAIT)
                overrun <= 1'b1;

            case (cs)
                C_WAIT: begin
                    if (env_valid && ready) begin
                        s_reg     <= env_in;
                        sh[0]     <= env_in;
                        for (q = 1; q <= D; q = q + 1) sh[q] <= sh[q-1];
                        elig_cur  <= (idx >= WARM);
                        idx       <= idx + 1'b1;
                        dv        <= 1'b1;
                        cs        <= C_START;
                    end
                end
                C_START: begin
                    st <= 1'b1; got_c <= 1'b0; got_n <= 1'b0; cs <= C_RUN;
                end
                C_RUN: begin
                    if (rv_c) begin corr_lat <= res_c[26:0]; got_c <= 1'b1; end
                    if (rv_n) begin p_lat    <= res_n[35:0]; got_n <= 1'b1; end
                    if ((got_c || rv_c) && (got_n || rv_n)) cs <= C_FINISH;
                end
                C_FINISH: begin
                    // P(n-NT) is at p_hist[NT-1] before the shift; P(n) is p_lat
                    p_prev_d <= p_hist[NT-1];
                    p_cur_d  <= p_lat;
                    elig_d   <= elig_cur;
                    p_hist[0] <= p_lat;
                    for (q = 1; q < NT; q = q + 1) p_hist[q] <= p_hist[q-1];
                    cs <= C_FEED;
                end
                C_FEED: cs <= C_WAIT;
                default: cs <= C_WAIT;
            endcase
        end
    end

    // ---------------- squarer and threshold (one-clock pipeline) ----------------
    wire         sq_ov;
    wire [53:0]  sq_out;
    corr_squarer #(.IN_W(27)) u_sq (
        .clk(clk), .rst(rst),
        .in_valid(cs == C_FINISH), .corr_in(corr_lat),
        .out_valid(sq_ov), .corr_sq(sq_out)
    );

    reg  [53:0]  qd1;                            // squared correlation aligned with dt_out
    always @(posedge clk) qd1 <= sq_out;

    wire         dt_out_valid, dt_hit;
    dual_threshold #(.C_W(56), .P_W(36), .A_W(22), .T_W(60), .FLOOR(60'd1073741824)) u_th (
        .clk(clk), .rst(rst),
        .in_valid(sq_ov & elig_d), .corr_sq({2'b00, sq_out}),
        .p_prev(p_prev_d), .p_cur(p_cur_d),
        .a1(22'd1476766), .a2(22'd138816),
        .out_valid(dt_out_valid), .hit(dt_hit)
    );

    // ---------------- peak pick ----------------
    wire              lock_valid;
    wire [55:0]       lock_sq;
    wire [3:0]        lock_age;
    peak_pick #(.W(3), .C_W(56), .AGE_W(4)) u_pk (
        .clk(clk), .rst(rst),
        .in_valid(dt_out_valid), .hit(dt_hit), .corr_sq({2'b00, qd1}),
        .lock_valid(lock_valid), .lock_sq(lock_sq), .lock_age(lock_age)
    );

    // one tick event per eligible core tick, aligned with lock_valid
    reg tick_ev;
    always @(posedge clk) tick_ev <= rst ? 1'b0 : dt_out_valid;

    // ---------------- frame sync FSM ----------------
    wire fsm_abort, fc_lock;
    wire fsm_locked;
    wire [55:0] fsm_lock_tick_w;
    wire [55:0] fsm_lock_corr;
    wire [1:0]  fsm_state;
    wire        fsm_reading;
    wire [7:0]  fid;

    frame_sync_fsm #(.CORR_W(56), .THR_W(56), .PAYLOAD_LEN(PAYLOAD_LEN)) u_fsm (
        .clk(clk), .rst(rst),
        .in_valid(tick_ev),
        .corr_sq(lock_valid ? lock_sq : 56'd0),
        .threshold(lock_valid ? 56'd0 : 56'd1),
        .abort(fsm_abort),
        .lock_pulse(fsm_lock), .locked(fsm_locked), .reading(fsm_reading),
        .payload_idx(), .lock_tick(), .lock_corr_sq(), .frame_id(fid), .state_out(fsm_state)
    );
    assign frame_id = fid;

    // ---------------- decoder start (counted from the lock) ----------------
    // Only a lock the FSM accepts (it is searching) arms the decoder. Emits during a
    // frame are ignored, exactly as in the golden model.
    wire       lock_acc = lock_valid & (fsm_state == 2'd0);
    reg        armed;
    reg [1:0]  cd_init;                          // 3 - age
    reg [1:0]  jcnt;
    reg        dec_pulse, dec_active;
    reg [8:0]  dcnt;

    wire       pulse_now = lock_acc ? (lock_age == 4'd3)
                                      : (armed && tick_ev && (jcnt + 2'd1 == cd_init));
    wire       dec_sv    = tick_ev & dec_active;

    always @(posedge clk) begin
        if (rst) begin
            armed <= 1'b0; cd_init <= 2'd0; jcnt <= 2'd0;
            dec_pulse <= 1'b0; dec_active <= 1'b0; dcnt <= 9'd0;
        end else begin
            dec_pulse <= pulse_now;
            if (lock_acc) begin
                armed   <= (lock_age != 4'd3);
                cd_init <= 2'd3 - lock_age[1:0];
                jcnt    <= 2'd0;
            end else if (armed && tick_ev) begin
                jcnt <= jcnt + 2'd1;
                if (jcnt + 2'd1 == cd_init) armed <= 1'b0;
            end
            if (pulse_now) begin
                dec_active <= 1'b1;
                dcnt       <= 9'd0;
            end else if (dec_sv) begin
                dcnt <= dcnt + 1'b1;
                if (dcnt == 9'd255) dec_active <= 1'b0;
            end
        end
    end

    // ---------------- payload chain ----------------
    wire       bit_valid, bit_out;
    manchester_dec #(.SAMPLE_W(16), .HALF(4)) u_man (
        .clk(clk), .rst(rst),
        .lock_pulse(dec_pulse), .reading(dec_active),
        .sample_valid(dec_sv), .sample_in(sh[D]),
        .bit_valid(bit_valid), .bit_out(bit_out)
    );

    wire       byte_valid, last_byte;
    wire [7:0] byte_data;
    payload_sampler #(.SPB(1), .PAYLOAD_BYTES(4), .SAMPLE_W(16), .CNT_W(8)) u_smp (
        .clk(clk), .rst(rst),
        .sample_valid(bit_valid),
        .sample_in(bit_out ? 16'sd1 : -16'sd1),
        .lock_pulse(fsm_lock), .reading(1'b1),
        .byte_valid(byte_valid), .byte_data(byte_data), .last_byte(last_byte)
    );

    wire       fc_wr_en;
    wire [7:0] fc_wr_data;
    wire       fc_ok, fc_bs, fc_bc;
    frame_checker #(.PAYLOAD_BYTES(2), .START_BYTE(8'hA5)) u_chk (
        .clk(clk), .rst(rst),
        .lock_pulse(fsm_lock), .byte_valid(byte_valid), .byte_data(byte_data),
        .abort(fsm_abort),
        .wr_en(fc_wr_en), .wr_data(fc_wr_data),
        .frame_ok(fc_ok), .bad_start(fc_bs), .bad_crc(fc_bc),
        .ok_count(ok_count), .bad_start_count(bad_start_count), .bad_crc_count(bad_crc_count)
    );

    payload_fifo #(.WIDTH(8), .DEPTH(16)) u_fifo (
        .clk(clk), .rst(rst),
        .wr_en(fc_wr_en), .wr_data(fc_wr_data),
        .rd_en(fifo_rd_en), .rd_data(fifo_rd_data),
        .full(fifo_full), .empty(fifo_empty), .count(fifo_count), .overflow(fifo_overflow)
    );

endmodule
