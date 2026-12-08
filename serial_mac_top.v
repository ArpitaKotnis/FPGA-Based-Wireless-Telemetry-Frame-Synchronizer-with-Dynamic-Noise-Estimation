`timescale 1ns/1ps

module serial_mac_top #(
    parameter integer N_TAPS = 32
)(
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire [1:0] mode,
	 
	 // Coefficient write port (pass-through)
    input  wire                        coeff_we,
    input  wire [$clog2(N_TAPS)-1:0]  coeff_waddr,
    input  wire signed [15:0]          coeff_wdata,

    // memory interface
    output wire [$clog2(N_TAPS)-1:0] tap_addr,
    input  wire signed [15:0] tap_a_data,
    input  wire signed [15:0] coeff_data,

    output wire signed [39:0] result,
    output wire result_valid,
    output wire busy
);

    wire acc_en, acc_clr;
    wire signed [39:0] acc_out;

    // ---------- CONTROLLER ----------
    mac_controller #(.N_TAPS(N_TAPS)) u_ctrl (
        .clk(clk),
        .rst(rst),
        .start(start),
        .tap_addr(tap_addr),
        .acc_en(acc_en),
        .acc_clr(acc_clr),
        .result_valid(result_valid),
        .busy(busy)
    );

    // ---------- DATAPATH ----------
    mac_datapath u_dp (
        .clk(clk),
        .rst(rst),
        .acc_en(acc_en),
        .acc_clr(acc_clr),
        .mode(mode),
        .tap_a_data(tap_a_data),
        .coeff_data(coeff_data),
        .acc_out(acc_out)
    );

    assign result = acc_out;

endmodule