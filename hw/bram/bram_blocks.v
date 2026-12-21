// ============================================================================
//  bram_blocks.v — 4 blocs BRAM 8 KB (2048×32b) — version M9K-compatible
//
//  Chaque bloc = 4 bancs 8 bits single-port, déclarés séparément.
//  Un seul always block, mux CPU/DMA2, priorité DMA2 > CPU.
//  Le CPU est suspendu pendant un lock DMA (soc_core) : pas d'accès concurrent.
//  DMA2 (dma_xfer, transferts exclusifs) : lecture 1 cycle (mem[adr] direct).
//  (Le port DMA1 de l'ancien dma_engine a été supprimé.)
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
    // Port DMA 2 (dma_xfer) — prioritaire
    input  wire [1:0]  dma2_sel,
    input  wire        dma2_req,
    input  wire [10:0] dma2_addr,
    input  wire [31:0] dma2_wdata,
    input  wire        dma2_we,
    output reg         dma2_ready,
    output reg  [31:0] dma2_rdata
);

    // 16 bancs nommés individuellement pour inférence M9K
    reg [7:0] b0_0 [0:2047]; reg [7:0] b0_1 [0:2047]; reg [7:0] b0_2 [0:2047]; reg [7:0] b0_3 [0:2047];
    reg [7:0] b1_0 [0:2047]; reg [7:0] b1_1 [0:2047]; reg [7:0] b1_2 [0:2047]; reg [7:0] b1_3 [0:2047];
    reg [7:0] b2_0 [0:2047]; reg [7:0] b2_1 [0:2047]; reg [7:0] b2_2 [0:2047]; reg [7:0] b2_3 [0:2047];
    reg [7:0] b3_0 [0:2047]; reg [7:0] b3_1 [0:2047]; reg [7:0] b3_2 [0:2047]; reg [7:0] b3_3 [0:2047];

    // Mux DMA2 > CPU (pas d'accès concurrent : CPU suspendu pendant le lock DMA)
    wire        use2 = dma2_req;
    wire [1:0]  blk = use2 ? dma2_sel  : cpu_block;
    wire [10:0] adr = use2 ? dma2_addr : cpu_addr;
    wire        we  = use2 ? dma2_we   : (cpu_sel && cpu_we);
    wire [31:0] wdt = use2 ? dma2_wdata : cpu_wdata;
    wire [3:0]  wst = use2 ? 4'hF : cpu_wstrb;

    reg [1:0]  cpu_blk_r, dma2_blk_r;
    reg [10:0] cpu_adr_r, dma2_adr_r;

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

        // ---- Pipelines adresses lecture (adresses ENREGISTRÉES -> inférence M9K) ----
        cpu_blk_r  <= cpu_block; cpu_adr_r  <= cpu_addr;
        dma2_blk_r <= blk;       dma2_adr_r <= adr;

        // ---- Lecture CPU ----
        case (cpu_blk_r)
            2'b00: cpu_rdata <= {b0_3[cpu_adr_r], b0_2[cpu_adr_r], b0_1[cpu_adr_r], b0_0[cpu_adr_r]};
            2'b01: cpu_rdata <= {b1_3[cpu_adr_r], b1_2[cpu_adr_r], b1_1[cpu_adr_r], b1_0[cpu_adr_r]};
            2'b10: cpu_rdata <= {b2_3[cpu_adr_r], b2_2[cpu_adr_r], b2_1[cpu_adr_r], b2_0[cpu_adr_r]};
            2'b11: cpu_rdata <= {b3_3[cpu_adr_r], b3_2[cpu_adr_r], b3_1[cpu_adr_r], b3_0[cpu_adr_r]};
        endcase

        // ---- Lecture DMA 2 : adresse enregistrée (latence 2 cycles, comme CPU) ----
        case (dma2_blk_r)
            2'b00: dma2_rdata <= {b0_3[dma2_adr_r], b0_2[dma2_adr_r], b0_1[dma2_adr_r], b0_0[dma2_adr_r]};
            2'b01: dma2_rdata <= {b1_3[dma2_adr_r], b1_2[dma2_adr_r], b1_1[dma2_adr_r], b1_0[dma2_adr_r]};
            2'b10: dma2_rdata <= {b2_3[dma2_adr_r], b2_2[dma2_adr_r], b2_1[dma2_adr_r], b2_0[dma2_adr_r]};
            2'b11: dma2_rdata <= {b3_3[dma2_adr_r], b3_2[dma2_adr_r], b3_1[dma2_adr_r], b3_0[dma2_adr_r]};
        endcase

        dma2_ready <= 1;
    end

endmodule
`default_nettype wire
