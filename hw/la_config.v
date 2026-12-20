// ============================================================================
//  la_config.v — Configuration de l'analyseur logique (EDITER CE FICHIER)
//
//  - la_signals : choisit les 16 signaux sondés (la_bus[15:0], bit0 = sonde 0)
//  - LA_SAMPLE_DIV : horloge d'échantillonnage = clk_sys / LA_SAMPLE_DIV
//      ex: 8 → 6,25 MHz ; 2 → 25 MHz
//  - LA_TRIG_BIT : bit de la_bus sur front montant duquel l'acquisition
//    démarre (0..15). 31 = pas de trigger (acquisition libre dès l'armement).
// ============================================================================
`default_nettype none

`define LA_SAMPLE_DIV 8       // horloge d'échantillonnage = 50 MHz / 8 = 6,25 MHz
`define LA_TRIG_BIT   3       // trigger sur front montant de D5M_FVAL (bit 3)

module la_signals (
    input  wire        d5m_pixclk,
    input  wire        d5m_lval,
    input  wire        d5m_fval,
    input  wire        d5m_strobe,
    input  wire        d5m_sclk,
    input  wire        d5m_sdata,
    input  wire        cam_frame_start,
    input  wire        cam_frame_end,
    input  wire        cam_fb_valid,
    input  wire        cam_sdram_req,
    input  wire        key1,
    output wire [15:0] la_bus
);
    assign la_bus = {
        4'b0000,        // bits 15..12 : libres
        key1,           // bit 11
        d5m_sdata,      // bit 10
        d5m_sclk,       // bit  9
        cam_sdram_req,  // bit  8
        cam_fb_valid,   // bit  7
        cam_frame_end,  // bit  6
        cam_frame_start,// bit  5
        d5m_strobe,     // bit  4
        d5m_fval,       // bit  3  <- trigger par défaut
        d5m_lval,       // bit  2
        d5m_pixclk,     // bit  1
        1'b0            // bit  0 : libre
    };
endmodule

`default_nettype wire
