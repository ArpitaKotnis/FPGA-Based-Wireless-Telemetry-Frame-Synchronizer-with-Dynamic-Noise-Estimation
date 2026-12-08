`timescale 1ns/1ps

// ============================================================
// i2s_rx
// Receiver for an INMP441 MEMS microphone, left channel (L/R pin tied to GND).
// The FPGA is the I2S master.
//
//   SCK  = clk / CLK_DIV             (CLK_DIV = 49 -> 1.0204 MHz at 50 MHz)
//   WS   = low for the left slot (32 SCK cycles), high for the right slot
//   one sample per 64 SCK cycles:  sample rate = clk / (CLK_DIV * 64) = 15,943.9 Hz
//
// Timing (standard I2S, one-bit delay between a WS edge and the MSB):
//   - WS and SD change on the falling edge of SCK
//   - SD is sampled on the rising edge of SCK
//   - the first rising edge after a WS change is the dummy bit; the MSB is
//     sampled on the next rising edge
//   - the mic sends 24 bits MSB first; this module keeps the top 16 (bits 23..8)
//
// Internal events, all derived from the divider so they never drift apart:
//   rise  when div_n == 0     sck goes high, SD is sampled, fk is the current index
//   fall  when div_n == HIGH  sck goes low, fk advances, WS is updated
// ============================================================
module i2s_rx #(
    parameter integer CLK_DIV = 49,
    parameter integer HIGH    = 24
)(
    input  wire               clk,
    input  wire               rst,
    input  wire               sd,
    output reg                sck,
    output reg                ws,
    output reg                sample_valid,
    output reg signed [15:0]  sample_out
);

    localparam integer DIVW = $clog2(CLK_DIV);

    reg [DIVW-1:0] div;
    reg [5:0]      fk;
    reg [23:0]     shreg;

    wire [DIVW-1:0] div_n = (div == CLK_DIV-1) ? {DIVW{1'b0}} : div + 1'b1;
    wire rise_n = (div_n == {DIVW{1'b0}});
    wire fall_n = (div_n == HIGH);

    always @(posedge clk) begin
        if (rst) begin
            div          <= CLK_DIV-1;          // first clock after reset produces a rise
            fk           <= 6'd0;
            sck          <= 1'b0;
            ws           <= 1'b0;
            shreg        <= 24'd0;
            sample_valid <= 1'b0;
            sample_out   <= 16'sd0;
        end else begin
            sample_valid <= 1'b0;
            div          <= div_n;

            if (rise_n)
                sck <= 1'b1;
            else if (fall_n)
                sck <= 1'b0;

            if (fall_n) begin
                fk <= fk + 1'b1;
                ws <= ((fk + 6'd1) >= 6'd32) ? 1'b1 : 1'b0;
            end

            if (rise_n) begin
                if (fk >= 6'd1 && fk <= 6'd24)
                    shreg <= {shreg[22:0], sd};
                if (fk == 6'd25) begin
                    sample_out   <= shreg[23:8];
                    sample_valid <= 1'b1;
                end
            end
        end
    end

endmodule
