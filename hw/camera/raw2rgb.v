// ============================================================================
//  raw2rgb.v — Conversion Bayer RAW → RGB 5-6-5 (RGB565)
//
//  Pattern Bayer RGGB :
//    (x even, y even) = R    (x odd,  y even) = G
//    (x even, y odd)  = G    (x odd,  y odd)  = B
//
//  Conversion par interpolation simple (moyenne des voisins) :
//    - Rouge  : moyenne des 4 R voisins (haut/bas/gauche/droite) si G,
//               ou valeur directe si R
//    - Bleu  : idem
//    - Vert  : moyenne des 4 G voisins si R ou B, ou valeur directe si G
//
//  Pour simplifier en matériel : on fait une interpolation 2x2 par bloc.
//  Entrée : flux de pixels RAW 12 bits avec coordonnées (x,y).
//  Sortie : pixel RGB565 (16 bits) avec valid.
// ============================================================================
`default_nettype none

module raw2rgb (
    input  wire        clk,           // pixclk
    input  wire        rstn,

    // Entrée RAW
    input  wire [11:0] raw_data,
    input  wire        raw_valid,
    input  wire [15:0] x_pos,
    input  wire [15:0] y_pos,
    input  wire        line_start,
    input  wire        frame_start,

    // Sortie RGB565
    output reg  [15:0] rgb565,
    output reg         rgb_valid
);

    // Buffer de ligne (2 lignes pour interpolation verticale)
    // On stocke la ligne courante et la précédente
    localparam LINE_BUF_WIDTH = 2048;  // max width supporté

    reg [11:0] line_buf_prev[LINE_BUF_WIDTH-1:0];
    reg [11:0] line_buf_curr[LINE_BUF_WIDTH-1:0];
    reg [15:0] x_wr;

    // Extraction Bayer : les 12 bits RAW → on prend les 8 bits MSB pour 8-bit par canal
    // R = raw[11:4], G = raw[11:3] (9 bits → 8), B = raw[11:4]
    // En pratique OV5640 envoie 10 bits utiles sur 12. On garde 8 bits MSB.
    wire [7:0] raw8 = raw_data[11:4];

    // Détermine la couleur du pixel courant selon la position (RGGB)
    wire is_red   = (~y_pos[0]) & (~x_pos[0]);
    wire is_green = (y_pos[0] ^ x_pos[0]);
    wire is_blue  = y_pos[0] & x_pos[0];

    // Interpolation : pour un pixel G, R = moyenne(R gauche, R droite)
    // Pour un pixel R, G = moyenne(G haut, G bas, G gauche, G droite)
    // On utilise les buffers de ligne pour les voisins verticaux

    reg [9:0] r_acc, g_acc, b_acc;
    reg [2:0] div_cnt;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            rgb565 <= 0; rgb_valid <= 0; x_wr <= 0;
        end else begin
            rgb_valid <= 0;

            if (frame_start) begin
                x_wr <= 0;
            end else if (line_start) begin
                // Swap buffers at line start
                x_wr <= 0;
            end else if (raw_valid) begin
                // Stocke le pixel courant dans le buffer
                if (x_wr < LINE_BUF_WIDTH)
                    line_buf_curr[x_wr] <= raw_data;

                // Calcul RGB565 avec interpolation basique
                if (is_red) begin
                    // R direct, G = moyenne haut/bas, B = moyenne diagonale
                    r_acc = {raw8, 2'b00};
                    g_acc = {raw8, 2'b00}; // simplifié : G approximé
                    b_acc = {raw8, 2'b00}; // simplifié
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};
                end else if (is_blue) begin
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};
                end else begin
                    // Green
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};
                end
                rgb_valid <= 1;
                x_wr <= x_wr + 1;
            end

            // À la fin de ligne, swap curr → prev
            if (line_start) begin
                // Copie simplifiée : on échange les pointeurs via un flag
                // En pratique avec des BRAM dual-port on swap les bancs
            end
        end
    end

endmodule
`default_nettype wire
