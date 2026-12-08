`timescale 1ns/1ps

// ============================================================
// corr_squarer
// Squares the correlator output so it is in power units, matching
// the noise floor (mean of squared samples).
//
//   in_valid -> one clock -> out_valid (registered)
//
// IN_W: the correlator result is taken as a signed IN_W-bit value.
// With 16-bit samples and +/-1 Barker coefficients, an 11-tap result is at
// most about 360,000, so 24 bits (+/-8.3 million) is plenty. For a 12-bit
// ADC on the board, a smaller IN_W (16 to 18) saves multiplier resources.
// ============================================================
module corr_squarer #(
    parameter integer IN_W = 27
)(
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    in_valid,
    input  wire signed [IN_W-1:0]  corr_in,
    output reg                     out_valid,
    output reg  [2*IN_W-1:0]       corr_sq
);

    wire signed [2*IN_W-1:0] prod = corr_in * corr_in;

    always @(posedge clk) begin
        if (rst) begin
            out_valid <= 1'b0;
            corr_sq   <= {2*IN_W{1'b0}};
        end else begin
            out_valid <= in_valid;
            if (in_valid)
                corr_sq <= prod;
        end
    end

endmodule