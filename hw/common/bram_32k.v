// ============================================================================
//  bram_32k.v — BRAM 32 KiB (8192 × 32 bits) — inférence M9K automatique
//
//  4 bancs de 8 bits séparés (un par octet) pour byte-write compatible M9K.
//  Un seul port synchrone (read-during-write).
// ============================================================================
`default_nettype none
module bram_32k (
    input  wire        clk,
    input  wire        we,
    input  wire [12:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg  [31:0] rdata
);
    reg [7:0] mem0 [0:8191];
    reg [7:0] mem1 [0:8191];
    reg [7:0] mem2 [0:8191];
    reg [7:0] mem3 [0:8191];

    // Initialisation BRAM avec le programme de test (boot_test)
    initial $readmemh("boot_b0.hex", mem0);
    initial $readmemh("boot_b1.hex", mem1);
    initial $readmemh("boot_b2.hex", mem2);
    initial $readmemh("boot_b3.hex", mem3);

    always @(posedge clk) begin
        if (we && wstrb[0]) mem0[addr] <= wdata[7:0];
        if (we && wstrb[1]) mem1[addr] <= wdata[15:8];
        if (we && wstrb[2]) mem2[addr] <= wdata[23:16];
        if (we && wstrb[3]) mem3[addr] <= wdata[31:24];
        rdata <= {mem3[addr], mem2[addr], mem1[addr], mem0[addr]};
    end
endmodule
`default_nettype wire
