`timescale 1ns/1ps

module config_register (
    input  wire clk,
    input  wire rst,
    input  wire mode_write,
    input  wire [1:0] mode_in,

    output reg  [1:0] mode,
    output reg        mode_changed
);

    reg [1:0] prev_mode;

    always @(posedge clk) begin
        if (rst) begin
            mode <= 0;
            prev_mode <= 0;
            mode_changed <= 0;
        end else begin
            mode_changed <= 0;

            if (mode_write) begin
                mode <= mode_in;

                if (mode_in != prev_mode)
                    mode_changed <= 1;

                prev_mode <= mode_in;
            end
        end
    end

endmodule