`timescale 1ns/1ps
// ============================================================
// uart_packetizer
// Reads accepted payloads from the FIFO and sends one packet per frame to the laptop.
//
// Packet (7 bytes on the wire, in this order):
//   0xA7          sync byte
//   ok            accepted frames so far        (0..255, saturating counter from the core)
//   p0, p1        the two payload bytes of the frame
//   bad_start     start-byte rejections so far
//   bad_crc       CRC rejections so far
//   checksum      XOR of ok, p0, p1, bad_start, bad_crc
//
// A packet is sent whenever the FIFO holds at least two bytes (one payload).
// The counters are latched at the moment the payload is popped.
//
// Handshake with uart_tx: a byte is offered when tx_ready is high, and it is
// accepted when tx_valid is high while tx_ready falls (uart_tx does this on the same edge).
// ============================================================
module uart_packetizer (
    input  wire       clk,
    input  wire       rst,

    // FIFO side
    input  wire [4:0] fifo_count,
    input  wire [7:0] fifo_rd_data,
    output reg        fifo_rd_en,

    // status from the core
    input  wire [7:0] ok_count,
    input  wire [7:0] bad_start_count,
    input  wire [7:0] bad_crc_count,

    // UART side
    input  wire       tx_ready,
    output reg        tx_valid,
    output reg [7:0]  tx_data
);
    localparam [1:0] P_IDLE = 2'd0, P_POP1 = 2'd1, P_POP2 = 2'd2, P_SEND = 2'd3;
    localparam integer NBYTES = 7;

    reg [1:0] st;
    reg [2:0] i;
    reg [7:0] ok_l, bs_l, bc_l, p0_l, p1_l;
    wire [7:0] chk = ok_l ^ p0_l ^ p1_l ^ bs_l ^ bc_l;

    // the byte at index i of the packet
    reg [7:0] cur;
    always @(*) begin
        case (i)
            3'd0: cur = 8'hA7;
            3'd1: cur = ok_l;
            3'd2: cur = p0_l;
            3'd3: cur = p1_l;
            3'd4: cur = bs_l;
            3'd5: cur = bc_l;
            default: cur = chk;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            st         <= P_IDLE;
            i          <= 3'd0;
            fifo_rd_en <= 1'b0;
            tx_valid   <= 1'b0;
            tx_data    <= 8'd0;
            ok_l <= 8'd0; bs_l <= 8'd0; bc_l <= 8'd0; p0_l <= 8'd0; p1_l <= 8'd0;
        end else begin
            fifo_rd_en <= 1'b0;

            case (st)
                P_IDLE: begin
                    if (fifo_count >= 5'd2 && !tx_valid) begin
                        ok_l <= ok_count;
                        bs_l <= bad_start_count;
                        bc_l <= bad_crc_count;
                        fifo_rd_en <= 1'b1;            // pop byte 0 (takes effect next cycle)
                        st <= P_POP1;
                    end
                end

                P_POP1: begin
                    // byte 0 was popped at the end of this cycle's predecessor: the head is byte 0 now
                    p0_l       <= fifo_rd_data;
                    fifo_rd_en <= 1'b1;                // pop byte 1 at the end of the next cycle
                    st         <= P_POP2;
                end

                P_POP2: begin
                    p1_l <= fifo_rd_data;              // head is byte 1 now
                    i    <= 3'd0;
                    st   <= P_SEND;
                end

                P_SEND: begin
                    if (!tx_valid && tx_ready) begin
                        tx_valid <= 1'b1;
                        tx_data  <= cur;
                    end else if (tx_valid && !tx_ready) begin
                        // accepted by uart_tx on the previous edge
                        tx_valid <= 1'b0;
                        if (i == NBYTES-1)
                            st <= P_IDLE;
                        else
                            i <= i + 1'b1;
                    end
                end

                default: st <= P_IDLE;
            endcase
        end
    end
endmodule
