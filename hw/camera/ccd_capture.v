// ============================================================================
//  ccd_capture.v — Capture de trame depuis la caméra D5M (OV5640)
//
//  Signaux D5M :
//    D5M_D[11:0]   : données pixel (12 bits, Bayer RAW)
//    D5M_PIXLCLK   : horloge pixel (PCLK)
//    D5M_LVAL     : line valid (actif pendant une ligne)
//    D5M_FVAL     : frame valid (actif pendant une trame)
//    D5M_STROBE   : strobe (flash) — non utilisé ici
//
//  Sortie :
//    pixel_data[11:0] + pixel_valid, synchronisés sur pixclk
//    frame_start (1 cycle en début de trame), line_start, line_end
//    résolution configurable : active_width, active_height
// ============================================================================
`default_nettype none

module ccd_capture #(
    parameter MAX_WIDTH  = 2592,   // résolution max OV5640
    parameter MAX_HEIGHT = 1944
) (
    input  wire        pixclk,        // D5M_PIXLCLK
    input  wire        rstn,

    // Entrées caméra
    input  wire [11:0] d5m_d,
    input  wire        d5m_lval,
    input  wire        d5m_fval,

    // Configuration (from registers)
    input  wire [15:0] cfg_width,     // largeur active (ex: 640)
    input  wire [15:0] cfg_height,    // hauteur active (ex: 480)

    // Sortie vers RAW2RGB / FIFO
    output reg  [11:0] pixel_data,
    output reg         pixel_valid,
    output reg         frame_start,   // pulse 1 cycle en début de frame
    output reg         line_start,    // pulse 1 cycle en début de ligne
    output reg         line_end,      // pulse 1 cycle en fin de ligne
    output reg         frame_end,     // pulse 1 cycle en fin de frame
    output wire [4:0]   dbg            // {line_start, x_cnt[15], y_cnt[0], in_frame, pixel_valid_now}
);
    assign dbg = {line_start, x_cnt[15], y_cnt[0], in_frame, pixel_valid};

    reg [15:0] x_cnt, y_cnt;
    reg        in_frame, in_line;
    reg        fval_prev, lval_prev;
    reg        wait_line;   // 1 après frame_start : attendre le 1er début de ligne
    reg [3:0]  fs_cnt;      // durée du pulse frame_start (plusieurs cycles pour le 2FF)
    reg [3:0]  fe_cnt;      // idem pour frame_end

    always @(posedge pixclk or negedge rstn) begin
        if (!rstn) begin
            x_cnt <= 0; y_cnt <= 0;
            in_frame <= 0; in_line <= 0; wait_line <= 0; fs_cnt <= 0; fe_cnt <= 0;
            pixel_data <= 0; pixel_valid <= 0;
            frame_start <= 0; line_start <= 0; line_end <= 0; frame_end <= 0;
            fval_prev <= 0; lval_prev <= 0;
        end else begin
            // Clear pulses
            frame_start <= 0; line_start <= 0; line_end <= 0; frame_end <= 0;
            pixel_valid <= 0;

            fval_prev <= d5m_fval;
            lval_prev <= d5m_lval;

            // Détection début de frame (front montant FVAL)
            if (d5m_fval && !fval_prev) begin
                in_frame <= 1;
                y_cnt <= 0;
                x_cnt <= 0;
                wait_line <= 1;   // ne capturer qu'à partir du 1er début de ligne
                fs_cnt <= 8;     // pulse frame_start maintenu 8 cycles (visible par le 2FF du moteur)
            end
            if (fs_cnt != 0) begin
                fs_cnt <= fs_cnt - 1;
                frame_start <= 1;
            end

            // Détection fin de frame (front descendant FVAL)
            if (!d5m_fval && fval_prev && in_frame) begin
                in_frame <= 0;
                fe_cnt <= 8;      // pulse frame_end maintenu 8 cycles (2FF du moteur)
            end
            if (fe_cnt != 0) begin
                fe_cnt <= fe_cnt - 1;
                frame_end <= 1;
            end

            if (in_frame) begin
                // Détection début/fin de ligne
                if (d5m_lval && !lval_prev) begin
                    in_line <= 1;
                    wait_line <= 0;       // 1er début de ligne après FVAL atteint
                    if (y_cnt < cfg_height)
                        line_start <= 1;
                    // Le 1er pixel de la ligne est capturé sur ce même clock
                    // (sauf si wait_line était encore à 1 : 1ère ligne après FVAL)
                    if (d5m_fval && y_cnt < cfg_height && !wait_line) begin
                        pixel_data  <= d5m_d;
                        pixel_valid <= 1;
                        x_cnt <= 1;      // pixel 0 déjà compté
                    end else begin
                        x_cnt <= 0;      // on capturera à partir du prochain clock
                    end
                end else if (d5m_lval && d5m_fval && !wait_line) begin
                    // Capture pixel si dans la zone active (x_cnt < width → 1280 px/ligne au total)
                    if (x_cnt < cfg_width && y_cnt < cfg_height) begin
                        pixel_data  <= d5m_d;
                        pixel_valid <= 1;
                    end
                    x_cnt <= x_cnt + 1;
                end
                if (!d5m_lval && lval_prev) begin
                    in_line <= 0;
                    if (y_cnt < cfg_height)
                        line_end <= 1;
                    // Incrément ligne à la fin de LVAL
                    y_cnt <= y_cnt + 1;
                end
            end
        end
    end

endmodule
`default_nettype wire
