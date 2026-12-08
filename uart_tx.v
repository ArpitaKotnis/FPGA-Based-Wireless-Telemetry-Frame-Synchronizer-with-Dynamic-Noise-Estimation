`timescale 1ns/1ps
// ============================================================
// uart_tx
// UART transmitter, 8 data bits, no parity, 1 stop bit (8N1), LSB first.
//
//   CLKS_PER_BIT = clk frequency / baud rate
//   50 MHz / 115200 = 434.03 -> 434 (error 0.007 %, far inside UART tolerance)
//
// Handshake: a byte is accepted at a clock edge when  valid && ready  are both high.
// 'ready' drops on that same edge and rises again after the stop bit, so the next
// byte can be offered back to back. The line idles high.
// One frame = 10 bit times: start (0), 8 data bits (LSB first), stop (1).
// ============================================================
module uart_tx #(
    parameter integer CLKS_PER_BIT = 434
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       valid,
    input  wire [7:0] data,
    output reg        ready,
    output reg        tx
);
    localparam [1:0] S_IDLE = 2'd0, S_START = 2'd1, S_DATA = 2'd2, S_STOP = 2'd3;
    localparam integer CW = $clog2(CLKS_PER_BIT + 1);

    reg [1:0]    st;
    reg [CW-1:0] cnt;
    reg [2:0]    bitn;
    reg [7:0]    sh;

    always @(posedge clk) begin
        if (rst) begin
            st    <= S_IDLE;
            cnt   <= {CW{1'b0}};
            bitn  <= 3'd0;
            sh    <= 8'd0;
            ready <= 1'b1;
            tx    <= 1'b1;
        end else begin
            case (st)
                S_IDLE: begin
                    tx <= 1'b1;
                    if (valid && ready) begin
                        sh    <= data;
                        ready <= 1'b0;
                        tx    <= 1'b0;                 // start bit begins
                        cnt   <= {CW{1'b0}};
                        st    <= S_START;
                    end
                end

                S_START: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt  <= {CW{1'b0}};
                        bitn <= 3'd0;
                        tx   <= sh[0];                 // first data bit (LSB)
                        st   <= S_DATA;
                    end else
                        cnt <= cnt + 1'b1;
                end

                S_DATA: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt <= {CW{1'b0}};
                        if (bitn == 3'd7) begin
                            tx <= 1'b1;                // stop bit
                            st <= S_STOP;
                        end else begin
                            sh   <= {1'b0, sh[7:1]};
                            tx   <= sh[1];
                            bitn <= bitn + 1'b1;
                        end
                    end else
                        cnt <= cnt + 1'b1;
                end

                S_STOP: begin
                    if (cnt == CLKS_PER_BIT - 1) begin
                        cnt   <= {CW{1'b0}};
                        ready <= 1'b1;
                        st    <= S_IDLE;
                    end else
                        cnt <= cnt + 1'b1;
                end
            endcase
        end
    end
endmodule
