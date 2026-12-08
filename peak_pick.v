`timescale 1ns/1ps
// ============================================================
// peak_pick
// Lock at the strongest point after the first threshold crossing.
//
//   First crossing at tick t0. Track the largest corr_sq over ticks t0 .. t0+W.
//   Ties go to the earliest tick (strict greater-than), as np.argmax does.
//   At tick t0+W the module emits one pulse:
//       lock_valid  one clock
//       lock_sq     the best corr_sq
//       lock_age    ticks between the best tick and this emit tick (W - best offset)
//   The lock position is therefore  emit_tick - lock_age.
//
// Hits during tracking are ignored. A new search starts on the tick after the emit.
// in_valid pulses are one per core sample.
// ============================================================
module peak_pick #(
    parameter integer W     = 3,
    parameter integer C_W   = 56,
    parameter integer AGE_W = 4
)(
    input  wire              clk,
    input  wire              rst,
    input  wire              in_valid,
    input  wire              hit,
    input  wire [C_W-1:0]    corr_sq,

    output reg               lock_valid,
    output reg  [C_W-1:0]    lock_sq,
    output reg  [AGE_W-1:0]  lock_age
);
    reg               tracking;
    reg [AGE_W-1:0]   t;               // ticks since the first crossing
    reg [AGE_W-1:0]   best_t;
    reg [C_W-1:0]     best;

    always @(posedge clk) begin
        if (rst) begin
            tracking   <= 1'b0;
            t          <= {AGE_W{1'b0}};
            best_t     <= {AGE_W{1'b0}};
            best       <= {C_W{1'b0}};
            lock_valid <= 1'b0;
            lock_sq    <= {C_W{1'b0}};
            lock_age   <= {AGE_W{1'b0}};
        end else begin
            lock_valid <= 1'b0;
            if (in_valid) begin
                if (!tracking) begin
                    if (hit) begin
                        tracking <= 1'b1;
                        t        <= {AGE_W{1'b0}};
                        best     <= corr_sq;
                        best_t   <= {AGE_W{1'b0}};
                    end
                end else begin
                    if (corr_sq > best) begin
                        best   <= corr_sq;
                        best_t <= t + 1'b1;
                    end
                    if (t == W - 1) begin
                        // this tick is t0+W: emit
                        lock_valid <= 1'b1;
                        lock_sq    <= (corr_sq > best) ? corr_sq : best;
                        lock_age   <= (corr_sq > best) ? {AGE_W{1'b0}} : (W - best_t);
                        tracking   <= 1'b0;
                    end
                    t <= t + 1'b1;
                end
            end
        end
    end
endmodule
