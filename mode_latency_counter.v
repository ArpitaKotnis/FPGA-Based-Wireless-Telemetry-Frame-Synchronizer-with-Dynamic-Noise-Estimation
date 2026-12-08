module mode_latency_counter (
    input clk,
    input rst,
    input mode_changed,
    input result_valid,

    output reg [15:0] latency,
    output reg done
);

    reg counting;

    always @(posedge clk) begin
        if (rst) begin
            latency <= 0;
            counting <= 0;
            done <= 0;
        end else begin
            done <= 0;

            if (mode_changed) begin
                latency <= 0;
                counting <= 1;
            end else if (counting && result_valid) begin
                counting <= 0;
                done <= 1;
            end else if (counting) begin
                latency <= latency + 1;
            end
        end
    end
endmodule
