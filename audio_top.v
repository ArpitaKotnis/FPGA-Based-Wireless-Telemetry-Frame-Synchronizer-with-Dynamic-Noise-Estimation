`timescale 1ns/1ps
// ============================================================
// audio_top  -  board top level for the DE10-Lite (MAX 10 10M50DAF484C7G)
//
// Pins (from the DE10-Lite manual, Table 3-7 and Table 3-3):
//   CLOCK_50   PIN_P11   50 MHz oscillator
//   KEY0       PIN_B8    reset button (active low, assumed - confirm on the board)
//   LEDR[3:0]  A8,A9,A10,B10   status LEDs
//   mic_sck    PIN_V10 (GPIO_0, header pin 1)   INMP441 SCK, FPGA output
//   mic_ws     PIN_V9  (GPIO_2, header pin 3)   INMP441 WS,  FPGA output
//   mic_sd     PIN_V8  (GPIO_4, header pin 5)   INMP441 SD,  FPGA input
//   uart_tx    PIN_V7  (GPIO_6, header pin 7)   to the adapter RXD
//   uart_rx    PIN_W6  (GPIO_8, header pin 9)   from the adapter TXD (reserved, not used yet)
//
// Clocking: 50 MHz. I2S: SCK = 50 MHz / 49 = 1.0204 MHz, sample rate 15,943.9 Hz.
//           UART: 50 MHz / 434 = 115,207 baud (0.007 % from 115,200).
//
// Status LEDs (each stretched to about 0.25 s so a short event is visible):
//   LEDR0  a lock was accepted by the frame sync FSM
//   LEDR1  a frame was accepted (ok_count changed)
//   LEDR2  a start-byte rejection (bad_start_count changed)
//   LEDR3  a CRC rejection (bad_crc_count changed)
// ============================================================
module audio_top (
    input  wire       CLOCK_50,
    input  wire       KEY0,
    output wire [3:0] LEDR,
    output wire       mic_sck,
    output wire       mic_ws,
    input  wire       mic_sd,
    output wire       uart_tx,
    input  wire       uart_rx
);
    // ---------------- reset ----------------
    // KEY0 is active low. Synchronise it, and hold reset for about 0.3 us after power-up.
    reg [2:0]  key_sync;
    reg [4:0]  pon_cnt = 5'd0;
    always @(posedge CLOCK_50) begin
        key_sync <= {key_sync[1:0], ~KEY0};
        if (pon_cnt != 5'd31) pon_cnt <= pon_cnt + 1'b1;
    end
    wire rst = key_sync[2] | (pon_cnt != 5'd31);

    // ---------------- microphone receiver ----------------
    wire        i2s_sv;
    wire signed [15:0] i2s_s;
    i2s_rx #(.CLK_DIV(49), .HIGH(24)) u_i2s (
        .clk(CLOCK_50), .rst(rst), .sd(mic_sd),
        .sck(mic_sck), .ws(mic_ws),
        .sample_valid(i2s_sv), .sample_out(i2s_s)
    );

    // ---------------- front end ----------------
    wire        fe_ov;
    wire signed [15:0] fe_s;
    audio_frontend u_fe (
        .clk(CLOCK_50), .rst(rst),
        .in_valid(i2s_sv), .in_sample(i2s_s),
        .out_valid(fe_ov), .out_sample(fe_s)
    );

    // ---------------- detection, decoding and FIFO ----------------
    wire        core_ready, core_overrun, core_fifo_empty, core_fifo_full, core_fifo_over;
    wire [7:0]  core_fifo_data, ok_count, bs_count, bc_count, frame_id;
    wire [4:0]  core_fifo_count;
    wire        core_lock;
    wire        pk_rd_en;

    audio_core u_core (
        .clk(CLOCK_50), .rst(rst),
        .env_valid(fe_ov), .env_in(fe_s),
        .ready(core_ready), .overrun(core_overrun),
        .fifo_rd_en(pk_rd_en), .fifo_rd_data(core_fifo_data),
        .fifo_empty(core_fifo_empty), .fifo_full(core_fifo_full),
        .fifo_count(core_fifo_count), .fifo_overflow(core_fifo_over),
        .ok_count(ok_count), .bad_start_count(bs_count), .bad_crc_count(bc_count),
        .fsm_lock(core_lock), .frame_id(frame_id)
    );

    // ---------------- UART packet path ----------------
    wire        tx_ready, tx_valid;
    wire [7:0]  tx_data;
    uart_packetizer u_pk (
        .clk(CLOCK_50), .rst(rst),
        .fifo_count(core_fifo_count), .fifo_rd_data(core_fifo_data), .fifo_rd_en(pk_rd_en),
        .ok_count(ok_count), .bad_start_count(bs_count), .bad_crc_count(bc_count),
        .tx_ready(tx_ready), .tx_valid(tx_valid), .tx_data(tx_data)
    );

    uart_tx #(.CLKS_PER_BIT(434)) u_tx (
        .clk(CLOCK_50), .rst(rst),
        .valid(tx_valid), .data(tx_data),
        .ready(tx_ready), .tx(uart_tx)
    );

    // uart_rx is reserved for a future command channel and is not used yet
    wire unused_rx = uart_rx;

    // ---------------- status LEDs ----------------
    // Each LED is held for about 0.25 s after its event (12.5 M clocks at 50 MHz).
    localparam integer HOLD = 25'd12_500_000;

    reg [7:0] ok_q, bs_q, bc_q;
    always @(posedge CLOCK_50) begin
        ok_q <= ok_count;
        bs_q <= bs_count;
        bc_q <= bc_count;
    end
    wire ev_ok = (ok_count != ok_q);
    wire ev_bs = (bs_count != bs_q);
    wire ev_bc = (bc_count != bc_q);

    reg [24:0] h0, h1, h2, h3;
    always @(posedge CLOCK_50) begin
        h0 <= core_lock ? HOLD : (h0 != 0 ? h0 - 1'b1 : 25'd0);
        h1 <= ev_ok     ? HOLD : (h1 != 0 ? h1 - 1'b1 : 25'd0);
        h2 <= ev_bs     ? HOLD : (h2 != 0 ? h2 - 1'b1 : 25'd0);
        h3 <= ev_bc     ? HOLD : (h3 != 0 ? h3 - 1'b1 : 25'd0);
    end
    assign LEDR = {h3 != 0, h2 != 0, h1 != 0, h0 != 0};

endmodule
