// ============================================================================
//  bram_blocks.v — 4 blocs BRAM dédiés accessibles par le DMA et le CPU
//  Chaque bloc : 8 KB (2048 mots × 32 bits), adressable séparément.
//
//  Utilisation prévue : buffers de traitement (images, audio, données
//  périphériques) accessibles rapidement par le DMA sans passer par
//  la SDRAM.
//
//  Memory map CPU :
//    0x4000_0000 : BRAM bloc 0 (8 KB)
//    0x4000_2000 : BRAM bloc 1 (8 KB)
//    0x4000_4000 : BRAM bloc 2 (8 KB)
//    0x4000_6000 : BRAM bloc 3 (8 KB)
//
//  Accès DMA : via bram_sel[1:0], bram_addr, bram_wdata, bram_we
// ============================================================================
`default_nettype none

module bram_blocks (
    input  wire        clk, rstn,

    // Port CPU (memory-mapped, via bus système)
    input  wire        cpu_sel,       // 1 si adresse dans la zone BRAM blocs
    input  wire [1:0]  cpu_block,     // quel bloc (bits [14:13] de l'adresse)
    input  wire [12:0] cpu_addr,      // adresse dans le bloc (8 KB / 4 = 2048 mots)
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
    input  wire        cpu_we,
    output reg  [31:0] cpu_rdata,

    // Port DMA
    input  wire [1:0]  dma_sel,       // quel bloc
    input  wire        dma_req,
    input  wire [12:0] dma_addr,
    input  wire [31:0] dma_wdata,
    input  wire        dma_we,
    output reg         dma_ready,
    output reg  [31:0] dma_rdata
);

    // 4 blocs de 2048 mots × 32 bits
    reg [31:0] mem0 [0:2047];
    reg [31:0] mem1 [0:2047];
    reg [31:0] mem2 [0:2047];
    reg [31:0] mem3 [0:2047];

    // ---- Ports CPU + DMA fusionnés (un seul always : priorité DMA en écriture) ----
    reg [1:0]  w_block;
    reg [12:0] w_addr;
    reg [31:0] w_data;
    reg [3:0]  w_strb;
    reg        w_en;
    reg [1:0]  r_block_cpu, r_block_dma;

    always @(posedge clk) begin
        // Sélection de l'écriture (DMA prioritaire sur le CPU)
        if (dma_req && dma_we) begin
            w_en <= 1; w_block <= dma_sel; w_addr <= dma_addr;
            w_data <= dma_wdata; w_strb <= 4'hF;
        end else if (cpu_sel && cpu_we) begin
            w_en <= 1; w_block <= cpu_block; w_addr <= cpu_addr;
            w_data <= cpu_wdata; w_strb <= cpu_wstrb;
        end else begin
            w_en <= 0; w_strb <= 4'h0;
        end

        if (w_en) begin
            case (w_block)
                2'b00: begin
                    if (w_strb[0]) mem0[w_addr][7:0]   <= w_data[7:0];
                    if (w_strb[1]) mem0[w_addr][15:8]  <= w_data[15:8];
                    if (w_strb[2]) mem0[w_addr][23:16] <= w_data[23:16];
                    if (w_strb[3]) mem0[w_addr][31:24] <= w_data[31:24];
                end
                2'b01: begin
                    if (w_strb[0]) mem1[w_addr][7:0]   <= w_data[7:0];
                    if (w_strb[1]) mem1[w_addr][15:8]  <= w_data[15:8];
                    if (w_strb[2]) mem1[w_addr][23:16] <= w_data[23:16];
                    if (w_strb[3]) mem1[w_addr][31:24] <= w_data[31:24];
                end
                2'b10: begin
                    if (w_strb[0]) mem2[w_addr][7:0]   <= w_data[7:0];
                    if (w_strb[1]) mem2[w_addr][15:8]  <= w_data[15:8];
                    if (w_strb[2]) mem2[w_addr][23:16] <= w_data[23:16];
                    if (w_strb[3]) mem2[w_addr][31:24] <= w_data[31:24];
                end
                2'b11: begin
                    if (w_strb[0]) mem3[w_addr][7:0]   <= w_data[7:0];
                    if (w_strb[1]) mem3[w_addr][15:8]  <= w_data[15:8];
                    if (w_strb[2]) mem3[w_addr][23:16] <= w_data[23:16];
                    if (w_strb[3]) mem3[w_addr][31:24] <= w_data[31:24];
                end
            endcase
        end

        // Lectures
        r_block_cpu <= cpu_block;
        r_block_dma <= dma_sel;
        case (r_block_cpu)
            2'b00: cpu_rdata <= mem0[cpu_addr];
            2'b01: cpu_rdata <= mem1[cpu_addr];
            2'b10: cpu_rdata <= mem2[cpu_addr];
            2'b11: cpu_rdata <= mem3[cpu_addr];
        endcase
        case (r_block_dma)
            2'b00: dma_rdata <= mem0[dma_addr];
            2'b01: dma_rdata <= mem1[dma_addr];
            2'b10: dma_rdata <= mem2[dma_addr];
            2'b11: dma_rdata <= mem3[dma_addr];
        endcase
        dma_ready <= 1;
    end

endmodule
`default_nettype wire
