`timescale 1ns/1ps

module mac_controller #(
    parameter integer N_TAPS = 32
)(
    input  wire clk,
    input  wire rst,
    input  wire start,

    output reg  [$clog2(N_TAPS)-1:0] tap_addr,

    // control to datapath
    output reg acc_en,
    output reg acc_clr,

    // output signals
    output reg result_valid,
    output reg busy
);

    // FSM states
    localparam [2:0] S_IDLE       = 3'd0,
                     S_COMPUTE    = 3'd1,
							S_WAIT_COEFF = 3'd2,
                     S_WAIT_MULT  = 3'd3,
                     S_ACCUMULATE = 3'd4,
                     S_DONE       = 3'd5;

    reg [2:0] state;
    reg [$clog2(N_TAPS)-1:0] k;

    always @(posedge clk) begin
        if (rst) begin
            state        <= S_IDLE;
            tap_addr     <= 0;
            k            <= 0;
            acc_en       <= 0;
            acc_clr      <= 0;
            result_valid <= 0;
            busy         <= 0;
        end else begin
            // default signals
            acc_en       <= 0;
            acc_clr      <= 0;
            result_valid <= 0;

            case (state)
                S_IDLE: begin
                    busy <= 0;
                    if (start) begin
                        busy    <= 1;
                        acc_clr <= 1;
                        k       <= 0;
                        tap_addr<= 0;
                        state   <= S_COMPUTE;
                    end
                end

                S_COMPUTE: begin
                    tap_addr <= k;
                    state    <= S_WAIT_COEFF;
                end
					 
					  S_WAIT_COEFF: begin
                    state <= S_WAIT_MULT;
                end

                S_WAIT_MULT: begin
                    state <= S_ACCUMULATE;
                end

                S_ACCUMULATE: begin
                    acc_en <= 1;

                    if (k == N_TAPS - 1) begin
                        state <= S_DONE;
                    end else begin
                        k     <= k + 1;
                        state <= S_COMPUTE;
                    end
                end

                S_DONE: begin
                    result_valid <= 1;
                    busy         <= 0;
                    state        <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule