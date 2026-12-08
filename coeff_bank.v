`timescale 1ns/1ps

// Reconfigurable Coefficient Bank
// CHANGED FROM: hardcoded combinational ROM (always @* case)
// CHANGED TO:   dual-port RAM — synchronous write, asynchronous read
//
// This is the core of Axis-2 reconfigurability:
//   Host writes new taps (FIR coefficients OR QRS template) at runtime
//   via coeff_we port — no bitstream reload required.
//
// Synthesis note:
//   8 x 16-bit = 128 bits — Quartus infers distributed RAM (ALM-based).
//   The Fitter Summary will show RAM usage instead of pure ALM count.

module coeff_bank #(
    parameter WIDTH  = 16,
    parameter N_TAPS = 32
)(
    input  wire clk,

    // Write port — host-accessible at runtime
    input  wire                       coeff_we,
    input  wire [$clog2(N_TAPS)-1:0] coeff_waddr,
    input  wire signed [WIDTH-1:0]    coeff_wdata,

    // Read port — MAC datapath (combinational, preserves existing timing)
    input  wire [$clog2(N_TAPS)-1:0] addr,
    output reg  signed [WIDTH-1:0]   coeff
);

    reg signed [WIDTH-1:0] mem [0:N_TAPS-1];

    // Initialise to zero so simulation starts cleanly
    integer idx;
    initial
        for (idx = 0; idx < N_TAPS; idx = idx + 1)
            mem[idx] = {WIDTH{1'b0}};

    // Synchronous write  (host writes taps or template in 8 clock cycles)
    always @(posedge clk)
        if (coeff_we)
            mem[coeff_waddr] <= coeff_wdata;

    // Asynchronous read  (combinational — keeps existing MAC pipeline timing)
    always @(*)
        coeff = mem[addr];

endmodule