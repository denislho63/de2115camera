// ============================================================================
//  dma_engine.v — Moteur DMA générique multi-sources/destinations
//
//  Le CPU prépare des descripteurs de transfert en mémoire puis démarre
//  le DMA. Le DMA lit chaque descripteur, exécute le transfert, et passe
//  au suivant (chaînage). IRQ à la fin de la chaîne.
//
//  Descripteur (5 mots 32 bits) :
//    +0x00 : SRC_ADDR   — adresse source
//    +0x04 : DST_ADDR   — adresse destination
//    +0x08 : LENGTH     — nombre d'octets à transférer
//    +0x0C : CTRL       — bit0=start/chain, bits[7:4]=src_type, bits[11:8]=dst_type
//    +0x10 : NEXT       — adresse du prochain descripteur (0 = fin)
//
//  Types de source/destination (4 bits) :
//    0x0 : SDRAM
//    0x1 : SD Card (via SPI, par blocs de 512 octets)
//    0x2 : BRAM bloc 0
//    0x3 : BRAM bloc 1
//    0x4 : BRAM bloc 2
//    0x5 : BRAM bloc 3
//    0x6 : BRAM principale (code/data)
//
//  Registres de contrôle DMA (memory-mapped @ 0x2000_0100) :
//    +0x00 : DESCRIPTOR_ADDR — adresse du premier descripteur
//    +0x04 : CTRL            — bit0=start, bit1=irq_en
//    +0x08 : STATUS          — bit0=busy, bit1=done, bit2=error
//    +0x0C : PROGRESS        — nombre d'octets transférés
// ============================================================================
`default_nettype none

module dma_engine (
    input  wire        clk, rstn,

    // ---- Registres CPU (memory-mapped) ----
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // ---- Master bus pour lire descripteurs et accéder SDRAM/BRAM ----
    output reg         bus_req,
    output reg  [31:0] bus_addr,
    output reg  [31:0] bus_wdata,
    output reg  [3:0]  bus_wstrb,
    input  wire        bus_gnt,
    input  wire        bus_ready,
    input  wire [31:0] bus_rdata,

    // ---- Port SD Card (SPI) ----
    output reg         sd_req,
    output reg  [31:0] sd_addr,    // adresse bloc SD (512 octets)
    output reg  [31:0] sd_wdata,
    output reg         sd_we,
    input  wire        sd_ready,
    input  wire [31:0] sd_rdata,
    output reg  [9:0]  sd_len,     // nombre d'octets

    // ---- Ports BRAM blocs 0-3 (accès direct) ----
    output reg  [3:0]  bram_sel,   // quel bloc BRAM (0-3)
    output reg         bram_req,
    output reg  [14:0] bram_addr,
    output reg  [31:0] bram_wdata,
    output reg         bram_we,
    input  wire        bram_ready,
    input  wire [31:0] bram_rdata,

    output wire        irq
);

    // Registres de contrôle
    reg [31:0] desc_addr;   // adresse descripteur courant
    reg [31:0] ctrl_reg;
    reg [31:0] status_reg;
    reg [31:0] progress;

    // Descripteur courant
    reg [31:0] d_src, d_dst, d_len, d_ctrl, d_next;
    reg [3:0]  src_type, dst_type;
    reg [31:0] src_ptr, dst_ptr, remaining;

    // FSM
    localparam S_IDLE=0, S_FETCH=1, S_READ_DESC=2, S_EXEC=3,
               S_READ=4, S_WRITE=5, S_SD=6, S_BRAM=7, S_NEXT=8, S_DONE=9;
    reg [3:0] state;
    reg [2:0] desc_word;   // quel mot du descripteur on lit
    reg [31:0] tmp_data;

    // Constantes types
    localparam T_SDRAM=4'h0, T_SD=4'h1, T_BRAM0=4'h2, T_BRAM1=4'h3,
               T_BRAM2=4'h4, T_BRAM3=4'h5, T_BRAM_MAIN=4'h6;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE; desc_addr <= 0; ctrl_reg <= 0;
            status_reg <= 0; progress <= 0;
            bus_req <= 0; sd_req <= 0; bram_req <= 0;
            reg_rdata <= 0; reg_ready <= 1;
            d_src<=0; d_dst<=0; d_len<=0; d_ctrl<=0; d_next<=0;
            src_ptr<=0; dst_ptr<=0; remaining<=0; tmp_data<=0;
            desc_word<=0; bram_sel<=0; bus_addr<=0; bus_wdata<=0; bus_wstrb<=0;
        end else begin
            reg_ready <= 1;
            // Accès registres
            if (reg_sel && reg_we) case (reg_off)
                4'h0: desc_addr <= reg_wdata;
                4'h4: ctrl_reg  <= reg_wdata;
            endcase
            if (reg_sel && !reg_we) case (reg_off)
                4'h0: reg_rdata <= desc_addr;
                4'h4: reg_rdata <= ctrl_reg;
                4'h8: reg_rdata <= status_reg;
                4'hC: reg_rdata <= progress;
            endcase

            case (state)
                S_IDLE: begin
                    status_reg[0] <= 0; // not busy
                    if (ctrl_reg[0]) begin
                        status_reg[0] <= 1; // busy
                        status_reg[1] <= 0; // not done
                        progress <= 0;
                        state <= S_FETCH;
                    end
                end

                S_FETCH: begin
                    // Lire le prochain descripteur mot par mot via le bus
                    bus_req <= 1; bus_addr <= desc_addr + desc_word*4;
                    bus_wstrb <= 0; // read
                    if (bus_gnt && bus_ready) begin
                        bus_req <= 0;
                        case (desc_word)
                            0: d_src  <= bus_rdata;
                            1: d_dst  <= bus_rdata;
                            2: d_len  <= bus_rdata;
                            3: d_ctrl <= bus_rdata;
                            4: d_next <= bus_rdata;
                        endcase
                        if (desc_word < 4) begin
                            desc_word <= desc_word + 1;
                            state <= S_FETCH;
                        end else begin
                            desc_word <= 0;
                            src_type <= d_ctrl[7:4];
                            dst_type <= d_ctrl[11:8];
                            src_ptr  <= d_src;
                            dst_ptr  <= d_dst;
                            remaining<= d_len;
                            state <= S_EXEC;
                        end
                    end
                end

                S_EXEC: begin
                    if (remaining == 0) begin
                        state <= (d_next == 0) ? S_DONE : S_NEXT;
                    end else begin
                        // Lire 4 octets de la source
                        case (src_type)
                            T_SDRAM, T_BRAM_MAIN: begin
                                bus_req <= 1; bus_addr <= src_ptr; bus_wstrb <= 0;
                                if (bus_gnt && bus_ready) begin
                                    bus_req <= 0; tmp_data <= bus_rdata;
                                    state <= S_WRITE;
                                end
                            end
                            T_SD: begin
                                sd_req <= 1; sd_addr <= src_ptr[31:9]; // bloc 512B
                                sd_we <= 0; sd_len <= 512;
                                if (sd_ready) begin
                                    sd_req <= 0; tmp_data <= sd_rdata;
                                    state <= S_WRITE;
                                end
                            end
                            T_BRAM0, T_BRAM1, T_BRAM2, T_BRAM3: begin
                                bram_sel <= src_type - T_BRAM0;
                                bram_req <= 1; bram_addr <= src_ptr[16:2]; bram_we <= 0;
                                if (bram_ready) begin
                                    bram_req <= 0; tmp_data <= bram_rdata;
                                    state <= S_WRITE;
                                end
                            end
                        endcase
                    end
                end

                S_WRITE: begin
                    // Écrire 4 octets vers la destination
                    case (dst_type)
                        T_SDRAM, T_BRAM_MAIN: begin
                            bus_req <= 1; bus_addr <= dst_ptr;
                            bus_wdata <= tmp_data; bus_wstrb <= 4'hF;
                            if (bus_gnt && bus_ready) begin
                                bus_req <= 0;
                                src_ptr <= src_ptr + 4; dst_ptr <= dst_ptr + 4;
                                remaining <= remaining - 4; progress <= progress + 4;
                                state <= S_EXEC;
                            end
                        end
                        T_SD: begin
                            sd_req <= 1; sd_addr <= dst_ptr[31:9];
                            sd_wdata <= tmp_data; sd_we <= 1; sd_len <= 512;
                            if (sd_ready) begin
                                sd_req <= 0;
                                src_ptr <= src_ptr + 4; dst_ptr <= dst_ptr + 4;
                                remaining <= remaining - 4; progress <= progress + 4;
                                state <= S_EXEC;
                            end
                        end
                        T_BRAM0, T_BRAM1, T_BRAM2, T_BRAM3: begin
                            bram_sel <= dst_type - T_BRAM0;
                            bram_req <= 1; bram_addr <= dst_ptr[16:2];
                            bram_wdata <= tmp_data; bram_we <= 1;
                            if (bram_ready) begin
                                bram_req <= 0;
                                src_ptr <= src_ptr + 4; dst_ptr <= dst_ptr + 4;
                                remaining <= remaining - 4; progress <= progress + 4;
                                state <= S_EXEC;
                            end
                        end
                    endcase
                end

                S_NEXT: begin
                    desc_addr <= d_next;
                    desc_word <= 0;
                    state <= S_FETCH;
                end

                S_DONE: begin
                    status_reg[0] <= 0; // not busy
                    status_reg[1] <= 1; // done
                    ctrl_reg[0] <= 0;
                    state <= S_IDLE;
                end
            endcase
        end
    end

    assign irq = status_reg[1] && ctrl_reg[1];

endmodule
`default_nettype wire
