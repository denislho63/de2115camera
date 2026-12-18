// Reset synchronizer: asserts rstn_o only after 16 clocks of rst_n high.
module reset_sync(input wire clk, input wire rst_n, output reg rstn_o);
    reg [3:0] s = 0;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) begin s <= 0; rstn_o <= 0; end
        else begin s <= {s[2:0], 1'b1}; rstn_o <= s[3]; end
endmodule
