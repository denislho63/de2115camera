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

`define LA_SAMPLE_DIV 256     // horloge = 50 MHz / 256 = 195 kHz, fenêtre 5,2 ms
// Mode test : DÉCOMMENTER `define LA_TESTMODE ci-dessous = signaux générés en interne
//             (compteur + toggles + walking-one) ; commenté = vrais signaux D5M/caméra.
//`define LA_TESTMODE
`ifdef LA_TESTMODE
`define LA_TRIG_BIT   31      // acquisition libre en mode test
`else
`define LA_TRIG_BIT   5       // trigger sur cam_frame_start (bit 5, pulse 8 cycles)
`endif

module la_signals (
    input  wire        clk_sys,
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
    input  wire [4:0]  ccd_dbg,   // {line_start, x_cnt[15], y_cnt[0], in_frame, pixel_valid}
    output wire [15:0] la_bus
);
`ifdef LA_TESTMODE
    // ---- Générateur de signaux de test (clk_sys = 50 MHz) ----
    // prescaler 16 bits ; cnt8 = prescaler[15:8] (incrément tous les 256 clk)
    // bit8 = prescaler[10], bit9 = prescaler[8], bit10 = prescaler[6],
    // bit11 = prescaler[4] (toggle rapide), bits15..12 = walking-one
    reg [15:0] presc;
    reg [3:0]  walk;
    always @(posedge clk_sys) begin
        presc <= presc + 1;
        if (presc[11:0] == 12'hFFF)
            walk <= {walk[2:0], walk[3]};
    end
    assign la_bus = {
        walk,             // bits 15..12 : walking-one (1 bit à 1 qui tourne)
        presc[4],         // bit 11 : toggle rapide
        presc[6],         // bit 10
        presc[8],         // bit  9
        presc[10],        // bit  8
        presc[15:8]       // bits  7..0 : compteur 8 bits
    };
`else
    assign la_bus = {
        ccd_dbg[4],     // bit 15 : line_start (pulse)
        ccd_dbg[3],     // bit 14 : x_cnt[15]
        ccd_dbg[2],     // bit 13 : y_cnt[0]
        ccd_dbg[1],     // bit 12 : in_frame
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
        ccd_dbg[0]      // bit  0 : pixel_valid
    };
`endif
endmodule

`default_nettype wire
