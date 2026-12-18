// ============================================================================
//  bram_blocks.v — 4 blocs BRAM 8 KB (2048×32b) — version M9K-compatible
//
//  Chaque bloc = 4 bancs 8 bits single-port, déclarés séparément.
//  Un seul always block, mux CPU/DMA sur adresse, priorité DMA.
// ============================================================================
`default_nettype none
module bram_blocks (
    input  wire        clk, rstn,
    input  wire        cpu_sel,
    input  wire [1:0]  cpu_block,
    input  wire [10:0] cpu_addr,
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
    input  wire        cpu_we,
    output reg  [31:0] cpu_rdata,
    input  wire [1:0]  dma_sel,
    input  wire        dma_req,
    input  wire [10:0] dma_addr,
    input  wire [31:0] dma_wdata,
    input  wire        dma_we,
    output reg         dma_ready,
    output reg  [31:0] dma_rdata
);

    // 16 bancs nommés individuellement pour inférence M9K
    reg [7:0] b0_0 [0:2047]; reg [7:0] b0_1 [0:2047]; reg [7:0] b0_2 [0:2047]; reg [7:0] b0_3 [0:2047];
    reg [7:0] b1_0 [0:2047]; reg [7:0] b1_1 [0:2047]; reg [7:0] b1_2 [0:2047]; reg [7:0] b1_3 [0:2047];
    reg [7:0] b2_0 [0:2047]; reg [7:0] b2_1 [0:2047]; reg [7:0] b2_2 [0:2047]; reg [7:0] b2_3 [0:2047];
    reg [7:0] b3_0 [0:2047]; reg [7:0] b3_1 [0:2047]; reg [7:0] b3_2 [0:2047]; reg [7:0] b3_3 [0:2047];

    // Mux DMA/CPU
    wire [1:0]  blk = dma_req ? dma_sel  : cpu_block;
    wire [10:0] adr = dma_req ? dma_addr : cpu_addr;
    wire        we  = dma_req ? dma_we   : (cpu_sel && cpu_we);
    wire [31:0] wdt = dma_req ? dma_wdata : cpu_wdata;
    wire [3:0]  wst = dma_req ? 4'hF     : cpu_wstrb;

    reg [1:0]  cpu_blk_r, dma_blk_r;
    reg [10:0] cpu_adr_r, dma_adr_r;

    always @(posedge clk) begin
        // ---- Écriture (muxée) ----
        if (we) begin
            case (blk)
                2'b00: begin
                    if (wst[0]) b0_0[adr] <= wdt[7:0];
                    if (wst[1]) b0_1[adr] <= wdt[15:8];
                    if (wst[2]) b0_2[adr] <= wdt[23:16];
                    if (wst[3]) b0_3[adr] <= wdt[31:24];
                end
                2'b01: begin
                    if (wst[0]) b1_0[adr] <= wdt[7:0];
                    if (wst[1]) b1_1[adr] <= wdt[15:8];
                    if (wst[2]) b1_2[adr] <= wdt[23:16];
                    if (wst[3]) b1_3[adr] <= wdt[31:24];
                end
                2'b10: begin
                    if (wst[0]) b2_0[adr] <= wdt[7:0];
                    if (wst[1]) b2_1[adr] <= wdt[15:8];
                    if (wst[2]) b2_2[adr] <= wdt[23:16];
                    if (wst[3]) b2_3[adr] <= wdt[31:24];
                end
                2'b11: begin
                    if (wst[0]) b3_0[adr] <= wdt[7:0];
                    if (wst[1]) b3_1[adr] <= wdt[15:8];
                    if (wst[2]) b3_2[adr] <= wdt[23:16];
                    if (wst[3]) b3_3[adr] <= wdt[31:24];
                end
            endcase
        end

        // ---- Pipeline adresses lecture ----
        cpu_blk_r <= cpu_block; cpu_adr_r <= cpu_addr;
        dma_blk_r <= dma_sel;   dma_adr_r <= dma_addr;

        // ---- Lecture CPU ----
        case (cpu_blk_r)
            2'b00: cpu_rdata <= {b0_3[cpu_adr_r], b0_2[cpu_adr_r], b0_1[cpu_adr_r], b0_0[cpu_adr_r]};
            2'b01: cpu_rdata <= {b1_3[cpu_adr_r], b1_2[cpu_adr_r], b1_1[cpu_adr_r], b1_0[cpu_adr_r]};
            2'b10: cpu_rdata <= {b2_3[cpu_adr_r], b2_2[cpu_adr_r], b2_1[cpu_adr_r], b2_0[cpu_adr_r]};
            2'b11: cpu_rdata <= {b3_3[cpu_adr_r], b3_2[cpu_adr_r], b3_1[cpu_adr_r], b3_0[cpu_adr_r]};
        endcase

        // ---- Lecture DMA ----
        case (dma_blk_r)
            2'b00: dma_rdata <= {b0_3[dma_adr_r], b0_2[dma_adr_r], b0_1[dma_adr_r], b0_0[dma_adr_r]};
            2'b01: dma_rdata <= {b1_3[dma_adr_r], b1_2[dma_adr_r], b1_1[dma_adr_r], b1_0[dma_adr_r]};
            2'b10: dma_rdata <= {b2_3[dma_adr_r], b2_2[dma_adr_r], b2_1[dma_adr_r], b2_0[dma_adr_r]};
            2'b11: dma_rdata <= {b3_3[dma_adr_r], b3_2[dma_adr_r], b3_1[dma_adr_r], b3_0[dma_adr_r]};
        endcase

        dma_ready <= 1;
    end

endmodule
`default_nettype wire
