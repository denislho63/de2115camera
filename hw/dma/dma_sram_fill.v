// ============================================================================
//  dma_sram_fill.v — DMA dédié : transfert SDRAM → SRAM (frame buffer VGA)
//  Transfère une image précalculée (en SDRAM) vers la SRAM utilisée comme
//  frame buffer par le contrôleur VGA.
//
//  Registres (memory-mapped @ 0x2000_00B0) :
//    +0x00 : SRC_ADDR   — adresse source en SDRAM
//    +0x04 : DST_ADDR   — adresse destination en SRAM (généralement 0)
//    +0x08 : LENGTH     — nombre de pixels 16 bits (640*480 = 307200)
//    +0x0C : CTRL       — bit0=start, bit1=irq_en
//    +0x10 : STATUS     — bit0=busy, bit1=done
// ============================================================================
`default_nettype none
module dma_sram_fill (
    input  wire        clk, rstn,
    // Registres
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,
    // Bus master vers SDRAM (lecture source)
    output reg         sdram_req,
    output reg  [31:0] sdram_addr,
    input  wire        sdram_ready,
    input  wire [31:0] sdram_rdata,
    // Port vers SRAM (écriture destination)
    output reg         sram_req,
    output reg  [18:0] sram_addr,
    output reg  [15:0] sram_wdata,
    output reg         sram_we,
    input  wire        sram_ready,
    // IRQ
    output wire        irq
);
    reg [31:0] src_base, dst_base, length_reg, ctrl;
    reg [31:0] src_ptr, dst_ptr, count;
    reg busy, done;
    reg [1:0] state;

    localparam S_IDLE=0, S_READ=1, S_WRITE=2, S_WRITE2=3, S_DONE=4;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            src_base<=0; dst_base<=0; length_reg<=0; ctrl<=0;
            src_ptr<=0; dst_ptr<=0; count<=0; busy<=0; done<=0; state<=S_IDLE;
            sdram_req<=0; sram_req<=0; reg_rdata<=0; reg_ready<=1;
        end else begin
            reg_ready <= 1;
            // Registres
            if (reg_sel && reg_we) case (reg_off)
                4'h0: src_base   <= reg_wdata;
                4'h4: dst_base   <= reg_wdata;
                4'h8: length_reg <= reg_wdata;
                4'hC: ctrl       <= reg_wdata;
            endcase
            if (reg_sel && !reg_we) case (reg_off)
                4'h0: reg_rdata <= src_base;
                4'h4: reg_rdata <= dst_base;
                4'h8: reg_rdata <= length_reg;
                4'hC: reg_rdata <= ctrl;
                4'h10: reg_rdata <= {30'b0, done, busy};
            endcase

            done <= 0;
            case (state)
                S_IDLE: begin
                    busy <= 0;
                    if (ctrl[0]) begin
                        busy <= 1; count <= 0;
                        src_ptr <= src_base; dst_ptr <= dst_base;
                        state <= S_READ;
                    end
                end
                S_READ: begin
                    // Lire un mot 32 bits de la SDRAM (2 pixels 16 bits)
                    sdram_req <= 1; sdram_addr <= src_ptr;
                    if (sdram_ready) begin
                        sdram_req <= 0;
                        // Écrire les 2 demi-mots en SRAM
                        sram_req <= 1; sram_we <= 1;
                        sram_addr <= dst_ptr[18:1]; sram_wdata <= sdram_rdata[15:0];
                        state <= S_WRITE;
                    end
                end
                S_WRITE: begin
                    if (sram_ready) begin
                        sram_req <= 0;
                        // Deuxième pixel (partie haute)
                        sram_req <= 1; sram_we <= 1;
                        sram_addr <= dst_ptr[18:1] + 1; sram_wdata <= sdram_rdata[31:16];
                        state <= S_WRITE2;
                    end
                end
                S_WRITE2: begin
                    // (simplifié — en pratique FSM plus élaborée)
                    if (sram_ready) begin
                        sram_req <= 0;
                        src_ptr <= src_ptr + 4;
                        dst_ptr <= dst_ptr + 2; // 2 pixels 16 bits
                        count <= count + 2;
                        if (count + 2 >= length_reg) begin
                            done <= 1; busy <= 0; ctrl[0] <= 0;
                            state <= S_DONE;
                        end else state <= S_READ;
                    end
                end
                S_DONE: state <= S_IDLE;
            endcase
        end
    end
    assign irq = done;
endmodule
`default_nettype wire
