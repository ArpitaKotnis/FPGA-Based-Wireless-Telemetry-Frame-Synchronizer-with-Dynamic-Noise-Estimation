`timescale 1ns/1ps

// ============================================================
// manchester_dec
//
// Turns the envelope samples of the payload into bits.
//
//   One bit = 2 chips = 8 core samples: 4 samples for the first chip,
//   4 samples for the second chip.
//     bit 1 (ON, then OFF)  -> first half louder   -> HHHHLLLL
//     bit 0 (OFF, then ON)  -> second half louder  -> LLLLHHHH
//
//   decision:  S1 = sum of the first 4 samples,
//              S2 = sum of the last 4 samples,
//              bit = 1 if S1 > S2, else 0.
//
// The grouping counter restarts on lock_pulse, so the 8-sample groups begin
// exactly at the end of the preamble. 'reading' gates the decoder: it only
// runs while the frame sync FSM is in READ_PAYLOAD.
//
// Outputs (one clock wide):
//   bit_valid  a bit has been decided (every 8th enabled sample)
//   bit_out    the decided bit
//
// Assumption: sample_valid pulses are at least one clock apart. The core
// presents one envelope sample per sample_valid.
// ============================================================
module manchester_dec #(
    parameter integer SAMPLE_W = 16,
    parameter integer HALF     = 4            // core samples per chip
)(
    input  wire                        clk,
    input  wire                        rst,
    input  wire                        lock_pulse,
    input  wire                        reading,
    input  wire                        sample_valid,
    input  wire signed [SAMPLE_W-1:0]  sample_in,

    output reg                         bit_valid,
    output reg                         bit_out
);

    localparam integer SUM_W = SAMPLE_W + 4;          // 4 samples of SAMPLE_W bits: no overflow
    localparam integer CNT_W = 4;                     // counts 0 .. 2*HALF-1

    reg [CNT_W-1:0]         cnt;
    reg signed [SUM_W-1:0]  s1, s2;

    // the sum including the sample arriving now (used on the last sample of each half)
    wire signed [SUM_W-1:0] in_ext = {{(SUM_W-SAMPLE_W){sample_in[SAMPLE_W-1]}}, sample_in};

    always @(posedge clk) begin
        if (rst) begin
            cnt       <= {CNT_W{1'b0}};
            s1        <= {SUM_W{1'b0}};
            s2        <= {SUM_W{1'b0}};
            bit_valid <= 1'b0;
            bit_out   <= 1'b0;
        end else begin
            bit_valid <= 1'b0;

            if (lock_pulse) begin
                cnt <= {CNT_W{1'b0}};
                s1  <= {SUM_W{1'b0}};
                s2  <= {SUM_W{1'b0}};
            end else if (reading && sample_valid) begin
                if (cnt < HALF) begin
                    s1 <= (cnt == 0) ? in_ext : s1 + in_ext;
                end else begin
                    s2 <= (cnt == HALF) ? in_ext : s2 + in_ext;
                end

                if (cnt == 2*HALF - 1) begin
                    // last sample of the second half: decide now
                    bit_valid <= 1'b1;
                    bit_out   <= (s1 > (s2 + in_ext)) ? 1'b1 : 1'b0;   // first half louder => 1
                    cnt       <= {CNT_W{1'b0}};
                end else begin
                    cnt <= cnt + 1'b1;
                end
            end
        end
    end

endmodule
