`timescale 1ns/1ps
// Test for uart_packetizer + uart_tx + payload_fifo.
// The bit period is 8 clocks here (the design uses 434 at 50 MHz / 115200 baud); the
// logic is identical. An independent receiver model decodes the TX line and checks every packet.
module tb_uart;
    localparam integer CPB = 8;

    reg clk = 0;
    always #10 clk = ~clk;
    reg rst = 1'b1;

    // FIFO (driven by the test, the way audio_core would drive it)
    reg        f_wr_en = 1'b0;
    reg  [7:0] f_wr_data = 8'd0;
    wire       f_rd_en;
    wire [7:0] f_rd_data;
    wire       f_empty, f_full, f_over;
    wire [4:0] f_count;
    payload_fifo #(.WIDTH(8), .DEPTH(16)) u_fifo (
        .clk(clk), .rst(rst), .wr_en(f_wr_en), .wr_data(f_wr_data),
        .rd_en(f_rd_en), .rd_data(f_rd_data),
        .full(f_full), .empty(f_empty), .count(f_count), .overflow(f_over));

    reg [7:0] ok_c = 0, bs_c = 0, bc_c = 0;

    wire       tx_ready, tx_valid, tx_line;
    wire [7:0] tx_data;
    uart_packetizer u_pk (
        .clk(clk), .rst(rst),
        .fifo_count(f_count), .fifo_rd_data(f_rd_data), .fifo_rd_en(f_rd_en),
        .ok_count(ok_c), .bad_start_count(bs_c), .bad_crc_count(bc_c),
        .tx_ready(tx_ready), .tx_valid(tx_valid), .tx_data(tx_data));

    uart_tx #(.CLKS_PER_BIT(CPB)) u_tx (
        .clk(clk), .rst(rst), .valid(tx_valid), .data(tx_data),
        .ready(tx_ready), .tx(tx_line));

    // ---------------- independent receiver model (always listening) ----------------
    reg [7:0] rx_bytes [0:63];
    integer   n_rx;
    integer   rx_cnt, rx_bit;
    reg       rx_busy;
    reg [7:0] rx_sh;
    reg       tx_prev;
    initial begin n_rx = 0; rx_busy = 0; rx_cnt = 0; rx_bit = 0; tx_prev = 1'b1; rx_sh = 8'd0; end
    always @(posedge clk) begin
        tx_prev <= tx_line;
        if (!rx_busy) begin
            if (tx_prev && !tx_line) begin          // falling edge: start bit
                rx_busy <= 1'b1;
                rx_cnt  <= 1;                       // edge is at the start of the start bit
                rx_bit  <= 0;
            end
        end else begin
            rx_cnt <= rx_cnt + 1;
            // data bit b is sampled in the middle of its slot: rx_cnt = CPB*(b+1) + CPB/2
            if (rx_bit < 8 && rx_cnt == CPB*(rx_bit+1) + CPB/2) begin
                rx_sh[rx_bit] <= tx_line;
                rx_bit <= rx_bit + 1;
            end
            // stop bit: middle of slot 9 (start bit + 8 data bits come before it)
            if (rx_bit == 8 && rx_cnt == CPB*9 + CPB/2) begin
                if (tx_line !== 1'b1) $display("[UART] framing error: stop bit low (byte #%0d)", n_rx);
                rx_bytes[n_rx] = rx_sh;
                $display("[RX] byte %0d = %h at t=%0t", n_rx, rx_sh, $time);
                n_rx    <= n_rx + 1;
                rx_busy <= 1'b0;
            end
        end
    end

    // ---------------- test sequence ----------------
    integer errs, pk, j;
    reg [7:0] exp [0:20];
    reg [7:0] chk;

    task push;
        input [7:0] v;
    begin
        @(negedge clk); f_wr_data = v; f_wr_en = 1'b1;
        @(negedge clk); f_wr_en = 1'b0;
    end
    endtask

    initial begin
        errs = 0;
        repeat (4) @(posedge clk); rst = 1'b0;
        repeat (5) @(posedge clk);

        // 1. one byte alone must not start a packet
        push(8'h4F);
        repeat (400) @(posedge clk);
        if (tx_line !== 1'b1 || n_rx != 0) begin errs = errs + 1; $display("[FAIL] packet started with one byte"); end
        else $display("[ok]   no packet with a single byte in the FIFO");

        // 2. packet 1: payload 4F C5, ok=1, bad_start=0, bad_crc=0
        ok_c = 1; bs_c = 0; bc_c = 0;
        push(8'hC5);
        wait (n_rx == 7);
        repeat (20) @(posedge clk);

        // 3. packet 2: payload 9A 54, ok=2, bad_start=1, bad_crc=0
        //    counters are latched when the payload is popped, so set them before the pair is complete
        ok_c = 2; bs_c = 1; bc_c = 0;
        push(8'h9A);
        push(8'h54);
        wait (n_rx == 14);
        repeat (20) @(posedge clk);

        // 4. packet 3: payload 12 34, ok=3, bad_start=1, bad_crc=1
        ok_c = 3; bs_c = 1; bc_c = 1;
        push(8'h12);
        push(8'h34);
        wait (n_rx == 21);
        repeat (20) @(posedge clk);

        j = 0;
        // check the three packets
        for (pk = 0; pk < 3; pk = pk + 1) begin
            j = pk * 7;
            if (rx_bytes[j] !== 8'hA7) begin errs = errs + 1; $display("[FAIL] packet %0d sync %h", pk+1, rx_bytes[j]); end
            chk = rx_bytes[j+1] ^ rx_bytes[j+2] ^ rx_bytes[j+3] ^ rx_bytes[j+4] ^ rx_bytes[j+5];
            if (rx_bytes[j+6] !== chk) begin errs = errs + 1; $display("[FAIL] packet %0d checksum %h expected %h", pk+1, rx_bytes[j+6], chk); end
            $display("[PKT %0d] sync %h ok %0d payload %h %h bad_start %0d bad_crc %0d chk %h",
                     pk+1, rx_bytes[j], rx_bytes[j+1], rx_bytes[j+2], rx_bytes[j+3],
                     rx_bytes[j+4], rx_bytes[j+5], rx_bytes[j+6]);
        end

        // field-level expectations
        if (rx_bytes[1] !== 8'd1 || rx_bytes[2] !== 8'h4F || rx_bytes[3] !== 8'hC5) begin errs = errs + 1; $display("[FAIL] packet 1 fields"); end
        if (rx_bytes[8] !== 8'd2 || rx_bytes[9] !== 8'h9A || rx_bytes[10] !== 8'h54 || rx_bytes[11] !== 8'd1) begin errs = errs + 1; $display("[FAIL] packet 2 fields"); end
        if (rx_bytes[15] !== 8'd3 || rx_bytes[16] !== 8'h12 || rx_bytes[17] !== 8'h34 || rx_bytes[18] !== 8'd1 || rx_bytes[19] !== 8'd1) begin errs = errs + 1; $display("[FAIL] packet 3 fields"); end

        repeat (200) @(posedge clk);
        if (f_count !== 0) begin errs = errs + 1; $display("[FAIL] FIFO not empty: %0d", f_count); end

        $display("\n=== UART path: packetizer -> uart_tx -> line ===");
        $display("[CHECK] bytes received %0d (expected 21 = 3 packets x 7), FIFO empty at end %0d", n_rx, f_count == 0);
        if (errs == 0 && n_rx == 21) $display("[RESULT] PASS");
        else $display("[RESULT] FAIL (%0d problems)", errs);
        $finish;
    end
endmodule
