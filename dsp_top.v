`timescale 1ns/1ps

module dsp_top #(
    parameter N_TAPS = 32
)(
    input  wire clk,
    input  wire rst,

    input  wire signed [15:0] data_in_a,
    input  wire data_valid,

    input  wire start,

    input  wire mode_write,
    input  wire [1:0] mode_in,
	 
	 // Axis-2: Runtime coefficient/template write port
    input  wire                       coeff_we,
    input  wire [$clog2(N_TAPS)-1:0] coeff_waddr,
    input  wire signed [15:0]         coeff_wdata,

    output wire signed [39:0] result,
    output wire result_valid,

    // Exposed for testbench visibility
    output wire [15:0] cycle_count,
    output wire        cycle_done,
    output wire [15:0] switch_latency,
    output wire        latency_done
);

    // ---------------- MODE CONTROL ----------------
    wire [1:0] mode;
    wire mode_changed;

    config_register u_cfg (
        .clk         (clk),
        .rst         (rst),
        .mode_write  (mode_write),
        .mode_in     (mode_in),
        .mode        (mode),
        .mode_changed(mode_changed)
    );

    // ---------------- DELAY LINES ----------------
    wire [$clog2(N_TAPS)-1:0] tap_addr;
    wire signed [15:0] tap_a_data;

    // Delay line A: active all modes
    delay_line #(.N_TAPS(N_TAPS)) u_delay_a (
        .clk(clk), .rst(rst),
        .data_in(data_in_a),
        .en(data_valid),
        .tap_addr(tap_addr), .tap_data(tap_a_data)
    );


    // -------- COEFFICIENT BANK (writable RAM) --------
    wire signed [15:0] coeff_data;
 
    coeff_bank #(.WIDTH(16), .N_TAPS(N_TAPS)) u_coeff (
        .clk        (clk),
        .coeff_we   (coeff_we),
        .coeff_waddr(coeff_waddr),
        .coeff_wdata(coeff_wdata),
        .addr       (tap_addr),
        .coeff      (coeff_data)
    );
	 

    // ---------------- MAC ENGINE ----------------
    wire busy;

    serial_mac_top #(.N_TAPS(N_TAPS)) u_mac (
        .clk         (clk),
        .rst         (rst),
        .start       (start),
        .mode        (mode),
		  .coeff_we   (coeff_we),
        .coeff_waddr(coeff_waddr),
        .coeff_wdata(coeff_wdata),
        .tap_addr    (tap_addr),
        .tap_a_data  (tap_a_data),
        .coeff_data  (coeff_data),
        .result      (result),
        .result_valid(result_valid),
        .busy        (busy)
    );

    // ---------------- CYCLE COUNTER ----------------
    cycle_counter u_cycle (
        .clk         (clk),
        .rst         (rst),
        .start       (start),
        .result_valid(result_valid),
        .cycles      (cycle_count),
        .done        (cycle_done)
    );

    // ---------------- MODE LATENCY COUNTER ----------------
    mode_latency_counter u_lat (
        .clk         (clk),
        .rst         (rst),
        .mode_changed(mode_changed),
        .result_valid(result_valid),
        .latency     (switch_latency),
        .done        (latency_done)
    );

endmodule
