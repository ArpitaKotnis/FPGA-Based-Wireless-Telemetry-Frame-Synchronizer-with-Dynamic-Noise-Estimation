`timescale 1ns/1ps

// ============================================================
// audio_frontend
//
// Turns the microphone samples into the envelope that telemetry_core expects.
// Bit-exact with gen_fe.py.
//
//   1. DC blocker (audio rate):   d = x - mean,  mean updated with a 1/2^DC1_SHIFT step
//   2. rectify:                   r = |d|
//   3. 80-sample running sum:     S = sum of the last CHIP values of r
//                                 (an 80-tap FIR with every tap equal, done as a
//                                  running sum: one add, one subtract, no MAC)
//   4. scale:                     f = (GAIN_NUM * S) >> GAIN_SHIFT
//   5. decimate by DEC:           keep one f every DEC audio samples
//   6. envelope DC removal:       out = f - mean,  mean updated with a 1/2^DC2_SHIFT step
//   7. clip to signed 16 bits
//
// Output samples arrive once every DEC input samples, with out_valid high
// for one clock. Outputs are causal: out depends only on past input.
//
// Means are kept as 32-bit values scaled by 2^16, so the update step keeps
// fractional precision.
// ============================================================
module audio_frontend #(
    parameter integer CHIP      = 80,     // audio samples per chip = FIR length
    parameter integer DEC       = 20,     // decimation factor
    parameter integer DC1_SHIFT = 10,     // audio-rate DC blocker time constant (2^10 samples)
    parameter integer DC2_SHIFT = 5,      // envelope DC tracker time constant (2^5 core samples)
    parameter integer GAIN_NUM  = 3,      // FIR gain = GAIN_NUM / 2^GAIN_SHIFT on top of the sum
    parameter integer GAIN_SHIFT= 8
)(
    input  wire                       clk,
    input  wire                       rst,
    input  wire                       in_valid,     // one microphone sample
    input  wire signed [15:0]         in_sample,

    output reg                        out_valid,    // one envelope sample every DEC inputs
    output reg  signed [15:0]         out_sample
);

    localparam integer ACC_W  = 24;                       // room for the running sum and the scaled output
    localparam integer CNT_W  = 16;
    localparam integer AW     = $clog2(CHIP);

    // ---------------- stage 1: DC blocker ----------------
    reg signed [31:0] m1;                                 // mean of the input, scaled by 2^16
    wire signed [31:0] x_scaled = {in_sample, 16'd0};     // in_sample << 16
    wire signed [31:0] m1_hi    = m1 >>> 16;              // integer part of the mean
    wire signed [31:0] d        = {{16{in_sample[15]}}, in_sample} - m1_hi;
    wire signed [31:0] m1_next  = m1 + ((x_scaled - m1) >>> DC1_SHIFT);

    // ---------------- stage 2: rectify ----------------
    wire [16:0] r = d[31] ? (~d[16:0] + 17'd1) : d[16:0];

    // ---------------- stage 3: running 80-sample sum ----------------
    reg [16:0]         win [0:CHIP-1];
    reg [AW-1:0]       wp;
    reg [ACC_W-1:0]    sum;
    wire [ACC_W-1:0]   sum_next = sum - win[wp] + r;

    // ---------------- stage 4: scale ----------------
    wire [ACC_W+1:0]   scaled   = (sum_next * GAIN_NUM) >> GAIN_SHIFT;   // unsigned, positive
    wire signed [31:0] f        = $signed({{(32-(ACC_W+2)){1'b0}}, scaled});

    // ---------------- stage 5: decimation ----------------
    reg [CNT_W-1:0]    dcnt;

    // ---------------- stage 6: envelope DC removal ----------------
    reg signed [31:0]  m2;                                // mean of the envelope, scaled by 2^16
    wire signed [31:0] m2_hi    = m2 >>> 16;
    wire signed [31:0] o        = f - m2_hi;
    wire signed [31:0] m2_next  = m2 + (((f <<< 16) - m2) >>> DC2_SHIFT);

    // ---------------- stage 7: clip ----------------
    wire signed [31:0] o_clip   = (o > 32767) ? 32767 : ((o < -32768) ? -32768 : o);

    integer q;
    always @(posedge clk) begin
        if (rst) begin
            m1        <= 32'sd0;
            m2        <= 32'sd0;
            wp        <= {AW{1'b0}};
            sum       <= {ACC_W{1'b0}};
            dcnt      <= {CNT_W{1'b0}};
            out_valid <= 1'b0;
            out_sample<= 16'sd0;
            for (q = 0; q < CHIP; q = q + 1)
                win[q] <= 17'd0;
        end else begin
            out_valid <= 1'b0;

            if (in_valid) begin
                m1        <= m1_next;
                win[wp]   <= r;
                wp        <= (wp == CHIP-1) ? {AW{1'b0}} : wp + 1'b1;
                sum       <= sum_next;

                if (dcnt == DEC-1) begin
                    dcnt       <= {CNT_W{1'b0}};
                    m2         <= m2_next;
                    out_valid  <= 1'b1;
                    out_sample <= o_clip[15:0];
                end else begin
                    dcnt <= dcnt + 1'b1;
                end
            end
        end
    end

endmodule
