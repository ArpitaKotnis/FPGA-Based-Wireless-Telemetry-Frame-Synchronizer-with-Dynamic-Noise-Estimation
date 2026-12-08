`timescale 1ns/1ps
// ============================================================
// coeff_loader_audio
// Runs once after reset.
//   1. writes the 47-tap matched template into the correlator coefficient RAM,
//      stored reversed (address k holds T[46-k]) because delay_line keeps the newest
//      sample at tap 0
//   2. sets the correlator MAC to mode 2'b10 (cross-correlation, no scaling)
//      and the noise MAC to mode 2'b11 (squared power, shift 5)
//   3. raises 'ready'
// Values are generated from gen_core.py (COEFF), the same table the golden model uses.
// ============================================================
module coeff_loader_audio (
    input  wire                 clk,
    input  wire                 rst,
    output reg                  c_we,
    output reg  [5:0]           c_waddr,
    output reg  signed [15:0]   c_wdata,
    output reg                  c_mode_write,
    output reg  [1:0]           c_mode_in,
    output reg                  n_mode_write,
    output reg  [1:0]           n_mode_in,
    output reg                  ready
);
    localparam integer NT = 47;

    function signed [15:0] coeff_val;
        input [5:0] k;
        begin
            case (k)
            6'd0: coeff_val = -16'sd5;
            6'd1: coeff_val = -16'sd10;
            6'd2: coeff_val = -16'sd15;
            6'd3: coeff_val = -16'sd20;
            6'd4: coeff_val = -16'sd9;
            6'd5: coeff_val = 16'sd2;
            6'd6: coeff_val = 16'sd13;
            6'd7: coeff_val = 16'sd24;
            6'd8: coeff_val = 16'sd13;
            6'd9: coeff_val = 16'sd2;
            6'd10: coeff_val = -16'sd9;
            6'd11: coeff_val = -16'sd20;
            6'd12: coeff_val = -16'sd20;
            6'd13: coeff_val = -16'sd20;
            6'd14: coeff_val = -16'sd20;
            6'd15: coeff_val = -16'sd20;
            6'd16: coeff_val = -16'sd9;
            6'd17: coeff_val = 16'sd2;
            6'd18: coeff_val = 16'sd13;
            6'd19: coeff_val = 16'sd24;
            6'd20: coeff_val = 16'sd13;
            6'd21: coeff_val = 16'sd2;
            6'd22: coeff_val = -16'sd9;
            6'd23: coeff_val = -16'sd20;
            6'd24: coeff_val = -16'sd20;
            6'd25: coeff_val = -16'sd20;
            6'd26: coeff_val = -16'sd20;
            6'd27: coeff_val = -16'sd20;
            6'd28: coeff_val = -16'sd20;
            6'd29: coeff_val = -16'sd20;
            6'd30: coeff_val = -16'sd20;
            6'd31: coeff_val = -16'sd20;
            6'd32: coeff_val = -16'sd9;
            6'd33: coeff_val = 16'sd2;
            6'd34: coeff_val = 16'sd13;
            6'd35: coeff_val = 16'sd24;
            6'd36: coeff_val = 16'sd24;
            6'd37: coeff_val = 16'sd24;
            6'd38: coeff_val = 16'sd24;
            6'd39: coeff_val = 16'sd24;
            6'd40: coeff_val = 16'sd24;
            6'd41: coeff_val = 16'sd24;
            6'd42: coeff_val = 16'sd24;
            6'd43: coeff_val = 16'sd24;
            6'd44: coeff_val = 16'sd18;
            6'd45: coeff_val = 16'sd12;
            6'd46: coeff_val = 16'sd6;
                default: coeff_val = 16'sd0;
            endcase
        end
    endfunction

    reg [1:0] st;
    reg [5:0] k;

    always @(posedge clk) begin
        if (rst) begin
            st           <= 2'd0;
            k            <= 6'd0;
            c_we         <= 1'b0;
            c_waddr      <= 6'd0;
            c_wdata      <= 16'sd0;
            c_mode_write <= 1'b0;
            c_mode_in    <= 2'b00;
            n_mode_write <= 1'b0;
            n_mode_in    <= 2'b00;
            ready        <= 1'b0;
        end else begin
            c_we         <= 1'b0;
            c_mode_write <= 1'b0;
            n_mode_write <= 1'b0;
            case (st)
                2'd0: begin                          // write coefficients
                    c_we    <= 1'b1;
                    c_waddr <= k;
                    c_wdata <= coeff_val(k);
                    if (k == NT-1) st <= 2'd1;
                    else           k  <= k + 1'b1;
                end
                2'd1: begin                          // set modes
                    c_mode_write <= 1'b1;  c_mode_in <= 2'b10;
                    n_mode_write <= 1'b1;  n_mode_in <= 2'b11;
                    st <= 2'd2;
                end
                default: ready <= 1'b1;
            endcase
        end
    end
endmodule
