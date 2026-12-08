`timescale 1ns/1ps

// ============================================================
// frame_sync_fsm
//
// Decision logic of the synchronizer. One in_valid pulse per window (one per
// new sample). On every pulse it compares squared correlation against the
// adaptive threshold.
//
//   S_SEARCH        compare corr_sq >= threshold on every in_valid pulse.
//                   First crossing = packet found.
//   S_SYNC_LOCK     one clock. lock_pulse is high here. The lock tick, the
//                   correlation value at lock, and a frame ID were captured on
//                   the edge that entered this state; the payload counter is reset.
//   S_READ_PAYLOAD  stays for PAYLOAD_LEN in_valid pulses, then returns to
//                   S_SEARCH. For now this only counts; the payload sampler
//                   and FIFO will use the 'reading' and 'payload_idx' outputs.
//
// Assumptions:
//   - in_valid pulses are at least 2 clocks apart (the real sample period is
//     45+ clocks, because the MAC needs 4N+1 clocks per window).
//   - corr_sq and threshold are aligned: both belong to the same window.
//
// 'tick' counts in_valid pulses since reset and wraps at 2^CNT_W. It is used
// as a timestamp for the lock position.
// ============================================================
module frame_sync_fsm #(
    parameter integer CORR_W      = 48,   // squared-correlation width
    parameter integer THR_W       = 44,   // threshold width
    parameter integer CNT_W       = 16,   // tick / payload counter width
    parameter integer PAYLOAD_LEN = 16    // in_valid pulses spent in S_READ_PAYLOAD
)(
    input  wire                 clk,
    input  wire                 rst,
    input  wire                 in_valid,
    input  wire [CORR_W-1:0]    corr_sq,
    input  wire [THR_W-1:0]     threshold,
	 input  wire                 abort,

    output wire                 lock_pulse,     // one clock at lock
    output wire                 locked,         // high from lock until back in SEARCH
    output wire                 reading,        // high in S_READ_PAYLOAD
    output wire [CNT_W-1:0]     payload_idx,    // pulses counted so far in S_READ_PAYLOAD
    output reg  [CNT_W-1:0]     lock_tick,      // tick at which the lock happened
    output reg  [CORR_W-1:0]    lock_corr_sq,   // squared correlation at lock
    output reg  [7:0]           frame_id,       // number of locks since reset
    output wire [1:0]           state_out
);

    localparam [1:0] S_SEARCH       = 2'd0;
    localparam [1:0] S_SYNC_LOCK    = 2'd1;
    localparam [1:0] S_READ_PAYLOAD = 2'd2;

    localparam integer CMP_W = (CORR_W > THR_W) ? CORR_W : THR_W;

    reg [1:0]        state;
    reg [CNT_W-1:0]  tick;
    reg [CNT_W-1:0]  pay_cnt;

    // unsigned compare, both sides zero-extended to the same width
    wire [CMP_W-1:0] a   = corr_sq;
    wire [CMP_W-1:0] t   = threshold;
    wire             hit = (a >= t);

    assign lock_pulse  = (state == S_SYNC_LOCK);
    assign locked      = (state != S_SEARCH);
    assign reading     = (state == S_READ_PAYLOAD);
    assign payload_idx = pay_cnt;
    assign state_out   = state;

    always @(posedge clk) begin
        if (rst) begin
            state        <= S_SEARCH;
            tick         <= {CNT_W{1'b0}};
            pay_cnt      <= {CNT_W{1'b0}};
            lock_tick    <= {CNT_W{1'b0}};
            lock_corr_sq <= {CORR_W{1'b0}};
            frame_id     <= 8'd0;
        end else begin
            if (in_valid)
                tick <= tick + 1'b1;

            case (state)
                S_SEARCH: begin
                    if (in_valid && hit) begin
                        state        <= S_SYNC_LOCK;
                        lock_tick    <= tick;          // index of this window
                        lock_corr_sq <= corr_sq;
                        frame_id     <= frame_id + 1'b1;
                        pay_cnt      <= {CNT_W{1'b0}};
                    end
                end

                S_SYNC_LOCK: begin
                    state <= S_READ_PAYLOAD;
                end

                S_READ_PAYLOAD: begin
                    if (abort) begin
                        state <= S_SEARCH;
                    end else if (in_valid) begin
                        pay_cnt <= pay_cnt + 1'b1;
                        if (pay_cnt == PAYLOAD_LEN - 1)
                            state <= S_SEARCH;
                    end
                end

                default: state <= S_SEARCH;
            endcase
        end
    end

endmodule