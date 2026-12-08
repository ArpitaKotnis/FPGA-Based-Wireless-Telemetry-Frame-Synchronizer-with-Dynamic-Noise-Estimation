`timescale 1ns/1ps
// ============================================================
// dual_threshold
// Detection rule of the audio link (matches the prototype's "both" test):
//
//   hit  =  C >= max( A1 * P_prev ,  A2 * P_cur )
//
//   C      squared correlation (power units)
//   P_prev noise-window power of the window that ended just before the correlator
//          window started (the 47-sample delayed history), from the squared-power MAC
//          with shift 5, i.e. P = S / 32 where S is the sum of squares
//   P_cur  noise-window power of the current window (same MAC, same shift)
//   A1, A2 integer constants (from the Python model's RTL-ready numbers)
//
// The first term protects against a noise step (the old, quiet noise estimate is
// used). The second term protects against a window that is loud right now.
// Registered output: one clock of latency.
// ============================================================
module dual_threshold #(
    parameter integer C_W  = 56,     // squared correlation width
    parameter integer P_W  = 36,     // noise power width (P = S/32)
    parameter integer A_W  = 22,     // constant width
    parameter integer T_W  = 60,     // threshold width
    parameter [T_W-1:0] FLOOR = 0    // minimum threshold (0 = none)
)(
    input  wire                 clk,
    input  wire                 rst,
    input  wire                 in_valid,
    input  wire [C_W-1:0]       corr_sq,
    input  wire [P_W-1:0]       p_prev,
    input  wire [P_W-1:0]       p_cur,
    input  wire [A_W-1:0]       a1,
    input  wire [A_W-1:0]       a2,

    output reg                  out_valid,
    output reg                  hit
);
    wire [T_W-1:0] t1 = a1 * p_prev;
    wire [T_W-1:0] t2 = a2 * p_cur;
    wire [T_W-1:0] tmax = (t1 > t2) ? t1 : t2;
    wire [T_W-1:0] thr  = (tmax > FLOOR) ? tmax : FLOOR;

    always @(posedge clk) begin
        if (rst) begin
            out_valid <= 1'b0;
            hit       <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid)
                hit <= ({{(T_W-C_W){1'b0}}, corr_sq} >= thr);
        end
    end
endmodule
