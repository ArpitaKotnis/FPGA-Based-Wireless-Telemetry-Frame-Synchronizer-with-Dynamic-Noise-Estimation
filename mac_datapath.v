`timescale 1ns/1ps

module mac_datapath (
    input  wire clk,
    input  wire rst,

    // control signals
    input  wire acc_en,
    input  wire acc_clr,

    input  wire [1:0] mode,

    // inputs from delay lines / coeff bank
    input  wire signed [15:0] tap_a_data,
    input  wire signed [15:0] coeff_data,

    // output
    output wire signed [39:0] acc_out
);

reg [4:0] shift_val;

	  always @(*) begin
		  case (mode)
			  2'b00: shift_val = 5'd8; // FIR → divide by 256
			  2'b01: shift_val = 5'd5; // Moving Avg (32 samples → divide by 32)
			  2'b10: shift_val = 5'd0; // Cross-correlation → no scaling
			  2'b11: shift_val = 5'd5; // Squared power (noise floor) -> divide by 32
			  default: shift_val = 5'd0;
		  endcase
	  end
    // ---------- MUX ----------
    reg signed [15:0] mult_a, mult_b;


    always @(*) begin
        case (mode)
            2'b00: begin // FIR
                mult_a = tap_a_data;
                mult_b = coeff_data;
            end

            2'b01: begin // Moving Average
                mult_a = tap_a_data;
                mult_b = 16'd1;
            end

            2'b10: begin // Cross-correlation
                mult_a = tap_a_data;
                mult_b = coeff_data;
            end
				
				2'b11: begin // Squared power: sample x itself
					mult_a = tap_a_data;
					mult_b = tap_a_data;
				end

            default: begin
                mult_a = 0;
                mult_b = 0;
            end
        endcase
    end

    // ---------- MULTIPLIER ----------
    reg signed [31:0] product;

    always @(posedge clk) begin
        product <= mult_a * mult_b;
    end

    // ---------- ACCUMULATOR ----------
    reg signed [39:0] acc_reg;

    always @(posedge clk) begin
        if (rst || acc_clr)
            acc_reg <= 0;
        else if (acc_en)
            acc_reg <= acc_reg + product;
    end

    assign acc_out = acc_reg >>> shift_val;

endmodule