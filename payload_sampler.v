`timescale 1ns/1ps

// ============================================================
// payload_sampler
//
// After the frame sync FSM locks, this turns the incoming samples into bytes.
//
//   lock_pulse     one clock at lock: clears the bit and byte counters
//   reading        high while payload samples are arriving (from the FSM)
//   sample_valid   one pulse per new sample (the same pulse as the FSM's in_valid)
//   sample_in      the newest sample
//
// Bit decision: sample >= 0 -> bit 1, sample < 0 -> bit 0 (the same +A / -A
// scheme as the Barker preamble). The first bit received is the MSB of the byte.
//
// SPB = samples per bit. With SPB = 1 every sample is one bit. With SPB > 1
// the decision is taken at the centre sample of each bit.
//
// The FSM's PAYLOAD_LEN must equal PAYLOAD_BYTES * 8 * SPB.
//
// Outputs (registered, one clock wide):
//   byte_valid  a byte just completed
//   byte_data   the byte
//   last_byte   high together with byte_valid on the final byte of the packet
//
// Assumption: sample_valid pulses are at least 2 clocks apart, and lock_pulse
// comes before the first payload sample (true for the FSM: it passes through
// S_SYNC_LOCK before S_READ_PAYLOAD).
// ============================================================
module payload_sampler #(
    parameter integer SPB           = 1,
    parameter integer PAYLOAD_BYTES = 2,
    parameter integer SAMPLE_W      = 16,
    parameter integer CNT_W         = 8
)(
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         sample_valid,
    input  wire signed [SAMPLE_W-1:0]   sample_in,
    input  wire                         lock_pulse,
    input  wire                         reading,

    output reg                          byte_valid,
    output reg  [7:0]                   byte_data,
    output reg                          last_byte
);

    localparam integer CENTER = SPB / 2;

    reg [CNT_W-1:0] phase;      // position inside the current bit, 0 .. SPB-1
    reg [CNT_W-1:0] byte_cnt;   // bytes completed in this packet
    reg [2:0]       bit_cnt;    // bits collected in the current byte
    reg [7:0]       shifter;

    wire bit_val = ~sample_in[SAMPLE_W-1];   // sign bit 0 (>= 0) -> 1

    always @(posedge clk) begin
        if (rst) begin
            phase      <= {CNT_W{1'b0}};
            byte_cnt   <= {CNT_W{1'b0}};
            bit_cnt    <= 3'd0;
            shifter    <= 8'd0;
            byte_valid <= 1'b0;
            byte_data  <= 8'd0;
            last_byte  <= 1'b0;
        end else begin
            byte_valid <= 1'b0;
            last_byte  <= 1'b0;

            if (lock_pulse) begin
                phase    <= {CNT_W{1'b0}};
                byte_cnt <= {CNT_W{1'b0}};
                bit_cnt  <= 3'd0;
                shifter  <= 8'd0;
            end else if (reading && sample_valid) begin
                if (phase == CENTER) begin
                    shifter <= {shifter[6:0], bit_val};

                    if (bit_cnt == 3'd7) begin
                        byte_data  <= {shifter[6:0], bit_val};
                        byte_valid <= 1'b1;
                        last_byte  <= (byte_cnt == PAYLOAD_BYTES - 1);
                        byte_cnt   <= byte_cnt + 1'b1;
                        bit_cnt    <= 3'd0;
                    end else begin
                        bit_cnt <= bit_cnt + 1'b1;
                    end
                end

                if (phase == SPB - 1)
                    phase <= {CNT_W{1'b0}};
                else
                    phase <= phase + 1'b1;
            end
        end
    end

endmodule