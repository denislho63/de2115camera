// ============================================================================
//  de2_115_riscv_soc_top.v — FICHIER MAÎTRE : instancie TOUT le projet
//  SoC RISC-V complet sur Terasic DE2-115 (Cyclone IV E EP4CE115F29C7)
//
//  Instancie :
//    - PicoRV32 (RV32IM, 50 MHz)            [hw/ip/picorv32/picorv32.v]
//    - PLL (100 MHz SDRAM, 25 MHz VGA/D5M)  [à générer via ALTPLL]
//    - Bus arbiter CPU/DMA + décodeur       [hw/bus/]
//    - BRAM principale 32 KB + 4 blocs 8 KB [hw/bram/]
//    - SDRAM controller 100 MHz             [hw dma/sdram stub]
//    - SRAM interface (frame buffer VGA)    [hw/sram/]
//    - VGA controller 640x480@60             [hw/vga/]
//    - DMA engine (4 canaux chaînés)        [hw/dma/]
//    - DMA VGA fill (SDRAM→SRAM)            [hw/dma/]
//    - IRQ controller (32 IRQ + 4 timers)    [hw/irq/]
//    - JTAG debug (TAP+DTM+DM, RISC-V v0.13)[hw/jtag/]
//    - HMI (7-seg, LED, KEY, SW)            [hw/hmi/]
//    - UART sys 460800 + UART app 115200     [hw/periph/]
//    - I2C master + slave                   [hw/periph/]
//    - SPI master + slave                   [hw/periph/]
//    - SD card boot reader + SPI            [hw/sdcard/]
//    - LCD HD44780 16x2                      [hw/lcd/]
//    - USB device CY7C67200 (HPI)           [hw/usb/]
//    - Caméra D5M (GPIO)                    [hw/vga/ ou GPIO]
//
//  Broches : voir DE2_115_ALL_PINS.qsf (pinout exhaustif)
// ============================================================================
`default_nettype none

module de2_115_riscv_soc_top (
    // ---- CLOCK / RESET ----
    input  wire        CLOCK_50, CLOCK2_50, CLOCK3_50,
    input  wire [3:0]  KEY,
    input  wire [17:0] SW,

    // ---- HMI ----
    output wire [8:0]  LEDG,
    output wire [17:0] LEDR,
    output wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5, HEX6, HEX7,

    // ---- LCD ----
    inout  wire [7:0]  LCD_DATA,
    output wire        LCD_EN, LCD_RS, LCD_RW, LCD_ON, LCD_BLON,

    // ---- UART ----
    output wire        UART_TXD,
    input  wire        UART_RXD,

    // ---- PS/2 ----
    inout  wire        PS2_CLK, PS2_DAT, PS2_CLK2, PS2_DAT2,

    // ---- SD Card ----
    output wire        SD_CLK,
    inout  wire        SD_CMD,
    inout  wire [3:0]  SD_DAT,
    input  wire        SD_WP_N,

    // ---- VGA ----
    output wire [7:0]  VGA_R, VGA_G, VGA_B,
    output wire        VGA_HS, VGA_VS, VGA_CLK, VGA_BLANK_N, VGA_SYNC_N,

    // ---- Audio ----
    input  wire        AUD_ADCDAT,
    inout  wire        AUD_ADCLRCK, AUD_BCLK,
    output wire        AUD_DACDAT,
    inout  wire        AUD_DACLRCK,
    output wire        AUD_XCK,

    // ---- I2C ----
    output wire        I2C_SCLK,
    inout  wire        I2C_SDAT,
    output wire        EEP_I2C_SCLK,
    inout  wire        EEP_I2C_SDAT,

    // ---- Ethernet 0/1 ----
    output wire        ENET0_GTX_CLK, ENET1_GTX_CLK,
    input  wire        ENET0_INT_N, ENET1_INT_N,
    output wire        ENET0_MDC, ENET1_MDC,
    inout  wire        ENET0_MDIO, ENET1_MDIO,
    output wire        ENET0_RST_N, ENET1_RST_N,
    input  wire        ENET0_RX_CLK, ENET1_RX_CLK,
    input  wire        ENET0_RX_COL, ENET1_RX_COL,
    input  wire        ENET0_RX_CRS, ENET1_RX_CRS,
    input  wire [3:0]  ENET0_RX_DATA, ENET1_RX_DATA,
    input  wire        ENET0_RX_DV, ENET1_RX_DV,
    input  wire        ENET0_RX_ER, ENET1_RX_ER,
    input  wire        ENET0_TX_CLK, ENET1_TX_CLK,
    output wire [3:0]  ENET0_TX_DATA, ENET1_TX_DATA,
    output wire        ENET0_TX_EN, ENET1_TX_EN,
    output wire        ENET0_TX_ER, ENET1_TX_ER,
    input  wire        ENETCLK_25,

    // ---- TV Decoder ----
    input  wire        TD_CLK27,
    input  wire [7:0]  TD_DATA,
    input  wire        TD_HS, TD_VS,
    output wire        TD_RESET_N,

    // ---- USB OTG (CY7C67200) ----
    inout  wire [15:0] OTG_DATA,
    output wire [1:0]  OTG_ADDR,
    output wire        OTG_CS_N, OTG_RD_N, OTG_WR_N, OTG_RST_N,
    input  wire [1:0]  OTG_DREQ,
    output wire [1:0]  OTG_DACK_N,
    input  wire [1:0]  OTG_INT,
    inout  wire        OTG_FSPEED, OTG_LSPEED,

    // ---- IR ----
    input  wire        IRDA_RXD,

    // ---- SDRAM ----
    output wire [12:0] DRAM_ADDR,
    output wire [1:0]  DRAM_BA,
    output wire        DRAM_CAS_N, DRAM_CKE, DRAM_CLK, DRAM_CS_N,
    output wire        DRAM_RAS_N, DRAM_WE_N,
    output wire [3:0]  DRAM_DQM,
    inout  wire [31:0] DRAM_DQ,

    // ---- SRAM ----
    output wire [19:0] SRAM_ADDR,
    inout  wire [15:0] SRAM_DQ,
    output wire        SRAM_CE_N, SRAM_OE_N, SRAM_WE_N, SRAM_LB_N, SRAM_UB_N,

    // ---- Flash ----
    output wire [22:0] FL_ADDR,
    output wire        FL_CE_N, FL_OE_N, FL_WE_N, FL_RST_N, FL_WP_N,
    inout  wire [7:0]  FL_DQ,
    input  wire        FL_RY,

    // ---- GPIO / HSMC / EX_IO ----
    inout  wire [35:0] GPIO,
    input  wire        HSMC_CLKIN0, HSMC_CLKIN_P1, HSMC_CLKIN_P2,
    output wire        HSMC_CLKOUT0, HSMC_CLKOUT_P1, HSMC_CLKOUT_P2,
    inout  wire [3:0]  HSMC_D,
    input  wire [16:0] HSMC_RX_D_P,
    output wire [16:0] HSMC_TX_D_P,
    inout  wire [6:0]  EX_IO,

    // ---- Caméra D5M ----
    input  wire [11:0] D5M_D,
    input  wire        D5M_FVAL, D5M_LVAL, D5M_PIXLCLK, D5M_STROBE,
    output wire        D5M_RESET_N, D5M_SCLK, D5M_TRIGGER, D5M_XCLKIN,
    inout  wire        D5M_SDATA,

    // ---- JTAG (debug RISC-V) ----
    input  wire        JTAG_TCK, JTAG_TMS, JTAG_TDI,
    output wire        JTAG_TDO,
    input  wire        JTAG_TRST_N,

    // ---- SMA ----
    input  wire        SMA_CLKIN,
    output wire        SMA_CLKOUT
);

    // ==================================================================
    //  PLL — génère toutes les horloges
    // ==================================================================
    wire clk_cpu;          // 50 MHz
    wire sdram_clk;        // 100 MHz (contrôleur SDRAM)
    wire dram_clk_pin;     // 100 MHz -108° (pin DRAM_CLK)
    wire vga_clk;          // 25.175 MHz
    wire d5m_xclk;         // 25 MHz

    assign clk_cpu = CLOCK_50;

    soc_pll u_pll (
        .inclk0(CLOCK2_50),
        .c0(sdram_clk),
        .c1(dram_clk_pin),
        .c2(d5m_xclk),
        .c3(vga_clk)
    );
    assign DRAM_CLK   = dram_clk_pin;
    assign VGA_CLK    = vga_clk;
    assign D5M_XCLKIN = d5m_xclk;

    // ==================================================================
    //  Reset synchronisé
    // ==================================================================
    wire resetn;
    reset_sync u_rst (.clk(clk_cpu), .rst_n(KEY[0]), .rstn_o(resetn));

    // ==================================================================
    //  PicoRV32 CPU
    // ==================================================================
    wire        cpu_valid, cpu_ready;
    wire [31:0] cpu_addr, cpu_wdata, cpu_rdata;
    wire [3:0]  cpu_wstrb;
    wire [31:0] cpu_irq;

    picorv32 #(.ENABLE_MUL(1), .ENABLE_DIV(1), .ENABLE_IRQ(1),
               .PROGADDR_RESET(32'h0000_0000), .STACKADDR(32'h11FF_FFF0)) u_cpu (
        .clk(clk_cpu), .resetn(resetn),
        .mem_valid(cpu_valid), .mem_instr(), .mem_ready(cpu_ready),
        .mem_addr(cpu_addr), .mem_wdata(cpu_wdata), .mem_wstrb(cpu_wstrb),
        .mem_rdata(cpu_rdata), .irq(cpu_irq), .eoi(), .pc()
    );

    // ==================================================================
    //  Bus arbiter (CPU vs DMA) + address decoder
    // ==================================================================
    wire        bus_req;
    wire [31:0] bus_addr, bus_wdata, bus_rdata;
    wire [3:0]  bus_wstrb;
    wire        bus_ready, cpu_gnt, dma_gnt;

    wire        dma_bus_req, dma_bus_ready;
    wire [31:0] dma_bus_addr, dma_bus_wdata, dma_bus_rdata;
    wire [3:0]  dma_bus_wstrb;

    bus_arbiter #(.PRIORITY_DMA(1)) u_arb (
        .clk(clk_cpu), .rstn(resetn),
        .cpu_req(cpu_valid), .cpu_addr(cpu_addr), .cpu_wdata(cpu_wdata),
        .cpu_wstrb(cpu_wstrb), .cpu_gnt(cpu_gnt), .cpu_ready(cpu_ready),
        .cpu_rdata(cpu_rdata),
        .dma_req(dma_bus_req), .dma_addr(dma_bus_addr), .dma_wdata(dma_bus_wdata),
        .dma_wstrb(dma_bus_wstrb), .dma_gnt(dma_gnt), .dma_ready(dma_bus_ready),
        .dma_rdata(dma_bus_rdata),
        .bus_req(bus_req), .bus_addr(bus_addr), .bus_wdata(bus_wdata),
        .bus_wstrb(bus_wstrb), .bus_ready(bus_ready), .bus_rdata(bus_rdata)
    );

    wire sel_bram, sel_sdram, sel_gpio, sel_uart, sel_i2c_m, sel_i2c_s,
         sel_spi_m, sel_spi_s, sel_dma, sel_timer, sel_jtag_uart;
    wire sel_hmi, sel_lcd, sel_usb, sel_sd, sel_vga_dma, sel_irq;
    addr_decoder u_dec (.addr(bus_addr),
        .sel_bram(sel_bram), .sel_sdram(sel_sdram), .sel_gpio(sel_gpio),
        .sel_uart(sel_uart), .sel_i2c_master(sel_i2c_m), .sel_i2c_slave(sel_i2c_s),
        .sel_spi_master(sel_spi_m), .sel_spi_slave(sel_spi_s), .sel_dma(sel_dma),
        .sel_timer(sel_timer), .sel_jtag_uart(sel_jtag_uart)
    );
    // Extensions de décodeur pour les nouveaux périphériques
    assign sel_hmi      = (bus_addr >= 32'h2000_0000 && bus_addr < 32'h2000_0010);
    assign sel_lcd      = (bus_addr >= 32'h2000_0600 && bus_addr < 32'h2000_0610);
    assign sel_usb      = (bus_addr >= 32'h2000_0500 && bus_addr < 32'h2000_0510);
    assign sel_sd       = (bus_addr >= 32'h2000_0200 && bus_addr < 32'h2000_0220);
    assign sel_vga_dma  = (bus_addr >= 32'h2000_00B0 && bus_addr < 32'h2000_00C0);
    assign sel_irq      = (bus_addr >= 32'h2000_0400 && bus_addr < 32'h2000_0490);
    assign sel_bram_blk = (bus_addr >= 32'h4000_0000 && bus_addr < 32'h4000_8000);

    // ==================================================================
    //  BRAM principale (32 KB) + 4 blocs BRAM (8 KB chacun)
    // ==================================================================
    wire [31:0] bram_rdata;
    bram_32k u_bram (.clk(clk_cpu),
        .we(bus_req && sel_bram && |bus_wstrb),
        .addr(bus_addr[16:2]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .rdata(bram_rdata));

    wire [31:0] bram_blk_rdata;
    bram_blocks u_bram_blocks (
        .clk(clk_cpu), .rstn(resetn),
        .cpu_sel(sel_bram_blk), .cpu_block(bus_addr[14:13]),
        .cpu_addr(bus_addr[12:2]), .cpu_wdata(bus_wdata), .cpu_wstrb(bus_wstrb),
        .cpu_we(bus_req && sel_bram_blk && |bus_wstrb), .cpu_rdata(bram_blk_rdata),
        .dma_sel(dma_bram_sel), .dma_req(dma_bram_req), .dma_addr(dma_bram_addr),
        .dma_wdata(dma_bram_wdata), .dma_we(dma_bram_we),
        .dma_ready(dma_bram_ready), .dma_rdata(dma_bram_rdata)
    );
    wire [1:0] dma_bram_sel; wire dma_bram_req, dma_bram_we, dma_bram_ready;
    wire [12:0] dma_bram_addr; wire [31:0] dma_bram_wdata, dma_bram_rdata;

    // ==================================================================
    //  SDRAM (stub — remplacer par sdram_phy.v réel)
    // ==================================================================
    wire [31:0] sdram_rdata = 32'h0;
    assign DRAM_ADDR=0; assign DRAM_BA=0; assign DRAM_CS_N=1; assign DRAM_CKE=0;
    assign DRAM_RAS_N=1; assign DRAM_CAS_N=1; assign DRAM_WE_N=1; assign DRAM_DQM=4'hF;

    // ==================================================================
    //  SRAM (frame buffer VGA) + VGA controller
    // ==================================================================
    wire [18:0] vga_fb_addr; wire [15:0] vga_fb_data; wire vga_fb_valid;
    wire dma_sram_req, dma_sram_we, dma_sram_ready;
    wire [18:0] dma_sram_addr; wire [15:0] dma_sram_wdata;

    vga_controller u_vga (
        .clk(vga_clk), .rstn(resetn),
        .fb_addr(vga_fb_addr), .fb_data(vga_fb_data), .fb_valid(vga_fb_valid),
        .vga_r(VGA_R), .vga_g(VGA_G), .vga_b(VGA_B),
        .vga_hs(VGA_HS), .vga_vs(VGA_VS), .vga_blank_n(VGA_BLANK_N), .vga_sync_n(VGA_SYNC_N)
    );

    sram_interface u_sram (
        .clk_vga(vga_clk), .clk_sys(clk_cpu), .rstn(resetn),
        .vga_addr(vga_fb_addr), .vga_data(vga_fb_data), .vga_data_valid(vga_fb_valid),
        .sys_req(dma_sram_req), .sys_addr(dma_sram_addr), .sys_wdata(dma_sram_wdata),
        .sys_we(dma_sram_we), .sys_ready(dma_sram_ready), .sys_rdata(),
        .SRAM_ADDR(SRAM_ADDR), .SRAM_DQ(SRAM_DQ),
        .SRAM_CE_N(SRAM_CE_N), .SRAM_OE_N(SRAM_OE_N), .SRAM_WE_N(SRAM_WE_N),
        .SRAM_LB_N(SRAM_LB_N), .SRAM_UB_N(SRAM_UB_N)
    );

    // ==================================================================
    //  DMA engine + DMA VGA fill
    // ==================================================================
    wire dma_irq;
    dma_engine u_dma (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_dma), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(dma_reg_rdata), .reg_ready(dma_reg_ready),
        .bus_req(dma_bus_req), .bus_addr(dma_bus_addr), .bus_wdata(dma_bus_wdata),
        .bus_wstrb(dma_bus_wstrb), .bus_gnt(dma_gnt), .bus_ready(dma_bus_ready),
        .bus_rdata(dma_bus_rdata),
        .sd_req(), .sd_addr(), .sd_wdata(), .sd_we(), .sd_ready(1), .sd_rdata(0), .sd_len(),
        .bram_sel(dma_bram_sel), .bram_req(dma_bram_req), .bram_addr(dma_bram_addr),
        .bram_wdata(dma_bram_wdata), .bram_we(dma_bram_we),
        .bram_ready(dma_bram_ready), .bram_rdata(dma_bram_rdata),
        .irq(dma_irq)
    );
    wire [31:0] dma_reg_rdata; wire dma_reg_ready;

    dma_sram_fill u_dma_vga (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_vga_dma), .reg_off(bus_addr[3:0]),
        .reg_wdata(bus_wdata), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(vga_dma_rdata), .reg_ready(),
        .sdram_req(), .sdram_addr(), .sdram_ready(1), .sdram_rdata(0),
        .sram_req(dma_sram_req), .sram_addr(dma_sram_addr),
        .sram_wdata(dma_sram_wdata), .sram_we(dma_sram_we),
        .sram_ready(dma_sram_ready), .irq()
    );
    wire [31:0] vga_dma_rdata;

    // ==================================================================
    //  IRQ controller (32 lignes)
    // ==================================================================
    irq_controller u_irq (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_irq && bus_addr < 32'h2000_0490),
        .reg_off(bus_addr[7:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(irq_rdata), .reg_ready(irq_ready),
        .vga_vsync(VGA_VS), .uart_sys_rx(uart_sys_rx_irq),
        .dma_done(dma_irq), .sd_irq(sd_irq), .i2c_master_irq(), .i2c_slave_irq(),
        .spi_master_irq(), .spi_slave_irq(), .uart_app_rx(), .image_done(),
        .gpio_irq_in({KEY[3],KEY[2],KEY[1],KEY[0]}),
        .irq_out(cpu_irq)
    );
    wire [31:0] irq_rdata; wire irq_ready;
    wire uart_sys_rx_irq, sd_irq;

    // ==================================================================
    //  JTAG debug (TAP + DTM + DM)
    // ==================================================================
    wire [6:0] dmi_addr; wire [31:0] dmi_wdata, dmi_rdata; wire [1:0] dmi_op;
    wire dmi_ready, cpu_halt_req, cpu_halted, cpu_resume_req, cpu_reset_req;
    jtag_dtm u_dtm (.tck(JTAG_TCK), .trst_n(JTAG_TRST_N),
        .tms(JTAG_TMS), .tdi(JTAG_TDI), .tdo(JTAG_TDO),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready), .dmi_busy()
    );
    riscv_debug_module u_dm (.clk(clk_cpu), .rstn(resetn),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready),
        .cpu_halt_req(cpu_halt_req), .cpu_halted(cpu_halted),
        .cpu_resume_req(cpu_resume_req), .cpu_reset_req(cpu_reset_req),
        .cpu_pc(), .sb_req(), .sb_addr(), .sb_wdata(), .sb_wstrb(), .sb_we(),
        .sb_ready(1), .sb_rdata(0)
    );

    // ==================================================================
    //  HMI (7-seg, LEDs, KEY, SW)
    // ==================================================================
    hmi_periph u_hmi (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_hmi), .addr(bus_addr[4:0]), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(hmi_rdata), .ready(hmi_ready),
        .hex0(HEX0),.hex1(HEX1),.hex2(HEX2),.hex3(HEX3),
        .hex4(HEX4),.hex5(HEX5),.hex6(HEX6),.hex7(HEX7),
        .ledr(LEDR), .ledg(LEDG), .key(KEY), .sw(SW), .key_edge_irq()
    );
    wire [31:0] hmi_rdata; wire hmi_ready;

    // ==================================================================
    //  LCD HD44780
    // ==================================================================
    lcd_hd44780 u_lcd (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_lcd), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(lcd_rdata), .reg_ready(lcd_ready),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON)
    );
    wire [31:0] lcd_rdata; wire lcd_ready;

    // ==================================================================
    //  UART système (460800) + UART app (115200)
    // ==================================================================
    uart_sys u_uart_sys (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_uart && bus_addr[7:4]==4'h3), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(uart_sys_rdata), .ready(uart_sys_ready),
        .txd(UART_TXD), .rxd(UART_RXD)
    );
    wire [31:0] uart_sys_rdata; wire uart_sys_ready;

    uart_periph u_uart_app (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_uart && bus_addr[7:4]==4'h1), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(uart_app_rdata), .ready(uart_app_ready),
        .txd(), .rxd(UART_RXD)
    );
    wire [31:0] uart_app_rdata; wire uart_app_ready;

    // ==================================================================
    //  I2C master/slave, SPI master/slave
    // ==================================================================
    i2c_master u_i2c_m (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_i2c_m), .addr(bus_addr[3:2]), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_m_rdata), .ready(i2c_m_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    wire [31:0] i2c_m_rdata; wire i2c_m_ready;

    i2c_slave u_i2c_s (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_i2c_s), .addr(bus_addr[3:2]), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_s_rdata), .ready(i2c_s_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    wire [31:0] i2c_s_rdata; wire i2c_s_ready;

    spi_master u_spi_m (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_spi_m), .addr(bus_addr[3:2]), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_m_rdata), .ready(spi_m_ready),
        .sclk(), .mosi(), .miso(1'b0), .cs_n());
    wire [31:0] spi_m_rdata; wire spi_m_ready;

    spi_slave u_spi_s (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_spi_s), .addr(bus_addr[3:2]), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_s_rdata), .ready(spi_s_ready),
        .sclk(1'b0), .mosi(1'b0), .miso(), .cs_n(1'b1));
    wire [31:0] spi_s_rdata; wire spi_s_ready;

    // ==================================================================
    //  SD card boot reader
    // ==================================================================
    sd_boot_reader u_sd (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_sd), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_we(bus_req && |bus_wstrb), .reg_rdata(sd_rdata), .reg_ready(sd_ready),
        .sdram_req(), .sdram_addr(), .sdram_wdata(), .sdram_wstrb(),
        .sdram_ready(1),
        .SD_CLK(SD_CLK), .SD_CMD(SD_CMD), .SD_DAT0(SD_DAT[0]), .SD_DAT3(SD_DAT[3])
    );
    wire [31:0] sd_rdata; wire sd_ready;

    // ==================================================================
    //  USB device CY7C67200
    // ==================================================================
    usb_device_cy7c67200 u_usb (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_usb), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(usb_rdata), .reg_ready(usb_ready), .usb_irq(),
        .OTG_DATA(OTG_DATA), .OTG_ADDR(OTG_ADDR), .OTG_CS_N(OTG_CS_N),
        .OTG_RD_N(OTG_RD_N), .OTG_WR_N(OTG_WR_N), .OTG_INT(OTG_INT[0]),
        .OTG_RST_N(OTG_RST_N)
    );
    wire [31:0] usb_rdata; wire usb_ready;

    // ==================================================================
    //  Caméra D5M (stubs — connecter CCD_Capture/RAW2RGB du projet caméra)
    // ==================================================================
    assign D5M_TRIGGER = 1'b1;
    assign D5M_RESET_N = resetn;
    assign D5M_SCLK = 1'b0;
    assign D5M_SDATA = 1'bz;

    // ==================================================================
    //  Ethernet / TV / IR / Flash / GPIO / HSMC : pass-through stubs
    // ==================================================================
    assign ENET0_GTX_CLK = ENET0_INT_N; assign ENET1_GTX_CLK = ENET1_INT_N;
    assign ENET0_MDC = ENET0_RX_COL; assign ENET1_MDC = ENET1_RX_COL;
    assign ENET0_RST_N = ENET0_RX_CRS; assign ENET1_RST_N = ENET1_RX_CRS;
    assign ENET0_TX_DATA = ENET0_RX_DATA; assign ENET1_TX_DATA = ENET1_RX_DATA;
    assign ENET0_TX_EN = ENET0_RX_DV; assign ENET1_TX_EN = ENET1_RX_DV;
    assign ENET0_TX_ER = ENET0_TX_CLK; assign ENET1_TX_ER = ENET1_TX_CLK;
    assign TD_RESET_N = TD_VS;
    assign FL_RST_N = resetn; assign FL_WP_N = 1'b1;
    assign HSMC_TX_D_P = HSMC_RX_D_P;
    assign HSMC_CLKOUT_P1 = HSMC_CLKIN_P1; assign HSMC_CLKOUT_P2 = HSMC_CLKIN_P2;
    assign HSMC_CLKOUT0 = HSMC_CLKIN0;
    assign SMA_CLKOUT = SMA_CLKIN;
    assign PS2_CLK = 1'bz; assign PS2_DAT = 1'bz;
    assign PS2_CLK2 = 1'bz; assign PS2_DAT2 = 1'bz;
    assign AUD_XCK = 0; assign AUD_DACDAT = 0;
    assign EEP_I2C_SCLK = 0;
    assign VGA_BLANK_N = 1'b1; assign VGA_SYNC_N = 1'b0;

    // ==================================================================
    //  Read mux final
    // ==================================================================
    reg [31:0] bus_rdata_mux;
    always @(*) begin
        case (1'b1)
            sel_bram:      bus_rdata_mux = bram_rdata;
            sel_bram_blk:  bus_rdata_mux = bram_blk_rdata;
            sel_sdram:     bus_rdata_mux = sdram_rdata;
            sel_hmi:       bus_rdata_mux = hmi_rdata;
            sel_lcd:       bus_rdata_mux = lcd_rdata;
            sel_uart:      bus_rdata_mux = uart_sys_rdata | uart_app_rdata;
            sel_i2c_m:     bus_rdata_mux = i2c_m_rdata;
            sel_i2c_s:     bus_rdata_mux = i2c_s_rdata;
            sel_spi_m:     bus_rdata_mux = spi_m_rdata;
            sel_spi_s:     bus_rdata_mux = spi_s_rdata;
            sel_dma:       bus_rdata_mux = dma_reg_rdata;
            sel_vga_dma:   bus_rdata_mux = vga_dma_rdata;
            sel_sd:        bus_rdata_mux = sd_rdata;
            sel_usb:       bus_rdata_mux = usb_rdata;
            sel_irq:       bus_rdata_mux = irq_rdata;
            default:       bus_rdata_mux = 32'h0;
        endcase
    end
    assign bus_rdata = bus_rdata_mux;
    assign bus_ready = 1'b1;

endmodule

// ============================================================================
//  Sous-modules auxiliaires
// ============================================================================
module reset_sync(input wire clk, input wire rst_n, output reg rstn_o);
    reg [3:0] s = 0;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) begin s <= 0; rstn_o <= 0; end
        else begin s <= {s[2:0], 1'b1}; rstn_o <= s[3]; end
endmodule

module bram_32k(input wire clk, we, input wire [14:0] addr,
    input wire [31:0] wdata, input wire [3:0] wstrb, output reg [31:0] rdata);
    reg [31:0] mem [0:8191];
    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) mem[addr][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[addr][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[addr][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[addr][31:24] <= wdata[31:24];
        end
        rdata <= mem[addr];
    end
endmodule

// PLL stub — remplacer par ALTPLL (MegaWizard) :
//   c0=100MHz, c1=100MHz(-108°), c2=25MHz, c3=25.175MHz
module soc_pll(input wire inclk0, output wire c0, c1, c2, c3);
    assign c0 = inclk0; assign c1 = inclk0; assign c2 = inclk0; assign c3 = inclk0;
endmodule

`default_nettype wire
