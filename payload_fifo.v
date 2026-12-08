`timescale 1ns/1ps

// ============================================================
// payload_fifo
// Small synchronous FIFO. The sampler writes bytes in a burst (one every 8
// samples); the UART takes them out slowly (about 87 us per byte at 115200 baud).
//
//   wr_en / wr_data   write one entry. Ignored if the FIFO is full, and
//                     'overflow' is set (sticky until reset).
//   rd_en             remove the head entry. Ignored if empty.
//   rd_data           the head entry. It is valid whenever 'empty' is low
//                     (the data is already on the output; rd_en just pops it).
//   count             entries currently stored
//
// DEPTH must be a power of two.
// ============================================================
module payload_fifo #(
    parameter integer WIDTH = 8,
    parameter integer DEPTH = 16
)(
    input  wire                     clk,
    input  wire                     rst,

    input  wire                     wr_en,
    input  wire [WIDTH-1:0]         wr_data,

    input  wire                     rd_en,
    output wire [WIDTH-1:0]         rd_data,

    output wire                     full,
    output wire                     empty,
    output wire [$clog2(DEPTH):0]   count,
    output reg                      overflow
);

    localparam integer AW = $clog2(DEPTH);

    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [AW:0]      wr_ptr;
    reg [AW:0]      rd_ptr;

    assign count   = wr_ptr - rd_ptr;
    assign full    = (count == DEPTH);
    assign empty   = (count == 0);
    assign rd_data = mem[rd_ptr[AW-1:0]];

    wire do_wr = wr_en && !full;
    wire do_rd = rd_en && !empty;

    always @(posedge clk) begin
        if (rst) begin
            wr_ptr   <= {(AW+1){1'b0}};
            rd_ptr   <= {(AW+1){1'b0}};
            overflow <= 1'b0;
        end else begin
            if (do_wr) begin
                mem[wr_ptr[AW-1:0]] <= wr_data;
                wr_ptr              <= wr_ptr + 1'b1;
            end
            if (do_rd)
                rd_ptr <= rd_ptr + 1'b1;
            if (wr_en && full)
                overflow <= 1'b1;
        end
    end

endmodule