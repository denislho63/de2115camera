// ============================================================================
//  soc_core.v — Cœur du SoC RISC-V (PicoRV32 + bus + tous les périphériques)
//
//  Extrait de DE2115camera.v pour alléger le top-level.
//  Ce module reçoit les horloges du PLL externe et tous les signaux
//  de bord de la DE2-115, et instancie :
//    CPU, bus arbiter, BRAM, SDRAM, VGA/SRAM, DMA, IRQ, JTAG,
//    HMI, LCD, UART, I2C, SPI, SD, USB, Caméra D5M.
// ============================================================================
`default_nettype none
`include "la_config.v"   // LA_SAMPLE_DIV / LA_TRIG_BIT + module la_signals

module soc_core (
    input  wire        clk_cpu,       // 50 MHz
    input  wire        sdram_clk,     // 100 MHz
    input  wire        vga_clk,       // 25 MHz
    input  wire        d5m_xclk,      // 25 MHz
    input  wire        rstn,

    // HMI
    output wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7,
    output wire [17:0] LEDR,
    output wire [8:0]  LEDG,
    input  wire [3:0]  KEY,
    input  wire [17:0] SW,

    // LCD
    inout  wire [7:0]  LCD_DATA,
    output wire         LCD_EN, LCD_RS, LCD_RW, LCD_ON, LCD_BLON,

    // UART
    output wire         UART_TXD,
    input  wire         UART_RXD,

    // GPIO (UART app sur GPIO[35:34])
    inout  wire [35:0] GPIO,

    // I2C (bus général)
    output wire         I2C_SCLK,
    inout  wire         I2C_SDAT,

    // SD card
    output wire         SD_CLK,
    inout  wire         SD_CMD,
    inout  wire [3:0]   SD_DAT,

    // VGA
    output wire [7:0]  VGA_R, VGA_G, VGA_B,
    output wire         VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N,

    // SRAM (frame buffer)
    output wire [19:0] SRAM_ADDR,
    output wire         SRAM_CE_N, SRAM_OE_N, SRAM_WE_N, SRAM_LB_N, SRAM_UB_N,
    inout  wire [15:0]  SRAM_DQ,

    // SDRAM physique
    output wire [12:0] DRAM_ADDR,
    output wire [1:0]  DRAM_BA,
    output wire         DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N, DRAM_CKE,
    output wire [3:0]   DRAM_DQM,
    inout  wire [31:0]  DRAM_DQ,

    // USB CY7C67200
    inout  wire [15:0]  OTG_DATA,
    output wire [1:0]   OTG_ADDR,
    output wire          OTG_CS_N, OTG_RD_N, OTG_WE_N, OTG_RST_N,
    input  wire          OTG_INT,

    // Caméra D5M
    input  wire [11:0]  D5M_D,
    input  wire          D5M_FVAL, D5M_LVAL, D5M_PIXLCLK, D5M_STROBE,
    output wire          D5M_RESET_N, D5M_SCLK, D5M_TRIGGER,
    inout  wire          D5M_SDATA,

    // JTAG
    input  wire          JTAG_TCK, JTAG_TMS, JTAG_TDI, JTAG_TRST_N,
    output wire          JTAG_TDO,

    // Flash externe (Intel 28F128J3, 16 Mo)
    output wire [22:0] FL_ADDR,
    inout  wire [7:0]  FL_DQ,
    output wire         FL_CE_N, FL_OE_N, FL_WE_N, FL_RST_N, FL_WP_N,
    input  wire         FL_RY,

    // Debug LEDs (LEDR[17:10]) : sonde du chemin SDRAM en cas de blocage
    output wire [7:0]  dbg_leds,
    // Debug LEDs (LEDG[7:0]) : sonde pont SRAM + activité CPU
    output wire [7:0]  dbg_leds2
);

    //=======================================================
    //  REG/WIRE declarations internes
    //=======================================================

    // CPU bus
    wire        cpu_valid, cpu_ready;
    wire [31:0] cpu_addr, cpu_wdata, cpu_rdata;
    wire [3:0]  cpu_wstrb;
    wire [31:0] cpu_irq;

    // Bus arbiter
    wire        bus_req, bus_ready, cpu_gnt, dma_gnt;
    wire [31:0] bus_addr, bus_wdata, bus_rdata;
    wire [3:0]  bus_wstrb;
    wire        dma_bus_req, dma_bus_ready;
    wire [31:0] dma_bus_addr, dma_bus_wdata, dma_bus_rdata;
    wire [3:0]  dma_bus_wstrb;

    // Decoder selects
    wire sel_bram, sel_sdram, sel_gpio, sel_uart, sel_i2c_m, sel_i2c_s,
         sel_spi_m, sel_spi_s, sel_dma, sel_timer, sel_jtag_uart;
    wire sel_hmi, sel_lcd, sel_usb, sel_sd, sel_vga_dma, sel_irq, sel_bram_blk;
    wire sel_uart_sys, sel_cam, sel_cam_eng, sel_sram, sel_flash, sel_la;

    // BRAM
    wire [31:0] bram_rdata, bram_blk_rdata;
    wire [1:0]  dma_bram_sel;
    wire        dma_bram_req, dma_bram_we, dma_bram_ready;
    wire [12:0] dma_bram_addr;
    wire [31:0] dma_bram_wdata, dma_bram_rdata;

    // VGA/SRAM
    wire [18:0] vga_fb_addr;
    wire [15:0] vga_fb_data;
    wire        vga_fb_valid;
    wire        dma_sram_req, dma_sram_we, dma_sram_ready;
    wire [18:0] dma_sram_addr;
    wire [15:0] dma_sram_wdata;
    // SRAM accès CPU via pont 32 bits <-> 16 bits (2 accès sys par mot CPU)
    wire        cpu_sram_req, cpu_sram_we;
    wire [18:0] cpu_sram_addr;
    wire [15:0] cpu_sram_wdata;
    wire [31:0] sram_rdata;       // mot 32 bits assemblé {hi, lo}
    wire        sram_ready;       // pulse fin d'accès 32 bits (vers bus_ready)
    wire        sram_sys_ready;   // sortie brute de sram_interface (ack 16 bits)
    wire [15:0] sram_sys_rdata;   // donnée 16 bits brute de sram_interface
    reg  [2:0]  sram_br_st;       // 0=IDLE 1=LO 2=GAP 3=HI 4=DONE
    reg  [1:0]  sram_gap_cnt;     // durée du GAP (relâchement de sys_req)
    reg  [18:0] sram_br_base;
    reg         sram_br_we;
    reg  [15:0] sram_br_wlo, sram_br_whi;
    reg  [15:0] sram_br_rlo, sram_br_rhi;
    reg         sram_br_done;

    // Flash
    wire        flash_ready;
    wire [31:0] flash_rdata;

    // IRQ
    wire [31:0] irq_rdata;
    wire        irq_ready, uart_sys_rx_irq, sd_irq, dma_irq, cam_frame_irq;

    // JTAG
    wire [6:0]  dmi_addr;
    wire [31:0] dmi_wdata, dmi_rdata;
    wire [1:0]  dmi_op;
    wire        dmi_ready;

    // Periph rdata / ready
    wire [31:0] hmi_rdata, lcd_rdata, uart_sys_rdata, uart_app_rdata;
    wire [31:0] i2c_m_rdata, i2c_s_rdata, spi_m_rdata, spi_s_rdata;
    wire [31:0] dma_reg_rdata, vga_dma_rdata, sd_rdata, usb_rdata, cam_rdata;
    wire        hmi_ready, lcd_ready, uart_sys_ready, uart_app_ready;
    wire        i2c_m_ready, i2c_s_ready, spi_m_ready, spi_s_ready;
    wire        dma_reg_ready, sd_ready, usb_ready, cam_ready;

    // SDRAM
    wire        sdram_req, sdram_ready;
    wire [31:0] sdram_addr, sdram_wdata, sdram_rdata;
    wire [3:0]  sdram_wstrb;
    wire        sdram_ready_100;
    wire [31:0] sdram_rdata_100;

    // Caméra
    wire [15:0] cam_fb_data;
    wire        cam_fb_valid;
    wire [31:0] cam_fb_addr;
    wire        cam_frame_start, cam_frame_end;
    // Caméra → SDRAM (moteur dédié, double buffer)
    wire        cam_sdram_req, cam_sdram_ready;
    wire [31:0] cam_sdram_addr, cam_sdram_wdata;
    wire [3:0]  cam_sdram_wstrb;
    wire [31:0] cam_eng_rdata;
    wire        cam_eng_ready;
    wire [31:0] la_rdata;
    wire        la_ready;
    wire [15:0] la_bus;
    wire [1:0]  cam_buf_status;
    wire [4:0]  ccd_dbg;

    //=======================================================
    //  Instanciations
    //=======================================================

    // ---- PicoRV32 CPU ----
    picorv32 #(.ENABLE_MUL(1), .ENABLE_DIV(1), .ENABLE_IRQ(1),
               .PROGADDR_RESET(32'h0000_0000), .STACKADDR(32'h0000_7FF0)) u_cpu (
        .clk(clk_cpu), .resetn(rstn),
        .mem_valid(cpu_valid), .mem_instr(), .mem_ready(cpu_ready),
        .mem_addr(cpu_addr), .mem_wdata(cpu_wdata), .mem_wstrb(cpu_wstrb),
        .mem_rdata(cpu_rdata), .irq(cpu_irq), .eoi(), .pc()
    );

    // ---- Bus arbiter CPU/DMA ----
    bus_arbiter #(.PRIORITY_DMA(1)) u_arb (
        .clk(clk_cpu), .rstn(rstn),
        .cpu_req(cpu_valid), .cpu_addr(cpu_addr), .cpu_wdata(cpu_wdata), .cpu_wstrb(cpu_wstrb),
        .cpu_gnt(cpu_gnt), .cpu_ready(cpu_ready), .cpu_rdata(cpu_rdata),
        .dma_req(dma_bus_req), .dma_addr(dma_bus_addr), .dma_wdata(dma_bus_wdata),
        .dma_wstrb(dma_bus_wstrb), .dma_gnt(dma_gnt), .dma_ready(dma_bus_ready), .dma_rdata(dma_bus_rdata),
        .bus_req(bus_req), .bus_addr(bus_addr), .bus_wdata(bus_wdata),
        .bus_wstrb(bus_wstrb), .bus_ready(bus_ready), .bus_rdata(bus_rdata)
    );

    // ---- Address decoder ----
    addr_decoder u_dec (.addr(bus_addr),
        .sel_bram(sel_bram), .sel_sdram(sel_sdram), .sel_gpio(sel_gpio),
        .sel_uart(sel_uart), .sel_i2c_master(sel_i2c_m), .sel_i2c_slave(sel_i2c_s),
        .sel_spi_master(sel_spi_m), .sel_spi_slave(sel_spi_s), .sel_dma(sel_dma),
        .sel_timer(sel_timer), .sel_jtag_uart(sel_jtag_uart));
    assign sel_hmi     = (bus_addr >= 32'h2000_0000 && bus_addr < 32'h2000_0020);
    assign sel_lcd     = (bus_addr >= 32'h2000_0600 && bus_addr < 32'h2000_0610);
    assign sel_usb     = (bus_addr >= 32'h2000_0500 && bus_addr < 32'h2000_0510);
    assign sel_sd      = (bus_addr >= 32'h2000_0200 && bus_addr < 32'h2000_0220);
    assign sel_vga_dma = (bus_addr >= 32'h2000_00B0 && bus_addr < 32'h2000_00C0);
    assign sel_irq     = (bus_addr >= 32'h2000_0400 && bus_addr < 32'h2000_0490);
    assign sel_uart_sys= (bus_addr >= 32'h2000_0300 && bus_addr < 32'h2000_0310);
    assign sel_bram_blk= (bus_addr >= 32'h4000_0000 && bus_addr < 32'h4000_8000);
    assign sel_cam     = (bus_addr >= 32'h2000_0700 && bus_addr < 32'h2000_0800);
    assign sel_cam_eng = (bus_addr >= 32'h2000_0800 && bus_addr < 32'h2000_0900);
    assign sel_la      = (bus_addr >= 32'h2000_0900 && bus_addr < 32'h2000_0A00);
    assign sel_sram    = (bus_addr >= 32'h5000_0000 && bus_addr < 32'h5010_0000);  // SRAM 1 Mo
    assign sel_flash   = (bus_addr >= 32'h6000_0000 && bus_addr < 32'h6100_0000);  // Flash 16 Mo

    // ---- BRAM 32 KB ----
    bram_32k u_bram (.clk(clk_cpu), .we(bus_req && sel_bram && |bus_wstrb),
        .addr(bus_addr[16:2]), .wdata(bus_wdata), .wstrb(bus_wstrb), .rdata(bram_rdata));

    // ---- 4 blocs BRAM 8 KB ----
    bram_blocks u_bram_blocks (.clk(clk_cpu), .rstn(rstn),
        .cpu_sel(sel_bram_blk), .cpu_block(bus_addr[14:13]), .cpu_addr(bus_addr[12:2]),
        .cpu_wdata(bus_wdata), .cpu_wstrb(bus_wstrb), .cpu_we(bus_req && sel_bram_blk && |bus_wstrb),
        .cpu_rdata(bram_blk_rdata),
        .dma_sel(dma_bram_sel), .dma_req(dma_bram_req), .dma_addr(dma_bram_addr[10:0]),
        .dma_wdata(dma_bram_wdata), .dma_we(dma_bram_we),
        .dma_ready(dma_bram_ready), .dma_rdata(dma_bram_rdata));

    // ---- SDRAM controller (100 MHz) ----
    sdram_bus_if u_sdram_if (
        .clk_sys(clk_cpu), .rstn(rstn),
        .req(bus_req && sel_sdram), .addr(bus_addr), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .ready(sdram_ready), .rdata(sdram_rdata),
        // Port caméra dédié (prioritaire)
        .cam_req(cam_sdram_req), .cam_addr(cam_sdram_addr),
        .cam_wdata(cam_sdram_wdata), .cam_wstrb(cam_sdram_wstrb),
        .cam_ready(cam_sdram_ready),
        .sdram_clk(sdram_clk),
        .sdram_req(sdram_req), .sdram_addr(sdram_addr),
        .sdram_wdata(sdram_wdata), .sdram_wstrb(sdram_wstrb),
        .sdram_ready(sdram_ready_100), .sdram_rdata(sdram_rdata_100)
    );

    wire [3:0] sdram_dbg_state;
    wire       sdram_dbg_pending, sdram_dbg_active;
    sdram_controller #(.CLK_FREQ_HZ(100_000_000)) u_sdram_ctrl (
        .clk(sdram_clk), .rstn(rstn),
        .req(sdram_req), .addr(sdram_addr), .wdata(sdram_wdata),
        .wstrb(sdram_wstrb), .ready(sdram_ready_100), .rdata(sdram_rdata_100),
        .dbg_state(sdram_dbg_state), .dbg_req_pending(sdram_dbg_pending),
        .dbg_access_active(sdram_dbg_active),
        .DRAM_ADDR(DRAM_ADDR), .DRAM_BA(DRAM_BA),
        .DRAM_CAS_N(DRAM_CAS_N), .DRAM_RAS_N(DRAM_RAS_N),
        .DRAM_WE_N(DRAM_WE_N), .DRAM_CS_N(DRAM_CS_N),
        .DRAM_CKE(DRAM_CKE), .DRAM_DQM(DRAM_DQM),
        .DRAM_DQ(DRAM_DQ)
    );

    // ---- VGA + SRAM frame buffer ----
    vga_controller u_vga (.clk(vga_clk), .rstn(rstn),
        .fb_addr(vga_fb_addr), .fb_data(vga_fb_data), .fb_valid(vga_fb_valid),
        .vga_r(VGA_R), .vga_g(VGA_G), .vga_b(VGA_B),
        .vga_hs(VGA_HS), .vga_vs(VGA_VS), .vga_blank_n(VGA_BLANK_N), .vga_sync_n(VGA_SYNC_N));

    sram_interface u_sram (.clk_vga(vga_clk), .clk_sys(clk_cpu), .rstn(rstn),
        .vga_addr(vga_fb_addr), .vga_data(vga_fb_data), .vga_data_valid(vga_fb_valid),
        // Port sys muxé : CPU (sel_sram) prioritaire sur DMA VGA
        .sys_req(cpu_sram_req | dma_sram_req),
        .sys_addr(cpu_sram_req ? cpu_sram_addr : dma_sram_addr),
        .sys_wdata(cpu_sram_req ? cpu_sram_wdata : dma_sram_wdata),
        .sys_we(cpu_sram_req ? cpu_sram_we : dma_sram_we),
        .sys_ready(sram_sys_ready),
        .sys_rdata(sram_sys_rdata),
        .SRAM_ADDR(SRAM_ADDR), .SRAM_DQ(SRAM_DQ),
        .SRAM_CE_N(SRAM_CE_N), .SRAM_OE_N(SRAM_OE_N), .SRAM_WE_N(SRAM_WE_N),
        .SRAM_LB_N(SRAM_LB_N), .SRAM_UB_N(SRAM_UB_N));

    // Pont CPU 32 bits → SRAM 16 bits : un mot CPU = 2 mots SRAM (bus_addr[19:1] et +1).
    // FSM sur clk_cpu : IDLE → LO → HI → impulsion sram_ready (bus_ready pour sel_sram).
    assign cpu_sram_req   = (sram_br_st == 3'd1) || (sram_br_st == 3'd3);
    assign cpu_sram_addr  = (sram_br_st == 3'd3) ? (sram_br_base + 19'd1) : sram_br_base;
    assign cpu_sram_we    = sram_br_we;
    assign cpu_sram_wdata = (sram_br_st == 3'd3) ? sram_br_whi : sram_br_wlo;
    assign sram_rdata     = {sram_br_rhi, sram_br_rlo};
    assign sram_ready     = (sram_br_st == 3'd4);   // état DONE = 1 cycle
    assign dma_sram_ready = sram_sys_ready && (sram_br_st == 3'd0);

    always @(posedge clk_cpu or negedge rstn) begin
        if (!rstn) begin
            sram_br_st <= 3'd0; sram_gap_cnt <= 0; sram_br_base <= 0; sram_br_we <= 0;
            sram_br_wlo <= 0; sram_br_whi <= 0;
            sram_br_rlo <= 0; sram_br_rhi <= 0; sram_br_done <= 0;
        end else begin
            case (sram_br_st)
                3'd0: begin // IDLE : démarre sur nouvelle requête CPU SRAM
                    if (!bus_req) sram_br_done <= 0;
                    if (bus_req && sel_sram && !sram_br_done) begin
                        sram_br_base <= bus_addr[19:1];
                        sram_br_we   <= |bus_wstrb;
                        sram_br_wlo  <= bus_wdata[15:0];
                        sram_br_whi  <= bus_wdata[31:16];
                        sram_br_st   <= 3'd1;
                    end
                end
                3'd1: begin // accès mot bas (16 bits)
                    if (sram_sys_ready) begin
                        sram_br_rlo <= sram_sys_rdata;
                        sram_br_st  <= 3'd2;   // GAP : relâche sys_req 1 cycle
                    end
                end
                3'd2: begin // GAP : relâche sys_req 3 cycles (60 ns > période clk_vga 40 ns)
                    // pour garantir que sram_interface (échantillonnage 25 MHz) voit
                    // le front descendant puis le front montant du mot haut.
                    if (sram_gap_cnt == 2'd2) begin
                        sram_gap_cnt <= 0;
                        sram_br_st   <= 3'd3;
                    end else sram_gap_cnt <= sram_gap_cnt + 1;
                end
                3'd3: begin // accès mot haut (16 bits)
                    if (sram_sys_ready) begin
                        sram_br_rhi <= sram_sys_rdata;
                        sram_br_st  <= 3'd4;
                        sram_br_done <= 1;
                    end
                end
                3'd4: begin // DONE : impulsion bus_ready d'un cycle, retour IDLE
                    sram_br_st <= 3'd0;
                end
            endcase
        end
    end

    // ---- Flash externe 16 Mo (fallback boot) ----
    flash_reader u_flash (.clk(clk_cpu), .rstn(rstn),
        .req(bus_req && sel_flash), .addr(bus_addr),
        .ready(flash_ready), .rdata(flash_rdata),
        .FL_ADDR(FL_ADDR), .FL_DQ(FL_DQ),
        .FL_CE_N(FL_CE_N), .FL_OE_N(FL_OE_N), .FL_WE_N(FL_WE_N),
        .FL_RST_N(FL_RST_N), .FL_WP_N(FL_WP_N), .FL_RY(FL_RY));

    // ---- Caméra → SRAM (frame buffer VGA, CDC pixclk → clk_sys) ----
    // SUPPRIMÉ : la caméra écrit maintenant en SDRAM via cam_capture_engine

    // ---- DMA engine + DMA VGA ----
    dma_engine u_dma (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_dma), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(dma_reg_rdata), .reg_ready(dma_reg_ready),
        .bus_req(dma_bus_req), .bus_addr(dma_bus_addr), .bus_wdata(dma_bus_wdata),
        .bus_wstrb(dma_bus_wstrb), .bus_gnt(dma_gnt), .bus_ready(dma_bus_ready), .bus_rdata(dma_bus_rdata),
        .sd_req(), .sd_addr(), .sd_wdata(), .sd_we(), .sd_ready(1), .sd_rdata(0), .sd_len(),
        .bram_sel(dma_bram_sel), .bram_req(dma_bram_req), .bram_addr(dma_bram_addr),
        .bram_wdata(dma_bram_wdata), .bram_we(dma_bram_we),
        .bram_ready(dma_bram_ready), .bram_rdata(dma_bram_rdata), .irq(dma_irq));

    dma_sram_fill u_dma_vga (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_vga_dma), .reg_off(bus_addr[4:0]),
        .reg_wdata(bus_wdata), .reg_we(bus_req && |bus_wstrb), .reg_rdata(vga_dma_rdata), .reg_ready(),
        .sdram_req(), .sdram_addr(), .sdram_ready(1), .sdram_rdata(0),
        .sram_req(dma_sram_req), .sram_addr(dma_sram_addr), .sram_wdata(dma_sram_wdata),
        .sram_we(dma_sram_we), .sram_ready(dma_sram_ready), .irq());

    // ---- IRQ controller ----
    irq_controller u_irq (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_irq && bus_addr < 32'h2000_0490), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(irq_rdata), .reg_ready(irq_ready),
        .vga_vsync(VGA_VS), .uart_sys_rx(uart_sys_rx_irq), .dma_done(dma_irq),
        .sd_irq(sd_irq), .i2c_master_irq(), .i2c_slave_irq(), .spi_master_irq(),
        .spi_slave_irq(), .uart_app_rx(), .image_done(cam_frame_irq),
        .gpio_irq_in({KEY[3],KEY[2],KEY[1],KEY[0]}), .irq_out(cpu_irq));

    // ---- JTAG debug ----
    jtag_dtm u_dtm (.tck(JTAG_TCK), .trst_n(JTAG_TRST_N), .tms(JTAG_TMS),
        .tdi(JTAG_TDI), .tdo(JTAG_TDO),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready), .dmi_busy());
    riscv_debug_module u_dm (.clk(clk_cpu), .rstn(rstn),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready),
        .cpu_halt_req(), .cpu_halted(), .cpu_resume_req(), .cpu_reset_req(),
        .cpu_pc(), .sb_req(), .sb_addr(), .sb_wdata(), .sb_wstrb(), .sb_we(),
        .sb_ready(1), .sb_rdata(0));

    // ---- HMI ----
    hmi_periph u_hmi (.clk(clk_cpu), .rstn(rstn),
        .sel(sel_hmi), .addr(bus_addr[4:0]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(hmi_rdata), .ready(hmi_ready),
        .hex0(HEX0),.hex1(HEX1),.hex2(HEX2),.hex3(HEX3),
        .hex4(HEX4),.hex5(HEX5),.hex6(HEX6),.hex7(HEX7),
        .ledr(LEDR), .ledg(LEDG), .key(KEY), .sw(SW), .key_edge_irq());

    // ---- LCD ----
    lcd_hd44780 u_lcd (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_lcd), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(lcd_rdata), .reg_ready(lcd_ready),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON));

    // ---- UART sys + app ----
    uart_sys u_uart_sys (.clk(clk_cpu), .rstn(rstn),
        .sel(sel_uart_sys), .addr(bus_addr[3:2]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(uart_sys_rdata), .ready(uart_sys_ready),
        .txd(UART_TXD), .rxd(UART_RXD));
    uart_periph u_uart_app (.clk(clk_cpu), .rstn(rstn),
        .sel(sel_uart), .addr(bus_addr[3:2]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(uart_app_rdata), .ready(uart_app_ready),
        .txd(GPIO[35]), .rxd(GPIO[34]));

    // ---- I2C / SPI ----
    i2c_master u_i2c_m (.clk(clk_cpu), .rstn(rstn), .sel(sel_i2c_m), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_m_rdata), .ready(i2c_m_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    i2c_slave u_i2c_s (.clk(clk_cpu), .rstn(rstn), .sel(sel_i2c_s), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_s_rdata), .ready(i2c_s_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    spi_master u_spi_m (.clk(clk_cpu), .rstn(rstn), .sel(sel_spi_m), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_m_rdata), .ready(spi_m_ready), .sclk(), .mosi(), .miso(1'b0), .cs_n());
    spi_slave u_spi_s (.clk(clk_cpu), .rstn(rstn), .sel(sel_spi_s), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_s_rdata), .ready(spi_s_ready), .sclk(1'b0), .mosi(1'b0), .miso(), .cs_n(1'b1));

    // ---- SD card ----
    sd_boot_reader u_sd (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_sd), .reg_off(bus_addr[5:2]), .reg_wdata(bus_wdata),
        .reg_we(bus_req && |bus_wstrb), .reg_rdata(sd_rdata), .reg_ready(sd_ready),
        .sdram_req(), .sdram_addr(), .sdram_wdata(), .sdram_wstrb(), .sdram_ready(1),
        .SD_CLK(SD_CLK), .SD_CMD(SD_CMD), .SD_DAT0(SD_DAT[0]), .SD_DAT3(SD_DAT[3]));

    // ---- USB device CY7C67200 ----
    usb_device_cy7c67200 u_usb (.clk(clk_cpu), .rstn(rstn),
        .reg_sel(sel_usb), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(usb_rdata), .reg_ready(usb_ready), .usb_irq(),
        .OTG_DATA(OTG_DATA), .OTG_ADDR(OTG_ADDR), .OTG_CS_N(OTG_CS_N),
        .OTG_RD_N(OTG_RD_N), .OTG_WR_N(OTG_WE_N), .OTG_INT(OTG_INT), .OTG_RST_N(OTG_RST_N));

    // ---- Caméra D5M (OV5640) ----
    d5m_controller u_d5m (
        .clk_sys(clk_cpu), .rstn(rstn),
        .reg_sel(sel_cam), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb),
        .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(cam_rdata), .reg_ready(cam_ready),
        .frame_done_irq(),  // IRQ géré par cam_capture_engine
        .frame_start_out(cam_frame_start), .frame_end_out(cam_frame_end),
        .D5M_D(D5M_D), .D5M_FVAL(D5M_FVAL), .D5M_LVAL(D5M_LVAL),
        .D5M_PIXLCLK(D5M_PIXLCLK), .D5M_STROBE(D5M_STROBE),
        .D5M_RESET_N(D5M_RESET_N), .D5M_SCLK(D5M_SCLK),
        .D5M_SDATA(D5M_SDATA), .D5M_TRIGGER(D5M_TRIGGER),
        .D5M_XCLKIN(),  // déjà géré par le wrapper
        .d5m_xclk(d5m_xclk),
        .fb_data(cam_fb_data), .fb_valid(cam_fb_valid),
        .fb_addr(cam_fb_addr), .fb_ready(1'b1),
        .ccd_dbg(ccd_dbg)
    );

    // ---- Moteur de capture caméra → SDRAM double buffer ----
    cam_capture_engine u_cam_eng (
        .clk(clk_cpu), .rstn(rstn),
        .pix_clk(D5M_PIXLCLK),
        .pix_data(cam_fb_data), .pix_valid(cam_fb_valid),
        .frame_start(cam_frame_start), .frame_end(cam_frame_end),
        .ext_trig(KEY[1]),          // KEY[1] = trigger GPIO
        .sdram_req(cam_sdram_req), .sdram_addr(cam_sdram_addr),
        .sdram_wdata(cam_sdram_wdata), .sdram_wstrb(cam_sdram_wstrb),
        .sdram_ready(cam_sdram_ready), .sdram_rdata(32'h0),
        .reg_sel(sel_cam_eng),
        .reg_off(bus_addr[5:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(cam_eng_rdata), .reg_ready(cam_eng_ready),
        .frame_done_irq(cam_frame_irq),
        .buffer_status(cam_buf_status)
    );

    // ---- Analyseur logique 16 voies (la_config.v : choix des signaux) ----
    la_signals u_la_sig (
        .clk_sys(clk_cpu),
        .d5m_pixclk(D5M_PIXLCLK), .d5m_lval(D5M_LVAL), .d5m_fval(D5M_FVAL),
        .d5m_strobe(D5M_STROBE), .d5m_sclk(D5M_SCLK), .d5m_sdata(D5M_SDATA),
        .d5m_d(D5M_D),
        .cam_frame_start(cam_frame_start), .cam_frame_end(cam_frame_end),
        .cam_fb_valid(cam_fb_valid), .cam_sdram_req(cam_sdram_req),
        .key1(KEY[1]), .ccd_dbg(ccd_dbg),
        .la_bus(la_bus)
    );
    logic_analyzer #(.DEPTH(1024), .SAMPLE_DIV(`LA_SAMPLE_DIV), .DEFAULT_TRIG(`LA_TRIG_BIT)) u_la (
        .clk(clk_cpu), .rstn(rstn),
        .la_bus(la_bus),
        .reg_sel(sel_la), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(la_rdata), .reg_ready(la_ready)
    );

    // ---- Read mux ----
    reg [31:0] bus_rdata_mux;
    always @(*) begin
        case (1'b1)
            sel_bram:      bus_rdata_mux = bram_rdata;
            sel_bram_blk:  bus_rdata_mux = bram_blk_rdata;
            sel_sdram:     bus_rdata_mux = sdram_rdata;
            sel_sram:      bus_rdata_mux = sram_rdata;
            sel_flash:     bus_rdata_mux = flash_rdata;
            sel_hmi:       bus_rdata_mux = hmi_rdata;
            sel_lcd:       bus_rdata_mux = lcd_rdata;
            sel_uart:      bus_rdata_mux = uart_app_rdata;
            sel_uart_sys:  bus_rdata_mux = uart_sys_rdata;
            sel_i2c_m:     bus_rdata_mux = i2c_m_rdata;
            sel_i2c_s:     bus_rdata_mux = i2c_s_rdata;
            sel_spi_m:     bus_rdata_mux = spi_m_rdata;
            sel_spi_s:     bus_rdata_mux = spi_s_rdata;
            sel_dma:       bus_rdata_mux = dma_reg_rdata;
            sel_vga_dma:   bus_rdata_mux = vga_dma_rdata;
            sel_sd:        bus_rdata_mux = sd_rdata;
            sel_usb:       bus_rdata_mux = usb_rdata;
            sel_cam:       bus_rdata_mux = cam_rdata;
            sel_cam_eng:   bus_rdata_mux = cam_eng_rdata;
            sel_la:        bus_rdata_mux = la_rdata;
            sel_irq:       bus_rdata_mux = irq_rdata;
            default:       bus_rdata_mux = 32'h0;
        endcase
    end
    assign bus_rdata = bus_rdata_mux;
    // bus_ready: 1 pour les périphériques rapides (BRAM, registres),
    // sram_sys_ready pour la SRAM, sdram_ready pour la SDRAM, flash_ready pour la flash
    assign bus_ready = sel_sram  ? sram_ready :
                       sel_sdram ? sdram_ready    :
                       sel_flash ? flash_ready    : 1'b1;

    // Sondes debug sur LEDR[17:10] (OR avec les LEDs HMI) :
    // [17:14]=état FSM contrôleur SDRAM, [13]=req_pending, [12]=PC CPU (clignote si vivant),
    // [11]=ready contrôleur, [10]=requête CPU SDRAM (50 MHz)
    assign dbg_leds = {sdram_dbg_state, sdram_dbg_pending, cpu_valid,
                      sdram_ready_100, bus_req && sel_sdram};

    // Sondes debug sur LEDG[7:0] (OR avec les LEDs HMI) :
    // [7]=bus_req (toute requête bus en cours), [6]=requête CPU SRAM,
    // [5]=cpu_sram_req (pont), [4]=sram_br_st[2], [3]=sram_br_st[1], [2]=sram_br_st[0],
    // [1]=sram_ready (DONE), [0]=sram_sys_ready
    assign dbg_leds2 = {bus_req, bus_req && sel_sram, cpu_sram_req,
                       sram_br_st[2], sram_br_st[1], sram_br_st[0],
                       sram_ready, sram_sys_ready};

endmodule
`default_nettype wire
