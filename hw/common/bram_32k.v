// 32 KiB byte-addressable BRAM (8192 x 32-bit words, wstrb byte enables).
module bram_32k(input wire clk, we, input wire [14:0] addr,
    input wire [31:0] wdata, input wire [3:0] wstrb, output reg [31:0] rdata);
    reg [31:0] mem [0:8191];
    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) mem[addr][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[addr][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[addr][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[addr][31:24] <= wdata[31:24];
        end
        rdata <= mem[addr];
    end
endmodule
