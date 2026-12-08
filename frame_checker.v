`timescale 1ns/1ps

// ============================================================
// frame_checker
// Sits between payload_sampler and payload_fifo and rejects garbage frames.
//
// Frame format (first bit sent = MSB of each byte):
//
//     [START_BYTE] [payload 0] ... [payload N-1] [CRC-8]
//
// CRC-8: polynomial 0x07 (x^8 + x^2 + x + 1), initial value 0x00, no reflection,
// no final XOR, computed over the start byte and all payload bytes.
//
// Behaviour:
//   - lock_pulse (from the frame sync FSM) starts a new frame.
//   - The first decoded byte is compared with START_BYTE immediately. On a
//     mismatch the frame is dropped at once and 'abort' pulses, so the FSM can
//     leave READ_PAYLOAD and go back to searching without waiting for the rest.
//   - Payload bytes are held in a small buffer, not sent anywhere yet.
//   - When the CRC byte arrives it is compared with the CRC computed over the
//     start byte and payload. Only if it matches are the payload bytes written
//     to the FIFO (one per clock). The start byte and CRC byte are not forwarded.
//
// Pulses and counters (8-bit, saturating at 255):
//   frame_ok / ok_count               accepted frames
//   bad_start / bad_start_count       dropped at the start byte
//   bad_crc / bad_crc_count           start byte matched but the CRC did not
//   Every lock ends in exactly one of these three.
//
// Assumptions: byte_valid pulses are at least 2 clocks apart (they are 8 samples
// apart or more), and no new lock_pulse arrives while a frame is being released
// to the FIFO (the release takes PAYLOAD_BYTES clocks right after the CRC byte).
// ============================================================
module frame_checker #(
    parameter integer PAYLOAD_BYTES = 2,
    parameter [7:0]   START_BYTE    = 8'hA5
)(
    input  wire        clk,
    input  wire        rst,

    // from the frame sync FSM and the payload sampler
    input  wire        lock_pulse,
    input  wire        byte_valid,
    input  wire [7:0]  byte_data,

    // back to the frame sync FSM
    output reg         abort,

    // to the FIFO
    output reg         wr_en,
    output reg  [7:0]  wr_data,

    // verdicts
    output reg         frame_ok,
    output reg         bad_start,
    output reg         bad_crc,
    output reg  [7:0]  ok_count,
    output reg  [7:0]  bad_start_count,
    output reg  [7:0]  bad_crc_count
);

    localparam [2:0] K_IDLE    = 3'd0,
                     K_START   = 3'd1,
                     K_BODY    = 3'd2,
                     K_CRC     = 3'd3,
                     K_RELEASE = 3'd4;

    reg [2:0] state;
    reg [7:0] crc;
    reg [7:0] idx;                       // payload byte index while collecting / releasing
    reg [7:0] pbuf [0:PAYLOAD_BYTES-1];

    // one byte of CRC-8, polynomial 0x07, MSB first
    function [7:0] crc8_update;
        input [7:0] c_in;
        input [7:0] d;
        reg   [7:0] c;
        integer     i;
        begin
            c = c_in ^ d;
            for (i = 0; i < 8; i = i + 1)
                c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
            crc8_update = c;
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            state           <= K_IDLE;
            crc             <= 8'd0;
            idx             <= 8'd0;
            abort           <= 1'b0;
            wr_en           <= 1'b0;
            wr_data         <= 8'd0;
            frame_ok        <= 1'b0;
            bad_start       <= 1'b0;
            bad_crc         <= 1'b0;
            ok_count        <= 8'd0;
            bad_start_count <= 8'd0;
            bad_crc_count   <= 8'd0;
        end else begin
            // one-clock pulses
            abort     <= 1'b0;
            wr_en     <= 1'b0;
            frame_ok  <= 1'b0;
            bad_start <= 1'b0;
            bad_crc   <= 1'b0;

            if (lock_pulse) begin
                // a new lock always starts a fresh frame
                state <= K_START;
                crc   <= 8'd0;
                idx   <= 8'd0;
            end else begin
                case (state)
                    K_IDLE: begin
                        // nothing to do until the next lock
                    end

                    K_START: begin
                        if (byte_valid) begin
                            if (byte_data == START_BYTE) begin
                                crc   <= crc8_update(8'd0, byte_data);
                                idx   <= 8'd0;
                                state <= K_BODY;
                            end else begin
                                // wrong start byte: drop the frame now
                                abort     <= 1'b1;
                                bad_start <= 1'b1;
                                if (bad_start_count != 8'hFF)
                                    bad_start_count <= bad_start_count + 1'b1;
                                state <= K_IDLE;
                            end
                        end
                    end

                    K_BODY: begin
                        if (byte_valid) begin
                            pbuf[idx] <= byte_data;
                            crc       <= crc8_update(crc, byte_data);
                            if (idx == PAYLOAD_BYTES - 1)
                                state <= K_CRC;
                            else
                                idx <= idx + 1'b1;
                        end
                    end

                    K_CRC: begin
                        if (byte_valid) begin
                            if (byte_data == crc) begin
                                frame_ok <= 1'b1;
                                if (ok_count != 8'hFF)
                                    ok_count <= ok_count + 1'b1;
                                idx   <= 8'd0;
                                state <= K_RELEASE;
                            end else begin
                                bad_crc <= 1'b1;
                                if (bad_crc_count != 8'hFF)
                                    bad_crc_count <= bad_crc_count + 1'b1;
                                state <= K_IDLE;
                            end
                        end
                    end

                    K_RELEASE: begin
                        wr_en   <= 1'b1;
                        wr_data <= pbuf[idx];
                        if (idx == PAYLOAD_BYTES - 1)
                            state <= K_IDLE;
                        else
                            idx <= idx + 1'b1;
                    end

                    default: state <= K_IDLE;
                endcase
            end
        end
    end

endmodule