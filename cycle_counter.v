module cycle_counter (
    input clk,
    input rst,
    input start,
    input result_valid,

    output reg [15:0] cycles,
    output reg done
);

    reg counting;

    always @(posedge clk) begin
        if (rst) begin
            cycles <= 0;
            counting <= 0;
            done <= 0;
        end else begin
            done <= 0;

            if (start) begin
                cycles <= 0;
                counting <= 1;
            end else if (counting && result_valid) begin
                counting <= 0;
                done <= 1;
            end else if (counting) begin
                cycles <= cycles + 1;
            end
        end
    end
endmodule