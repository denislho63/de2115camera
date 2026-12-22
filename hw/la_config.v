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

`define LA_SAMPLE_DIV 1       // horloge = 50 MHz, fenêtre 20 µs
// Mode test : DÉCOMMENTER `define LA_TESTMODE ci-dessous = signaux générés en interne
//             (compteur + toggles + walking-one) ; commenté = vrais signaux D5M/caméra.
//`define LA_TESTMODE
// Mode VGA : `define LA_VGA_MODE active = sonde les signaux VGA
//             (bit0=clk bit1=HS bit2=blank_n bit3..5=R/G/B[0] bit6=VS) — debug affichage.
// Mode UART : `define LA_UART_MODE active = sonde l'UART système (voir ci-dessous).
`define LA_UART_MODE
//`define LA_VGA_MODE
`ifdef LA_UART_MODE
`define LA_SAMPLE_DIV 1       // 50 MHz, fenêtre 20,5 µs ≈ 9,4 bits à 460800 bauds (108 éch/bit)
`define LA_TRIG_BIT   7       // front montant de rx_active (bit7) = début du bit start RX (commande 'U' + octet PC)
                           // autres : 3=tx_wr (début émission TX, octets test émis par la_demo), 6=rx_valid, 31=libre
`elsif LA_VGA_MODE
`define LA_SAMPLE_DIV 2       // 25 MHz = 1 échantillon/pixel, fenêtre 1024 px > 1 ligne (800 px)
`define LA_TRIG_BIT   6       // front montant de VGA_VS (bit 6) = fin de vsync
`elsif LA_TESTMODE
`define LA_TRIG_BIT   31      // acquisition libre en mode test
`else
`define LA_TRIG_BIT   2       // trigger sur front montant de D5M_LVAL (bit 2)
`endif

module la_signals (
    input  wire        clk_sys,
    input  wire        d5m_pixclk,
    input  wire        d5m_lval,
    input  wire        d5m_fval,
    input  wire        d5m_strobe,
    input  wire        d5m_sclk,
    input  wire        d5m_sdata,
    input  wire [11:0] d5m_d,     // données pixel brutes (debug)
    input  wire        cam_frame_start,
    input  wire        cam_frame_end,
    input  wire        cam_fb_valid,
    input  wire        cam_sdram_req,
    input  wire        key1,
    input  wire [4:0]  ccd_dbg,   // {line_start, x_cnt[15], y_cnt[0], in_frame, pixel_valid}
    // signaux VGA (mode LA_VGA_MODE)
    input  wire        vga_clk,
    input  wire        vga_hs,
    input  wire        vga_vs,
    input  wire        vga_blank_n,
    input  wire [7:0]  vga_r,
    input  wire [7:0]  vga_g,
    input  wire [7:0]  vga_b,
    // signaux UART sys (mode LA_UART_MODE)
    input  wire        uart_txd,
    input  wire        uart_rxd,
    input  wire [13:0] uart_dbg,   // {rx_shift[9:0], rx_active, rx_valid, tx_busy, rxd_sync2}
    input  wire        uart_tx_wr, // strobe écriture registre DATA (lance TX)
    input  wire        uart_rx_rd, // strobe lecture registre DATA (clear rx_valid)
    output wire [15:0] la_bus
);
`ifdef LA_UART_MODE
    // ---- Signaux UART sys (domaine clk_sys) ----
    // bit0=TXD pin   bit1=RXD pin   bit2=rxd_sync2   bit3=tx_wr   bit4=rx_rd
    // bit5=tx_busy   bit6=rx_valid  bit7=rx_active   bits15..8=rx_shift[7:0]
    assign la_bus = {uart_dbg[11:4], uart_dbg[3], uart_dbg[2], uart_dbg[1],
                     uart_rx_rd, uart_tx_wr, uart_dbg[0], uart_rxd, uart_txd};
`elsif LA_VGA_MODE
    // ---- Signaux VGA (domaine vga_clk 25 MHz) synchronisés sur clk_sys (50 MHz) ----
    // bit0 = vga_clk   bit1 = vga_hs   bit2 = vga_blank_n
    // bit3 = vga_r[0]   bit4 = vga_g[0]  bit5 = vga_b[0]
    // bit6 = vga_vs  <- LA_TRIG_BIT=6 : front montant de VS (fin de vsync, actif bas)
    wire [6:0] vga_vec = {vga_vs, vga_b[0], vga_g[0], vga_r[0], vga_blank_n, vga_hs, vga_clk};
    reg [6:0] vga_s1, vga_s2;
    always @(posedge clk_sys) begin
        vga_s1 <= vga_vec;   // double bascule : CDC vga_clk -> clk_sys
        vga_s2 <= vga_s1;
    end
    assign la_bus = {9'b0, vga_s2};
`elsif LA_TESTMODE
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
        d5m_d[11:8],    // bits 15..12 : D5M_D[11:8]
        d5m_d[7:4],     // bits 11..8  : D5M_D[7:4]
        d5m_d[3:0],     // bits  7..4 : D5M_D[3:0]
        d5m_fval,       // bit  3
        d5m_lval,       // bit  2  <- trigger par défaut
        d5m_pixclk,     // bit  1
        ccd_dbg[0]      // bit  0 : pixel_valid
    };
`endif
endmodule

`default_nettype wire
