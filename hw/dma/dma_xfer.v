// ============================================================================
//  dma_xfer.v — DMA à transferts EXCLUSIFS entre ressources (SDRAM/SRAM/BRAM)
//
//  Principe : pendant un transfert, la source ET la cible sont verrouillées
//  (lock_sdram / lock_sram / lock_bram). Tant qu'une ressource est verrouillée
//  par le DMA, tout accès CPU (ou DMA legacy) à cette ressource est suspendu
//  (bus_ready forcé à 0 côté soc_core) : il n'y a plus d'accès concurrents,
//  les contrôleurs mémoire n'ont qu'un seul maître à la fois.
//
//  Gestion du conflit SDRAM avec la caméra :
//    - cam_busy (entrée, cam_capture_engine : de la demande d'image jusqu'à la
//      fin de l'écriture SDRAM) bloque le DÉMARRAGE d'un transfert DMA qui
//      utilise la SDRAM (état S_WAITCAM, bit wait_cam du STATUS).
//    - lock_sdram bloque le DÉCLENCHEMENT d'une capture caméra (entrée
//      sdram_dma_lock de cam_capture_engine).
//
//  Les accès SDRAM se font par blocs de 32 octets (8 mots 32 bits, row-hit)
//  : le bloc est d'abord lu entièrement dans un buffer de 8 mots, puis réécrit.
//
//  Registres MMIO (base 0x2000_00C0) :
//    +0x00 SRC      (RW) adresse source (octets)
//    +0x04 DST      (RW) adresse destination (octets)
//    +0x08 LEN      (RW) taille en octets SOURCE (multiple de 8 si conversion)
//    +0x0C CTRL     (RW) bit0=start, bit1=irq_en, bits[7:4]=OP
//    +0x10 STATUS   (RO) bit0=busy, bit1=done, bit2=error, bit3=wait_cam
//    +0x14 PROGRESS (RO) octets source consommés
//    +0x18 LOCKS    (RO) bit0=sdram verrouillée (DMA|caméra), bit1=sram verrouillée
//                       (DMA|VGA lock), bit2=bram verrouillée (DMA),
//                       bit3=dma busy, bit4=caméra busy
//
//  OP (bits [7:4] de CTRL) :
//    0x0 SDRAM->SDRAM            0x5 SDRAM->BRAM
//    0x1 SDRAM->SDRAM RGB565->RGB8 (RRRGGGBB)   0x6 BRAM->SDRAM
//    0x2 SDRAM->SDRAM RGB565->gris8             0x7 BRAM->SRAM
//    0x3 SDRAM->SRAM              0x8 SRAM->BRAM
//    0x4 SRAM->SDRAM
//
//  BRAM = les 4 blocs 8 Ko @ 0x4000_0000 (bloc = addr[14:13], mot = addr[12:2]).
//  SRAM = 1 Mo @ 0x5000_0000 (port 16 bits : 1 mot 32 bits = 2 accès SRAM).
//  Conversions : 1 mot destination = 2 mots source (4 pixels RGB565 -> 4
//  octets), bloc = 32 octets source -> 16 octets destination.
//  Pendant un transfert SRAM, le VGA est verrouillé (noir) automatiquement.
// ============================================================================
`default_nettype none

module dma_xfer (
    input  wire        clk, rstn,
    // ---- Registres CPU ----
    input  wire        reg_sel,
    input  wire [4:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,
    // ---- Port SDRAM dédié ----
    output reg         sdram_req,
    output reg  [31:0] sdram_addr,
    output reg  [31:0] sdram_wdata,
    output reg  [3:0]  sdram_wstrb,
    input  wire        sdram_ready,
    input  wire [31:0] sdram_rdata,
    // ---- Port SRAM dédié (16 bits) ----
    output reg         sram_req,
    output reg  [18:0] sram_addr,
    output reg  [15:0] sram_wdata,
    output reg         sram_we,
    input  wire        sram_ready,
    input  wire [15:0] sram_rdata,
    // ---- Port BRAM dédié (blocs 0..3) ----
    output reg  [1:0]  bram_sel,
    output reg         bram_req,
    output reg  [10:0] bram_addr,
    output reg  [31:0] bram_wdata,
    output reg         bram_we,
    input  wire        bram_ready,
    input  wire [31:0] bram_rdata,
    // ---- Entrées d'état ----
    input  wire        cam_busy,   // caméra en cycle SDRAM (demande -> fin écriture)
    input  wire        vga_lock,   // bit8 VGA_CTRL : SRAM verrouillée côté CPU
    // ---- Verrouillages ----
    output wire        lock_sdram,
    output wire        lock_sram,
    output wire        lock_bram,
    output wire        irq
);

    // ---- Codes opération ----
    localparam OP_SD_SD      = 4'h0;
    localparam OP_SD_SD_RGB8 = 4'h1;
    localparam OP_SD_SD_GRAY = 4'h2;
    localparam OP_SD_SRAM    = 4'h3;
    localparam OP_SRAM_SD    = 4'h4;
    localparam OP_SD_BRAM    = 4'h5;
    localparam OP_BRAM_SD    = 4'h6;
    localparam OP_BRAM_SRAM  = 4'h7;
    localparam OP_SRAM_BRAM  = 4'h8;

    // ---- Registres ----
    reg [31:0] src_reg, dst_reg, len_reg, ctrl_reg;
    reg [3:0]  status;      // [0]=busy [1]=done [2]=error [3]=wait_cam
    reg [31:0] progress;    // octets source consommés

    wire [3:0] op        = ctrl_reg[7:4];
    wire op_sdram = (op <= OP_BRAM_SD);                                          // 0..6
    wire op_sram  = (op == OP_SD_SRAM) || (op == OP_SRAM_SD) ||
                    (op == OP_BRAM_SRAM) || (op == OP_SRAM_BRAM);                // 3,4,7,8
    wire op_bram  = (op >= OP_SD_BRAM);                                          // 5..8
    wire op_conv  = (op == OP_SD_SD_RGB8) || (op == OP_SD_SD_GRAY);             // 1,2
    wire op_valid = (op <= OP_SRAM_BRAM);

    wire src_sd   = (op <= OP_SD_SRAM) || (op == OP_SD_BRAM);                   // 0,1,2,3,5
    wire src_sram = (op == OP_SRAM_SD) || (op == OP_SRAM_BRAM);                 // 4,8
    wire dst_sd   = (op <= OP_SD_SD_GRAY) || (op == OP_SRAM_SD) || (op == OP_BRAM_SD); // 0,1,2,4,6
    wire dst_sram = (op == OP_SD_SRAM) || (op == OP_BRAM_SRAM);                 // 3,7
    // dst_bram = op 5 ou 8 (branche else de S_DRAIN)

    assign lock_sdram = status[0] && op_sdram;
    assign lock_sram  = status[0] && op_sram;
    assign lock_bram  = status[0] && op_bram;
    assign irq        = status[1] && ctrl_reg[1];

    // ---- Conversion pixel RGB565 -> RGB8 / gris8 (identique au SW) ----
    function [7:0] conv_pix(input [15:0] p);
        reg [4:0] r5; reg [5:0] g6; reg [4:0] b5;
        reg [7:0] r8, g8, b8; reg [15:0] y;
        begin
            r5 = p[15:11]; g6 = p[10:5]; b5 = p[4:0];
            if (op == OP_SD_SD_RGB8)
                conv_pix = {r5[4:2], g6[5:3], b5[4:3]};          // RRRGGGBB
            else begin
                r8 = {r5, r5[4:2]};                               // expansion 5->8
                g8 = {g6, g6[5:4]};                               // expansion 6->8
                b8 = {b5, b5[4:2]};
                y  = 77*r8 + 150*g8 + 29*b8;                      // Rec.601
                conv_pix = y[15:8];
            end
        end
    endfunction

    // ---- FSM ----
    localparam S_IDLE = 3'd0, S_WAITCAM = 3'd1, S_FILL = 3'd2,
               S_DRAIN = 3'd3, S_DONE = 3'd4;
    reg [2:0]  state;

    reg [31:0] src_ptr, dst_ptr, remaining;
    reg [31:0] total_words, wr_total;
    reg [3:0]  tail_mask;
    reg [3:0]  fill_cnt, drain_cnt, blk_words;
    reg [1:0]  sr_half;      // sous-mot SRAM courant (0=bas, 1=haut)
    reg [1:0]  bram_st;      // BRAM lecture : 0=émet req, 1=relâche, 2=attente, 3=capture
                             // BRAM écriture : 0=émet req, 1=relâche+avance
    reg        pair_cnt;    // conversion : 0=1er mot lu, 1=2e mot attendu
    reg [31:0] conv_lo;      // 1er mot source (conversion)
    reg [15:0] wlo;          // mot 16 bits bas lu en SRAM
    reg [31:0] blk_buf [0:7];   // bloc 32 octets

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            src_reg <= 0; dst_reg <= 0; len_reg <= 0; ctrl_reg <= 0;
            status <= 0; progress <= 0;
            src_ptr <= 0; dst_ptr <= 0; remaining <= 0;
            total_words <= 0; wr_total <= 0; tail_mask <= 4'hF;
            fill_cnt <= 0; drain_cnt <= 0; blk_words <= 0;
            sr_half <= 0; bram_st <= 0; pair_cnt <= 0;
            conv_lo <= 0; wlo <= 16'd0;
            sdram_req <= 0; sdram_addr <= 0; sdram_wdata <= 0; sdram_wstrb <= 0;
            sram_req <= 0; sram_addr <= 0; sram_wdata <= 0; sram_we <= 0;
            bram_sel <= 0; bram_req <= 0; bram_addr <= 0; bram_wdata <= 0; bram_we <= 0;
            reg_rdata <= 0; reg_ready <= 1;
        end else begin
            reg_ready <= 1;

            // ---- Accès registres ----
            if (reg_sel && reg_we) begin
                case (reg_off[4:2])
                    3'd0: src_reg  <= reg_wdata;
                    3'd1: dst_reg  <= reg_wdata;
                    3'd2: len_reg  <= reg_wdata;
                    3'd3: ctrl_reg <= reg_wdata;
                    default: ;
                endcase
            end
            if (reg_sel && !reg_we) begin
                case (reg_off[4:2])
                    3'd0: reg_rdata <= src_reg;
                    3'd1: reg_rdata <= dst_reg;
                    3'd2: reg_rdata <= len_reg;
                    3'd3: reg_rdata <= ctrl_reg;
                    3'd4: reg_rdata <= {28'b0, status};
                    3'd5: reg_rdata <= progress;
                    3'd6: reg_rdata <= {27'b0, cam_busy, status[0],
                                         lock_bram, lock_sram | vga_lock,
                                         lock_sdram | cam_busy};
                    default: reg_rdata <= 32'h0;
                endcase
            end

            case (state)
                // ------------------------------------------------
                S_IDLE: begin
                    status[0] <= 0;
                    if (ctrl_reg[0]) begin
                        if (!op_valid || len_reg == 0 || (op_conv && len_reg[2:0] != 0)) begin
                            status    <= 4'b0110;   // done + error
                            ctrl_reg[0] <= 0;
                        end else begin
                            src_ptr     <= src_reg;
                            dst_ptr     <= dst_reg;
                            remaining   <= len_reg;
                            progress    <= 0;
                            wr_total    <= 0;
                            total_words <= op_conv ? (len_reg >> 3) : ((len_reg + 3) >> 2);
                            tail_mask   <= (len_reg[1:0] == 2'b00) ? 4'hF
                                           : ((4'h1 << len_reg[1:0]) - 4'h1);
                            fill_cnt  <= 0; drain_cnt <= 0; pair_cnt <= 0;
                            sr_half   <= 0; bram_st <= 0;
                            blk_words <= op_conv ? ((len_reg >= 32) ? 4 : (len_reg >> 3))
                                                : ((len_reg >= 32) ? 8 : ((len_reg + 3) >> 2));
                            status    <= 4'b0001;   // busy
                            state     <= (op_sdram && cam_busy) ? S_WAITCAM : S_FILL;
                        end
                    end
                end

                // ------------------------------------------------
                // Attente fin du cycle caméra SDRAM avant de démarrer
                S_WAITCAM: begin
                    status[3] <= 1;
                    if (!cam_busy) begin
                        status[3] <= 0;
                        state     <= S_FILL;
                    end
                end

                // ------------------------------------------------
                // FILL : lit un bloc (jusqu'à 8 mots 32 bits = 32 octets)
                // depuis la source dans blk_buf[]
                S_FILL: begin
                    if (src_sd) begin
                        if (!sdram_req) begin
                            sdram_req   <= 1;
                            sdram_addr  <= src_ptr;
                            sdram_wstrb <= 4'h0;
                        end else if (sdram_ready) begin
                            sdram_req <= 0;
                            src_ptr   <= src_ptr + 4;
                            remaining <= (remaining > 4) ? (remaining - 4) : 0;
                            progress  <= progress + 4;
                            if (op_conv) begin
                                if (pair_cnt == 0) begin
                                    conv_lo  <= sdram_rdata;
                                    pair_cnt <= 1;
                                end else begin
                                    blk_buf[fill_cnt] <= {conv_pix(sdram_rdata[31:16]),
                                                       conv_pix(sdram_rdata[15:0]),
                                                       conv_pix(conv_lo[31:16]),
                                                       conv_pix(conv_lo[15:0])};
                                    pair_cnt <= 0;
                                    fill_cnt <= fill_cnt + 1;
                                    if (fill_cnt + 1 == blk_words) begin
                                        drain_cnt <= 0;
                                        state     <= S_DRAIN;
                                    end
                                end
                            end else begin
                                blk_buf[fill_cnt] <= sdram_rdata;
                                fill_cnt <= fill_cnt + 1;
                                if (fill_cnt + 1 == blk_words) begin
                                    drain_cnt <= 0;
                                    state     <= S_DRAIN;
                                end
                            end
                        end
                    end else if (src_sram) begin
                        // 1 mot 32 bits = 2 lectures SRAM 16 bits
                        if (!sram_req) begin
                            sram_req  <= 1;
                            sram_we   <= 0;
                            sram_addr <= src_ptr[19:1] + {18'd0, sr_half[0]};
                        end else if (sram_ready) begin
                            sram_req <= 0;
                            if (sr_half == 0) begin
                                wlo     <= sram_rdata;
                                sr_half <= 1;
                            end else begin
                                blk_buf[fill_cnt] <= {sram_rdata, wlo};
                                sr_half   <= 0;
                                fill_cnt  <= fill_cnt + 1;
                                src_ptr   <= src_ptr + 4;
                                remaining <= (remaining > 4) ? (remaining - 4) : 0;
                                progress  <= progress + 4;
                                if (fill_cnt + 1 == blk_words) begin
                                    drain_cnt <= 0;
                                    state     <= S_DRAIN;
                                end
                            end
                        end
                    end else begin // src_bram
                        case (bram_st)
                            2'd0: begin
                                bram_req  <= 1;
                                bram_we   <= 0;
                                bram_sel  <= src_ptr[14:13];
                                bram_addr <= src_ptr[12:2];
                                bram_st   <= 2'd1;
                            end
                            2'd1: begin
                                bram_req <= 0;
                                bram_st  <= 2'd2;
                            end
                            2'd2: begin
                                bram_st <= 2'd3;
                            end
                            default: begin // 2'd3 : bram_rdata valide (adresse enregistrée, latence 2)
                                blk_buf[fill_cnt] <= bram_rdata;
                                fill_cnt  <= fill_cnt + 1;
                                src_ptr   <= src_ptr + 4;
                                remaining <= (remaining > 4) ? (remaining - 4) : 0;
                                progress  <= progress + 4;
                                bram_st   <= 2'd0;
                                if (fill_cnt + 1 == blk_words) begin
                                    drain_cnt <= 0;
                                    state     <= S_DRAIN;
                                end
                            end
                        endcase
                    end
                end

                // ------------------------------------------------
                // DRAIN : réécrit le bloc vers la destination
                S_DRAIN: begin
                    if (dst_sd) begin
                        if (!sdram_req) begin
                            sdram_req   <= 1;
                            sdram_addr  <= dst_ptr;
                            sdram_wdata <= blk_buf[drain_cnt];
                            sdram_wstrb <= ((wr_total + 1 == total_words) ? tail_mask : 4'hF);
                        end else if (sdram_ready) begin
                            sdram_req <= 0;
                            dst_ptr   <= dst_ptr + 4;
                            wr_total  <= wr_total + 1;
                            drain_cnt <= drain_cnt + 1;
                            if (drain_cnt + 1 == blk_words) begin
                                if (remaining == 0) begin
                                    state <= S_DONE;
                                end else begin
                                    fill_cnt  <= 0; pair_cnt <= 0; sr_half <= 0;
                                    blk_words <= op_conv ? ((remaining >= 32) ? 4 : (remaining >> 3))
                                                         : ((remaining >= 32) ? 8 : ((remaining + 3) >> 2));
                                    state     <= S_FILL;
                                end
                            end
                        end
                    end else if (dst_sram) begin
                        // 1 mot 32 bits = 2 écritures SRAM 16 bits
                        if (!sram_req) begin
                            sram_req   <= 1;
                            sram_we    <= 1;
                            sram_addr  <= dst_ptr[19:1] + {18'd0, sr_half[0]};
                            sram_wdata <= (sr_half == 0) ? blk_buf[drain_cnt][15:0]
                                                         : blk_buf[drain_cnt][31:16];
                        end else if (sram_ready) begin
                            sram_req <= 0;
                            if (sr_half == 0) begin
                                sr_half <= 1;
                            end else begin
                                sr_half   <= 0;
                                drain_cnt <= drain_cnt + 1;
                                dst_ptr   <= dst_ptr + 4;
                                if (drain_cnt + 1 == blk_words) begin
                                    if (remaining == 0) begin
                                        state <= S_DONE;
                                    end else begin
                                        fill_cnt  <= 0; pair_cnt <= 0;
                                        blk_words <= (remaining >= 32) ? 8 : ((remaining + 3) >> 2);
                                        state     <= S_FILL;
                                    end
                                end
                            end
                        end
                    end else begin // dst_bram (ops 5 et 8)
                        case (bram_st)
                            2'd0: begin
                                bram_req   <= 1;
                                bram_we    <= 1;
                                bram_sel   <= dst_ptr[14:13];
                                bram_addr  <= dst_ptr[12:2];
                                bram_wdata <= blk_buf[drain_cnt];
                                bram_st    <= 2'd1;
                            end
                            default: begin // 2'd1 : écriture faite
                                bram_req  <= 0;
                                bram_st   <= 2'd0;
                                drain_cnt <= drain_cnt + 1;
                                dst_ptr   <= dst_ptr + 4;
                                if (drain_cnt + 1 == blk_words) begin
                                    if (remaining == 0) begin
                                        state <= S_DONE;
                                    end else begin
                                        fill_cnt  <= 0; pair_cnt <= 0; sr_half <= 0;
                                        blk_words <= (remaining >= 32) ? 8 : ((remaining + 3) >> 2);
                                        state     <= S_FILL;
                                    end
                                end
                            end
                        endcase
                    end
                end

                // ------------------------------------------------
                S_DONE: begin
                    status      <= 4'b0010;   // done, busy=0
                    ctrl_reg[0]  <= 0;
                    state       <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
