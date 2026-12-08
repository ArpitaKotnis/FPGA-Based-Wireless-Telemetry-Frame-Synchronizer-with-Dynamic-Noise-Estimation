`timescale 1ns/1ps

module delay_line #(
    parameter WIDTH = 16,
    parameter N_TAPS = 32
)(
    input  wire clk,
    input  wire rst,
    input  wire signed [WIDTH-1:0] data_in,
    input  wire en,

    input  wire [$clog2(N_TAPS)-1:0] tap_addr,
    output wire signed [WIDTH-1:0] tap_data
);

    reg signed [WIDTH-1:0] shift_reg [0:N_TAPS-1];
    integer i;

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < N_TAPS; i = i + 1)
                shift_reg[i] <= 0;
        end else if (en) begin
            for (i = N_TAPS-1; i > 0; i = i - 1)
                shift_reg[i] <= shift_reg[i-1];

            shift_reg[0] <= data_in;
        end
    end

    assign tap_data = shift_reg[tap_addr];

endmodule