// ============================================================================
//  d5m_controller.v — Contrôleur caméra D5M complet (top du sous-système)
//
//  Intègre :
//    - ccd_capture.v     : capture des pixels depuis la D5M
//    - raw2rgb.v         : conversion Bayer RAW → RGB565
//    - d5m_i2c_config.v  : configuration SCCB de l'OV5640
//
//  Interface MMIO (base 0x2000_0700) :
//    0x00 CTRL      : bit0=start_capture, bit1=soft_reset, bit2=snapshot
//    0x04 STATUS    : bit0=busy, bit1=frame_done, bit2=init_done, bit3=fifo_full
//    0x08 WIDTH     : largeur active (ex: 640)
//    0x0C HEIGHT    : hauteur active (ex: 480)
//    0x10 FRAME_ADDR: adresse SDRAM du frame buffer destination
//    0x14 PIXEL_OUT : dernier pixel RGB565 capturé (lecture)
//    0x18 LINE_CNT  : compteur de lignes (lecture)
//    0x1C FRAME_CNT : compteur de trames (lecture)
//
//  Ports D5M physiques connectés au top-level.
// ============================================================================
`default_nettype none

module d5m_controller (
    input  wire        clk_sys,       // 50 MHz
    input  wire        rstn,

    // Registres MMIO
    input  wire        reg_sel,
    input  wire [7:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // IRQ
    output wire        frame_done_irq,
    output wire        frame_start_out,
    output wire        frame_end_out,

    // Ports D5M physiques
    input  wire [11:0] D5M_D,
    input  wire        D5M_FVAL,
    input  wire        D5M_LVAL,
    input  wire        D5M_PIXLCLK,
    input  wire        D5M_STROBE,
    output wire        D5M_RESET_N,
    output wire        D5M_SCLK,
    inout  wire        D5M_SDATA,
    output wire        D5M_TRIGGER,
    output wire        D5M_XCLKIN,

    // Horloge XCLK pour la caméra (générée par PLL externe, passée ici)
    input  wire        d5m_xclk,

    // Sortie vers DMA/SDRAM (frame buffer)
    output wire [15:0] fb_data,
    output wire        fb_valid,
    output wire [31:0] fb_addr,
    input  wire        fb_ready
);

    // ---- Registres internes ----
    reg [31:0] ctrl_reg;
    reg [31:0] width_reg, height_reg, frame_addr_reg;
    reg [31:0] frame_cnt, line_cnt;
    reg        init_start;

    // Sync registres
    wire soft_reset = ctrl_reg[1];
    wire start_capture = ctrl_reg[0];
    wire snapshot = ctrl_reg[2];

    // ---- ccd_capture ----
    // Schéma d'échantillonnage identique à la démo Terasic de référence :
    // entrées D5M enregistrées sur front montant de PIXLCLK, puis capture
    // traitée sur front descendant (~PIXLCLK) pour un timing propre.
    wire [11:0] raw_data;
    wire        raw_valid, frame_start, line_start, line_end, frame_end;
    reg [15:0] x_pos, y_pos;
    reg [11:0] r_d;
    reg        r_lval, r_fval;

    always @(posedge D5M_PIXLCLK) begin
        r_d    <= D5M_D;
        r_lval <= D5M_LVAL;
        r_fval <= D5M_FVAL;
    end

    ccd_capture #(.MAX_WIDTH(2592), .MAX_HEIGHT(1944)) u_ccd (
        .pixclk(~D5M_PIXLCLK),
        .rstn(rstn & ~soft_reset),
        .d5m_d(r_d),
        .d5m_lval(r_lval),
        .d5m_fval(r_fval),
        .cfg_width(width_reg[15:0]),
        .cfg_height(height_reg[15:0]),
        .pixel_data(raw_data),
        .pixel_valid(raw_valid),
        .frame_start(frame_start),
        .line_start(line_start),
        .line_end(line_end),
        .frame_end(frame_end)
    );

    // Compteur x/y pour raw2rgb
    always @(posedge D5M_PIXLCLK or negedge rstn) begin
        if (!rstn) begin
            x_pos <= 0; y_pos <= 0;
        end else begin
            if (frame_start) begin
                x_pos <= 0; y_pos <= 0;
            end else if (line_start) begin
                x_pos <= 0; y_pos <= y_pos + 1;
            end else if (raw_valid) begin
                x_pos <= x_pos + 1;
            end
        end
    end

    // ---- raw2rgb ----
    wire [15:0] rgb565;
    wire        rgb_valid;

    raw2rgb u_raw2rgb (
        .clk(D5M_PIXLCLK),
        .rstn(rstn & ~soft_reset),
        .raw_data(raw_data),
        .raw_valid(raw_valid),
        .x_pos(x_pos),
        .y_pos(y_pos),
        .line_start(line_start),
        .frame_start(frame_start),
        .rgb565(rgb565),
        .rgb_valid(rgb_valid)
    );

    // ---- d5m_i2c_config ----
    wire        i2c_init_done, i2c_busy, i2c_irq;
    wire [31:0] i2c_rdata;
    wire        i2c_ready;

    // Config SCCB Terasic (I2C_CCD_Config) — éprouvée sur DE2-115+D5M, auto-config après reset
    I2C_CCD_Config u_i2c_cfg (
        .iCLK(clk_sys),
        .iRST_N(rstn),
        .iZOOM_MODE_SW(1'b0),
        .iEXPOSURE_ADJ(1'b0),
        .iEXPOSURE_DEC_p(1'b0),
        .I2C_SCLK(D5M_SCLK),
        .I2C_SDAT(D5M_SDATA)
    );
    assign i2c_init_done = 1'b1;
    assign i2c_busy = 1'b0;
    assign i2c_irq = 1'b0;
    assign i2c_ready = 1'b0;
    assign i2c_rdata = 32'h0;

    // ---- Control ----
    assign D5M_RESET_N = rstn & ~soft_reset;
    assign D5M_TRIGGER = 1'b1;   // mode free-running
    assign D5M_XCLKIN  = d5m_xclk;

    // ---- Frame buffer output ----
    reg [31:0] fb_addr_cnt;
    assign fb_data = rgb565;
    assign fb_valid = rgb_valid & start_capture;
    assign fb_addr = frame_addr_reg + fb_addr_cnt;

    always @(posedge D5M_PIXLCLK or negedge rstn) begin
        if (!rstn) begin
            fb_addr_cnt <= 0;
        end else if (frame_start) begin
            fb_addr_cnt <= 0;
        end else if (rgb_valid && start_capture && fb_ready) begin
            fb_addr_cnt <= fb_addr_cnt + 2; // 2 octets par pixel RGB565
        end
    end

    // ---- Compteurs ----
    reg [31:0] pix_count;       // compteur total de pixel_valid (debug)
    reg [31:0] pixclk_cnt;      // compteur fronts PIXCLK (debug)
    reg [31:0] fval_cnt;        // cycles FVAL=1 (debug)
    reg [11:0] first_pixel;     // premier pixel reçu (debug)
    reg        got_first;
    reg [31:0] frame_pix_cnt;   // pixels dans la trame courante
    reg [31:0] frame_pix_last;  // pixels de la dernière trame (latch à frame_end)
    reg [31:0] frame_line_cnt;  // lignes dans la trame courante
    reg [31:0] frame_line_last; // lignes de la dernière trame
    reg [31:0] frame_fval_cnt;  // cycles FVAL=1 dans la trame courante
    reg [31:0] frame_fval_last; // cycles FVAL=1 de la dernière trame
    reg [31:0] frame_lval_cnt;  // cycles LVAL=1 dans la trame courante (sonde)
    reg [31:0] frame_lval_last; // cycles LVAL=1 de la dernière trame
    reg [31:0] frame_lpulse_cnt;  // fronts montants LVAL dans la trame (sonde)
    reg [31:0] frame_lpulse_last;
    reg [31:0] frame_both_cnt;  // cycles LVAL&FVAL dans la trame (sonde)
    reg [31:0] frame_both_last;
    reg        r_lval_prev;
    always @(posedge D5M_PIXLCLK or negedge rstn) begin
        if (!rstn) begin
            frame_cnt <= 0; line_cnt <= 0;
            pix_count <= 0; pixclk_cnt <= 0; fval_cnt <= 0;
            first_pixel <= 0; got_first <= 0;
            frame_pix_cnt <= 0; frame_pix_last <= 0;
            frame_line_cnt <= 0; frame_line_last <= 0;
            frame_fval_cnt <= 0; frame_fval_last <= 0;
            frame_lval_cnt <= 0; frame_lval_last <= 0;
            frame_lpulse_cnt <= 0; frame_lpulse_last <= 0;
            frame_both_cnt <= 0; frame_both_last <= 0;
            r_lval_prev <= 0;
        end else begin
            pixclk_cnt <= pixclk_cnt + 1;
            r_lval_prev <= r_lval;
            if (r_lval) begin
                frame_lval_cnt <= frame_lval_cnt + 1;
                if (r_fval) frame_both_cnt <= frame_both_cnt + 1;
            end
            if (r_lval && !r_lval_prev)
                frame_lpulse_cnt <= frame_lpulse_cnt + 1;
            if (D5M_FVAL) begin
                fval_cnt <= fval_cnt + 1;
                frame_fval_cnt <= frame_fval_cnt + 1;
            end
            if (frame_end) begin
                frame_cnt <= frame_cnt + 1;
                frame_pix_last <= frame_pix_cnt;
                frame_line_last <= frame_line_cnt;
                frame_fval_last <= frame_fval_cnt;
                frame_lval_last <= frame_lval_cnt;
                frame_lpulse_last <= frame_lpulse_cnt;
                frame_both_last <= frame_both_cnt;
            end
            if (line_end) begin
                line_cnt  <= line_cnt + 1;
                frame_line_cnt <= frame_line_cnt + 1;
            end
            if (frame_start) begin
                line_cnt <= 0;
                frame_pix_cnt <= 0;
                frame_line_cnt <= 0;
                frame_fval_cnt <= 0;
                frame_lval_cnt <= 0;
                frame_lpulse_cnt <= 0;
                frame_both_cnt <= 0;
            end
            if (raw_valid) begin
                pix_count <= pix_count + 1;
                frame_pix_cnt <= frame_pix_cnt + 1;
                if (!got_first) begin
                    first_pixel <= raw_data;
                    got_first <= 1;
                end
            end
        end
    end

    assign frame_done_irq = frame_end;
    assign frame_start_out = frame_start;
    assign frame_end_out   = frame_end;

    // ---- Registres MMIO ----
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ctrl_reg <= 0; width_reg <= 640; height_reg <= 480;
            frame_addr_reg <= 32'h1000_0000;
            reg_rdata <= 0; reg_ready <= 0;
            init_start <= 0;
        end else begin
            reg_ready <= 0;

            if (reg_sel && reg_we) begin
                case (reg_off[7:2])
                    6'h00: ctrl_reg        <= reg_wdata;       // 0x00
                    6'h01: ;                                    // 0x04 STATUS (RO)
                    6'h02: width_reg       <= reg_wdata;       // 0x08
                    6'h03: height_reg      <= reg_wdata;       // 0x0C
                    6'h04: frame_addr_reg  <= reg_wdata;       // 0x10
                    6'h05: ;                                    // 0x14 PIXEL_OUT (RO)
                    6'h06: ;                                    // 0x18 LINE_CNT (RO)
                    6'h07: ;                                    // 0x1C FRAME_CNT (RO)
                endcase
                reg_ready <= 1;
            end else if (reg_sel && !reg_we) begin
                case (reg_off[7:2])
                    6'h00: reg_rdata <= ctrl_reg;
                    6'h01: reg_rdata <= {28'h0, i2c_init_done, frame_end, i2c_busy, start_capture};
                    6'h02: reg_rdata <= width_reg;
                    6'h03: reg_rdata <= height_reg;
                    6'h04: reg_rdata <= frame_addr_reg;
                    6'h05: reg_rdata <= {16'h0, rgb565};
                    6'h06: reg_rdata <= line_cnt;
                    6'h07: reg_rdata <= frame_cnt;
                    6'h08: reg_rdata <= pix_count;        // 0x20
                    6'h09: reg_rdata <= {20'h0, got_first, first_pixel}; // 0x24
                    6'h0A: reg_rdata <= pixclk_cnt;       // 0x28
                    6'h0B: reg_rdata <= fval_cnt;         // 0x2C
                    6'h0C: reg_rdata <= frame_pix_last;   // 0x30 pixels/trame
                    6'h0D: reg_rdata <= frame_line_last;  // 0x34 lignes/trame
                    6'h0E: reg_rdata <= frame_fval_last;  // 0x38 cycles FVAL/trame
                    6'h0F: reg_rdata <= frame_lval_last;  // 0x3C cycles LVAL/trame
                    6'h10: reg_rdata <= frame_lpulse_last;// 0x40 fronts LVAL/trame
                    6'h11: reg_rdata <= frame_both_last;  // 0x44 cycles LVAL&FVAL/trame
                    default: reg_rdata <= i2c_rdata; // 0x48+ → I2C config
                endcase
                reg_ready <= 1;
            end
        end
    end

endmodule
`default_nettype wire
