// ============================================================================
//  vga_controller.v — VGA 640x480@60Hz, frame buffer 8 bpp en SRAM externe
//
//  SRAM 1 Mo (512K mots 16 bits) découpée virtuellement en 4 blocs de
//  640*480 = 307200 octets (0x4B000) :
//    bloc 1 @ octet 0x00000 (mot 16b 0x00000) : image brute caméra RGB8 RRRGGGBB
//    bloc 2 @ octet 0x4B000 (mot 16b 0x25800) : image niveaux de gris 8 bits
//    bloc 3 @ octet 0x96000 (mot 16b 0x4B000) : overlay utilisateur RGB8
//    bloc 4 @ octet 0xE1000 (mot 16b 0x70800) : reste de la SRAM (libre)
//
//  Modes (vmode[2:0] = {b3,b2,b1}, registre VGA_CTRL @ 0x2000_0080) :
//    001 = bloc1 seul (RGB8)   010 = bloc2 seul (gris)   100 = bloc3 seul (RGB8)
//    101 = bloc1 + bloc3 : si octet bloc3 == 0xDB -> pixel bloc1, sinon pixel bloc3
//    110 = bloc2 + bloc3 : si octet bloc3 == 0xDB -> pixel bloc2 (gris), sinon bloc3
//  vlock=1 (VGA_CTRL bit8) : SRAM verrouillée -> affichage noir, la SRAM est
//    rendue au CPU/DMA (sram_interface bloque le port VGA).
//
//  Lecture SRAM par mot 16 bits = 2 pixels 8 bpp ; traitement par groupe de
//  4 pixels (mot 32 bits) pour la combinaison overlay. Banc circulaire de
//  8 mots (16 pixels) pour lisser les accès sys.
// ============================================================================
`default_nettype none
module vga_controller (
    input  wire        clk,         // 25.175 MHz pixel clock
    input  wire        rstn,
    // Frame buffer read port (vers sram_interface)
    output reg  [18:0] fb_addr,     // adresse SRAM (mot 16 bits) émise ce cycle
    input  wire [15:0] fb_data,     // mem[fb_addr(cycle précédent)] (latence 1)
    input  wire        fb_valid,   // 0 si accès sys en cours (mot perdu)
    // Config (registre VGA_CTRL)
    input  wire [2:0]  vmode,      // {b3, b2, b1}
    input  wire        vlock,       // 1 = SRAM verrouillée -> noir
    // VGA pins
    output reg  [7:0]  vga_r, vga_g, vga_b,
    output reg         vga_hs, vga_vs,
    output wire        vga_blank_n,
    output wire        vga_sync_n
);
    localparam H_VISIBLE=640, H_FRONT=16, H_SYNC=96, H_BACK=48, H_TOTAL=800;
    localparam V_VISIBLE=480, V_FRONT=10, V_SYNC=2, V_BACK=33, V_TOTAL=525;
    localparam IMG_W=640;
    localparam B2_BASE = 19'h25800;   // octet 0x4B000 / 2
    localparam B3_BASE = 19'h4B000;   // octet 0x96000 / 2
    localparam TRANSP  = 8'hDB;

    reg [9:0] h_cnt, v_cnt;
    wire vis = (h_cnt < H_VISIBLE) && (v_cnt < V_VISIBLE);

    // ---- décodage du mode ----
    wire m_b1 = vmode[0], m_b2 = vmode[1], m_b3 = vmode[2];
    wire combo    = m_b3 && (m_b1 || m_b2);
    wire [2:0] n_mots = combo ? 3'd4 : 3'd2;   // mots 16 bits lus par groupe de 4 pixels
    wire gris_mode = !combo && m_b2 && !m_b3;  // bloc2 seul = niveaux de gris
    reg [18:0] img_base;
    always @(*) begin
        if (!m_b3) img_base = m_b2 ? B2_BASE : (m_b1 ? 19'd0 : B3_BASE);
        else       img_base = m_b1 ? 19'd0 : B2_BASE;  // 1+3 -> bloc1, 2+3 -> bloc2
    end

    // ---- séquenceur d'adresses de lecture ----
    reg [9:0]  rd_x, rd_y;      // prochain groupe de 4 pixels à lire
    reg [1:0]  phase;            // mot courant dans le groupe (0..n_mots-1)
    wire [19:0] pix20    = rd_y * 20'd640 + {10'd0, rd_x}; // adresse octet du groupe
    wire [18:0] pix_half = pix20[19:1];                  // mot 16 bits de base du groupe
    reg [19:0] seq_addr;
    always @(*) begin
        case (phase)
            2'd0:    seq_addr = {1'b0, img_base} + {1'b0, pix_half};
            2'd1:    seq_addr = {1'b0, img_base} + {1'b0, pix_half} + 20'd1;
            2'd2:    seq_addr = {1'b0, B3_BASE}  + {1'b0, pix_half};
            default: seq_addr = {1'b0, B3_BASE}  + {1'b0, pix_half} + 20'd1;
        endcase
    end

    // ---- banc circulaire de réception : 8 mots 16 bits = 16 pixels ----
    reg [15:0] wbuf [0:7];
    reg [2:0]  head, tail;
    reg [3:0]  mcount;          // mots disponibles (0..8)
    reg [1:0]  pend;             // délai de flush du buffer après resync
    reg        emitted;         // une adresse a été émise au cycle précédent
    reg        half;            // octet courant dans le mot head (0=bas, 1=haut)
    reg [1:0]  pig;             // pixel courant dans le groupe de 4 (0..3)

    reg [15:0] img_mot, ov_mot;
    always @(*) begin
        img_mot = wbuf[(head + (pig >> 1)) & 3'd7];
        ov_mot  = wbuf[(head + 2'd2 + (pig >> 1)) & 3'd7];
    end

    wire [9:0] next_v = (v_cnt == V_TOTAL-1) ? 10'd0 : v_cnt + 10'd1;
    wire prech   = (rd_x == 10'd0) && (rd_y == next_v);   // précharge début de ligne en blanking
    wire emit_ok = !vlock && (mcount < 4'd8) && (vis || prech);

    reg do_push; reg [1:0] do_pop;
    reg [7:0] pix_img, pix_ov;
    integer i;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            h_cnt <= 0; v_cnt <= 10'd480;   // démarre en blanking vertical (précharge)
            vga_hs <= 1; vga_vs <= 1;
            fb_addr <= 0; emitted <= 0;
            phase <= 0; rd_x <= 0; rd_y <= 0;
            head <= 0; tail <= 0; mcount <= 0; half <= 0; pig <= 0; pend <= 0;
            vga_r <= 0; vga_g <= 0; vga_b <= 0;
            for (i = 0; i < 8; i = i + 1) wbuf[i] <= 16'h0;
        end else begin
            i = 0;   // i n'est utilisé que dans le reset (évite le latch warning)
            do_push = 1'b0; do_pop = 2'd0;

            // ---- compteurs + syncs ----
            if (h_cnt < H_TOTAL-1) h_cnt <= h_cnt + 10'd1;
            else begin
                h_cnt <= 0;
                if (v_cnt < V_TOTAL-1) v_cnt <= v_cnt + 10'd1;
                else v_cnt <= 0;
            end
            vga_hs <= !(h_cnt >= H_VISIBLE+H_FRONT && h_cnt < H_VISIBLE+H_FRONT+H_SYNC);
            vga_vs <= !(v_cnt >= V_VISIBLE+V_FRONT && v_cnt < V_VISIBLE+V_FRONT+V_SYNC);

            // ---- resync en DÉBUT de blanking (h_cnt == H_VISIBLE) ----
            // Le séquenceur de lecture est réaligné sur la ligne suivante
            // (rd = (0, next_v)). Le buffer n'est vidé que 3 cycles plus tard
            // (pend) : les mots en vol dans le pipeline (2 cycles de latence
            // fb_addr -> fb_data) sont alors poussés puis jetés par le flush,
            // donc aucun mot parasite n'apparaît en début de ligne, et aucune
            // dérive accumulée pendant les accès sys ne persiste. Le precharge
            // (prech) dispose ensuite de tout le blanking pour lire le premier
            // groupe de la ligne suivante.
            if (h_cnt == H_VISIBLE) begin
                rd_x <= 10'd0; rd_y <= next_v; phase <= 2'd0; emitted <= 1'b0;
                pend <= 2'd3;
            end else begin
            // ---- réception du mot émis au cycle précédent (latence 1) ----
            if (emitted) begin
                emitted <= 1'b0;
                if (fb_valid) begin
                    wbuf[tail] <= fb_data;
                    tail <= (tail == 3'd7) ? 3'd0 : tail + 3'd1;
                    do_push = 1'b1;
                    // avance le séquenceur
                    if (phase == n_mots - 3'd1) begin
                        phase <= 2'd0;
                        // 160 groupes de 4 px (rd_x = 0,4,...,636) = 640 px/ligne :
                        // au-delà (rd_x == 636 atteint) on wrappe directement,
                        // sinon rd_x=640 relirait les 4 premiers pixels de la ligne
                        // suivante (dérive de 4 px/ligne = défilement vertical).
                        if (rd_x < 10'd636) rd_x <= rd_x + 10'd4;
                        else begin
                            rd_x <= 10'd0;
                            rd_y <= (rd_y == V_VISIBLE-1) ? 10'd0 : rd_y + 10'd1;
                        end
                    end else phase <= phase + 2'd1;
                end else begin
                    // mot perdu (accès sys SRAM) : réémettre la même adresse
                    emitted <= 1'b1;
                    fb_addr <= seq_addr[18:0];
                end
            end
            // ---- émission d'une nouvelle adresse ----
            if (emit_ok && !emitted) begin
                fb_addr <= seq_addr[18:0];
                emitted <= 1'b1;
            end

            // ---- affichage + consommation d'un pixel ----
            pix_img = 8'h00; pix_ov = 8'h00;
            if (!vlock && vis && mcount != 0) begin
                pix_img = half ? img_mot[15:8] : img_mot[7:0];
                if (combo) pix_ov = half ? ov_mot[15:8] : ov_mot[7:0];
                if (combo && m_b1) begin
                    // 1+3 : ov == 0xDB -> pixel bloc1, sinon pixel bloc3 (tous deux RGB8)
                    if (pix_ov != TRANSP) pix_img = pix_ov;
                    vga_r <= {pix_img[7:5], pix_img[7:5], pix_img[7:6]};
                    vga_g <= {pix_img[4:2], pix_img[4:2], pix_img[4:3]};
                    vga_b <= {pix_img[1:0], pix_img[1:0], pix_img[1:0], pix_img[1:0]};
                end else if (combo) begin
                    // 2+3 : ov == 0xDB -> gris bloc2, sinon RGB8 bloc3 (overlay = bloc3)
                    if (pix_ov == TRANSP) begin
                        vga_r <= pix_img; vga_g <= pix_img; vga_b <= pix_img;
                    end else begin
                        vga_r <= {pix_ov[7:5], pix_ov[7:5], pix_ov[7:6]};
                        vga_g <= {pix_ov[4:2], pix_ov[4:2], pix_ov[4:3]};
                        vga_b <= {pix_ov[1:0], pix_ov[1:0], pix_ov[1:0], pix_ov[1:0]};
                    end
                end else if (gris_mode) begin
                    vga_r <= pix_img; vga_g <= pix_img; vga_b <= pix_img;
                end else begin
                    vga_r <= {pix_img[7:5], pix_img[7:5], pix_img[7:6]};
                    vga_g <= {pix_img[4:2], pix_img[4:2], pix_img[4:3]};
                    vga_b <= {pix_img[1:0], pix_img[1:0], pix_img[1:0], pix_img[1:0]};
                end
                // avance consommation : 2 mots (4 pixels) consommés par groupe
                // -> head += 2 une seule fois en fin de groupe (pig==3).
                // (avant : head avançait à pig=1, donc pig=2,3 indexaient
                //  head+2 -> chaque mot affiché 2 fois, un mot sur deux sauté)
                if (pig == 2'd3) begin
                    head   <= head + 2'd2;   // wrap mod 8 automatique (3 bits)
                    do_pop = 2'd2;
                end
                pig  <= pig + 2'd1;   // wrap 3 -> 0
                half <= ~half;
            end else begin
                vga_r <= 0; vga_g <= 0; vga_b <= 0;
            end

            // ---- bilan mcount ----
            mcount <= mcount + (do_push ? 4'd1 : 4'd0) - {2'b00, do_pop};
            // ---- flush différé du buffer après resync (laisse passer les
            // mots en vol du pipeline, puis les jette) ----
            if (pend != 2'd0) begin
                pend <= pend - 2'd1;
                if (pend == 2'd1) begin
                    head   <= tail + {2'b00, do_push};  // jette aussi le mot pushé ce cycle
                    mcount <= 4'd0;
                    pig    <= 2'd0;
                    half   <= 1'b0;
                end
            end
            end // h_cnt != H_VISIBLE
        end
    end

    assign vga_blank_n = vis;
    assign vga_sync_n  = 1'b0;

endmodule
`default_nettype wire
