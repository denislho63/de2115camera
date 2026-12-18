// ============================================================================
//  DE2115camera.v — FICHIER MAÎTRE FINAL
//  Généré par Terasic System Builder (ports officiels DE2-115)
//  + ports GPIO/HSMC/D5M/JTAG ajoutés
//  + SoC RISC-V PicoRV32 complet inséré (depuis de2_115_riscv_soc_top.v)
//
//  Ce fichier est le top-level du projet Quartus pour la DE2-115.
//  Pinout : voir DE2_115_ALL_PINS.qsf (généré par tools/merge_pins.py)
// ============================================================================

module DE2115camera(

	//////////// CLOCK //////////
	input 		          		CLOCK_50,
	input 		          		CLOCK2_50,
	input 		          		CLOCK3_50,

	//////////// Sma //////////
	input 		          		SMA_CLKIN,
	output		          		SMA_CLKOUT,

	//////////// LED //////////
	output		     [8:0]		LEDG,
	output		    [17:0]		LEDR,

	//////////// KEY //////////
	input 		     [3:0]		KEY,

	//////////// EX_IO //////////
	inout 		     [6:0]		EX_IO,

	//////////// SW //////////
	input 		    [17:0]		SW,

	//////////// SEG7 //////////
	output		     [6:0]		HEX0,
	output		     [6:0]		HEX1,
	output		     [6:0]		HEX2,
	output		     [6:0]		HEX3,
	output		     [6:0]		HEX4,
	output		     [6:0]		HEX5,
	output		     [6:0]		HEX6,
	output		     [6:0]		HEX7,

	//////////// LCD //////////
	output		          		LCD_BLON,
	inout 		     [7:0]		LCD_DATA,
	output		          		LCD_EN,
	output		          		LCD_ON,
	output		          		LCD_RS,
	output		          		LCD_RW,

	//////////// RS232 //////////
	input 		          		UART_CTS,
	output		          		UART_RTS,
	input 		          		UART_RXD,
	output		          		UART_TXD,

	//////////// PS2 for Keyboard and Mouse //////////
	inout 		          		PS2_CLK,
	inout 		          		PS2_CLK2,
	inout 		          		PS2_DAT,
	inout 		          		PS2_DAT2,

	//////////// SDCARD //////////
	output		          		SD_CLK,
	inout 		          		SD_CMD,
	inout 		     [3:0]		SD_DAT,
	input 		          		SD_WP_N,

	//////////// VGA //////////
	output		     [7:0]		VGA_B,
	output		          		VGA_BLANK_N,
	output		          		VGA_CLK,
	output		     [7:0]		VGA_G,
	output		          		VGA_HS,
	output		     [7:0]		VGA_R,
	output		          		VGA_SYNC_N,
	output		          		VGA_VS,

	//////////// Audio //////////
	input 		          		AUD_ADCDAT,
	inout 		          		AUD_ADCLRCK,
	inout 		          		AUD_BCLK,
	output		          		AUD_DACDAT,
	inout 		          		AUD_DACLRCK,
	output		          		AUD_XCK,

	//////////// I2C for EEPROM //////////
	output		          		EEP_I2C_SCLK,
	inout 		          		EEP_I2C_SDAT,

	//////////// I2C for Audio Tv-Decoder  //////////
	output		          		I2C_SCLK,
	inout 		          		I2C_SDAT,

	//////////// Ethernet 0 //////////
	output		          		ENET0_GTX_CLK,
	input 		          		ENET0_INT_N,
	input 		          		ENET0_LINK100,
	output		          		ENET0_MDC,
	inout 		          		ENET0_MDIO,
	output		          		ENET0_RST_N,
	input 		          		ENET0_RX_CLK,
	input 		          		ENET0_RX_COL,
	input 		          		ENET0_RX_CRS,
	input 		     [3:0]		ENET0_RX_DATA,
	input 		          		ENET0_RX_DV,
	input 		          		ENET0_RX_ER,
	input 		          		ENET0_TX_CLK,
	output		     [3:0]		ENET0_TX_DATA,
	output		          		ENET0_TX_EN,
	output		          		ENET0_TX_ER,
	input 		          		ENETCLK_25,

	//////////// Ethernet 1 //////////
	output		          		ENET1_GTX_CLK,
	input 		          		ENET1_INT_N,
	input 		          		ENET1_LINK100,
	output		          		ENET1_MDC,
	inout 		          		ENET1_MDIO,
	output		          		ENET1_RST_N,
	input 		          		ENET1_RX_CLK,
	input 		          		ENET1_RX_COL,
	input 		          		ENET1_RX_CRS,
	input 		     [3:0]		ENET1_RX_DATA,
	input 		          		ENET1_RX_DV,
	input 		          		ENET1_RX_ER,
	input 		          		ENET1_TX_CLK,
	output		     [3:0]		ENET1_TX_DATA,
	output		          		ENET1_TX_EN,
	output		          		ENET1_TX_ER,

	//////////// TV Decoder //////////
	input 		          		TD_CLK27,
	input 		     [7:0]		TD_DATA,
	input 		          		TD_HS,
	output		          		TD_RESET_N,
	input 		          		TD_VS,

	//////////// USB 2.0 OTG (Cypress CY7C67200) //////////
	output		     [1:0]		OTG_ADDR,
	output		          		OTG_CS_N,
	inout 		    [15:0]		OTG_DATA,
	input 		          		OTG_INT,
	output		          		OTG_RD_N,
	output		          		OTG_RST_N,
	output		          		OTG_WE_N,

	//////////// IR Receiver //////////
	input 		          		IRDA_RXD,

	//////////// SDRAM //////////
	output		    [12:0]		DRAM_ADDR,
	output		     [1:0]		DRAM_BA,
	output		          		DRAM_CAS_N,
	output		          		DRAM_CKE,
	output		          		DRAM_CLK,
	output		          		DRAM_CS_N,
	inout 		    [31:0]		DRAM_DQ,
	output		     [3:0]		DRAM_DQM,
	output		          		DRAM_RAS_N,
	output		          		DRAM_WE_N,

	//////////// SRAM //////////
	output		    [19:0]		SRAM_ADDR,
	output		          		SRAM_CE_N,
	inout 		    [15:0]		SRAM_DQ,
	output		          		SRAM_LB_N,
	output		          		SRAM_OE_N,
	output		          		SRAM_UB_N,
	output		          		SRAM_WE_N,

	//////////// Flash //////////
	output		    [22:0]		FL_ADDR,
	output		          		FL_CE_N,
	inout 		     [7:0]		FL_DQ,
	output		          		FL_OE_N,
	output		          		FL_RST_N,
	input 		          		FL_RY,
	output		          		FL_WE_N,
	output		          		FL_WP_N,

	//////////// GPIO (connecteur GPIO_0, inclut D5M camera sur DE2-115) //////////
	inout		    [35:0]		GPIO,

	//////////// HSMC (LVDS) //////////
	input		          		HSMC_CLKIN0,
	input		          		HSMC_CLKIN_P1,
	input		          		HSMC_CLKIN_P2,
	output		          		HSMC_CLKOUT0,
	output		          		HSMC_CLKOUT_P1,
	output		          		HSMC_CLKOUT_P2,
	inout		    [3:0]		HSMC_D,
	input		     [16:0]		HSMC_RX_D_P,
	output	     [16:0]		HSMC_TX_D_P,

	//////////// D5M - 5M Pixel Camera (connecté via GPIO) //////////
	input		    [11:0]		D5M_D,
	input		          		D5M_FVAL,
	input		          		D5M_LVAL,
	input		          		D5M_PIXLCLK,
	output		          		D5M_RESET_N,
	output		          		D5M_SCLK,
	inout		          		D5M_SDATA,
	input		          		D5M_STROBE,
	output		          		D5M_TRIGGER,
	output		          		D5M_XCLKIN,

	//////////// JTAG (debug RISC-V) //////////
	input		          		JTAG_TCK,
	input		          		JTAG_TMS,
	input		          		JTAG_TDI,
	output		          		JTAG_TDO,
	input		          		JTAG_TRST_N
);

//=======================================================
//  REG/WIRE declarations
//=======================================================

    // PLL
    wire clk_cpu, sdram_clk, dram_clk_pin, vga_clk, d5m_xclk;
    wire resetn;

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
    wire sel_uart_sys;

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

    // IRQ
    wire [31:0] irq_rdata;
    wire        irq_ready, uart_sys_rx_irq, sd_irq, dma_irq;

    // JTAG
    wire [6:0]  dmi_addr;
    wire [31:0] dmi_wdata, dmi_rdata;
    wire [1:0]  dmi_op;
    wire        dmi_ready, cpu_halt_req, cpu_halted, cpu_resume_req, cpu_reset_req;

    // Periph rdata
    wire [31:0] hmi_rdata, lcd_rdata, uart_sys_rdata, uart_app_rdata;
    wire [31:0] i2c_m_rdata, i2c_s_rdata, spi_m_rdata, spi_s_rdata;
    wire [31:0] dma_reg_rdata, vga_dma_rdata, sd_rdata, usb_rdata, cam_rdata;
    wire        hmi_ready, lcd_ready, uart_sys_ready, uart_app_ready;
    wire        i2c_m_ready, i2c_s_ready, spi_m_ready, spi_s_ready;
    wire        dma_reg_ready, sd_ready, usb_ready, cam_ready;

    // SDRAM 100 MHz retour
    wire        sdram_ready_100;
    wire [31:0] sdram_rdata_100;

    // Caméra D5M
    wire        cam_frame_irq;
    wire [15:0] cam_fb_data;
    wire        cam_fb_valid;
    wire [31:0] cam_fb_addr;
    wire        sel_cam;

//=======================================================
//  Structural coding — SoC RISC-V complet
//=======================================================

    // ---- PLL ----
    assign clk_cpu = CLOCK_50;
    soc_pll u_pll (.inclk0(CLOCK2_50), .c0(sdram_clk), .c1(dram_clk_pin),
                   .c2(d5m_xclk), .c3(vga_clk));
    assign DRAM_CLK   = dram_clk_pin;
    assign VGA_CLK    = vga_clk;
    assign D5M_XCLKIN = d5m_xclk;

    // ---- Reset ----
    reset_sync u_rst (.clk(clk_cpu), .rst_n(KEY[0]), .rstn_o(resetn));

    // ---- PicoRV32 CPU ----
    picorv32 #(.ENABLE_MUL(1), .ENABLE_DIV(1), .ENABLE_IRQ(1),
               .PROGADDR_RESET(32'h0000_0000), .STACKADDR(32'h11FF_FFF0)) u_cpu (
        .clk(clk_cpu), .resetn(resetn),
        .mem_valid(cpu_valid), .mem_instr(), .mem_ready(cpu_ready),
        .mem_addr(cpu_addr), .mem_wdata(cpu_wdata), .mem_wstrb(cpu_wstrb),
        .mem_rdata(cpu_rdata), .irq(cpu_irq), .eoi(), .pc()
    );

    // ---- Bus arbiter CPU/DMA ----
    bus_arbiter #(.PRIORITY_DMA(1)) u_arb (
        .clk(clk_cpu), .rstn(resetn),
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
    assign sel_hmi     = (bus_addr >= 32'h2000_0000 && bus_addr < 32'h2000_0010);
    assign sel_lcd     = (bus_addr >= 32'h2000_0600 && bus_addr < 32'h2000_0610);
    assign sel_usb     = (bus_addr >= 32'h2000_0500 && bus_addr < 32'h2000_0510);
    assign sel_sd      = (bus_addr >= 32'h2000_0200 && bus_addr < 32'h2000_0220);
    assign sel_vga_dma = (bus_addr >= 32'h2000_00B0 && bus_addr < 32'h2000_00C0);
    assign sel_irq     = (bus_addr >= 32'h2000_0400 && bus_addr < 32'h2000_0490);
    assign sel_uart_sys= (bus_addr >= 32'h2000_0300 && bus_addr < 32'h2000_0310);
    assign sel_bram_blk= (bus_addr >= 32'h4000_0000 && bus_addr < 32'h4000_8000);

    // ---- BRAM 32 KB ----
    bram_32k u_bram (.clk(clk_cpu), .we(bus_req && sel_bram && |bus_wstrb),
        .addr(bus_addr[16:2]), .wdata(bus_wdata), .wstrb(bus_wstrb), .rdata(bram_rdata));

    // ---- 4 blocs BRAM 8 KB ----
    bram_blocks u_bram_blocks (.clk(clk_cpu), .rstn(resetn),
        .cpu_sel(sel_bram_blk), .cpu_block(bus_addr[14:13]), .cpu_addr(bus_addr[12:2]),
        .cpu_wdata(bus_wdata), .cpu_wstrb(bus_wstrb), .cpu_we(bus_req && sel_bram_blk && |bus_wstrb),
        .cpu_rdata(bram_blk_rdata),
        .dma_sel(dma_bram_sel), .dma_req(dma_bram_req), .dma_addr(dma_bram_addr),
        .dma_wdata(dma_bram_wdata), .dma_we(dma_bram_we),
        .dma_ready(dma_bram_ready), .dma_rdata(dma_bram_rdata));

    // ---- SDRAM controller (100 MHz) ----
    wire        sdram_req, sdram_ready;
    wire [31:0] sdram_addr, sdram_wdata, sdram_rdata;
    wire [3:0]  sdram_wstrb;

    sdram_bus_if u_sdram_if (
        .clk_sys(clk_cpu), .rstn(resetn),
        .req(bus_req && sel_sdram), .addr(bus_addr), .wdata(bus_wdata),
        .wstrb(bus_wstrb), .ready(sdram_ready), .rdata(sdram_rdata),
        .sdram_clk(sdram_clk),
        .sdram_req(sdram_req), .sdram_addr(sdram_addr),
        .sdram_wdata(sdram_wdata), .sdram_wstrb(sdram_wstrb),
        .sdram_ready(sdram_ready_100), .sdram_rdata(sdram_rdata_100)
    );

    sdram_controller #(.CLK_FREQ_HZ(100_000_000)) u_sdram_ctrl (
        .clk(sdram_clk), .rstn(resetn),
        .req(sdram_req), .addr(sdram_addr), .wdata(sdram_wdata),
        .wstrb(sdram_wstrb), .ready(sdram_ready_100), .rdata(sdram_rdata_100),
        .DRAM_ADDR(DRAM_ADDR), .DRAM_BA(DRAM_BA),
        .DRAM_CAS_N(DRAM_CAS_N), .DRAM_RAS_N(DRAM_RAS_N),
        .DRAM_WE_N(DRAM_WE_N), .DRAM_CS_N(DRAM_CS_N),
        .DRAM_CKE(DRAM_CKE), .DRAM_DQM(DRAM_DQM),
        .DRAM_DQ(DRAM_DQ)
    );

    // ---- VGA + SRAM frame buffer ----
    vga_controller u_vga (.clk(vga_clk), .rstn(resetn),
        .fb_addr(vga_fb_addr), .fb_data(vga_fb_data), .fb_valid(vga_fb_valid),
        .vga_r(VGA_R), .vga_g(VGA_G), .vga_b(VGA_B),
        .vga_hs(VGA_HS), .vga_vs(VGA_VS), .vga_blank_n(VGA_BLANK_N), .vga_sync_n(VGA_SYNC_N));

    sram_interface u_sram (.clk_vga(vga_clk), .clk_sys(clk_cpu), .rstn(resetn),
        .vga_addr(vga_fb_addr), .vga_data(vga_fb_data), .vga_data_valid(vga_fb_valid),
        .sys_req(dma_sram_req), .sys_addr(dma_sram_addr), .sys_wdata(dma_sram_wdata),
        .sys_we(dma_sram_we), .sys_ready(dma_sram_ready), .sys_rdata(),
        .SRAM_ADDR(SRAM_ADDR), .SRAM_DQ(SRAM_DQ),
        .SRAM_CE_N(SRAM_CE_N), .SRAM_OE_N(SRAM_OE_N), .SRAM_WE_N(SRAM_WE_N),
        .SRAM_LB_N(SRAM_LB_N), .SRAM_UB_N(SRAM_UB_N));

    // ---- DMA engine + DMA VGA ----
    dma_engine u_dma (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_dma), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(dma_reg_rdata), .reg_ready(dma_reg_ready),
        .bus_req(dma_bus_req), .bus_addr(dma_bus_addr), .bus_wdata(dma_bus_wdata),
        .bus_wstrb(dma_bus_wstrb), .bus_gnt(dma_gnt), .bus_ready(dma_bus_ready), .bus_rdata(dma_bus_rdata),
        .sd_req(), .sd_addr(), .sd_wdata(), .sd_we(), .sd_ready(1), .sd_rdata(0), .sd_len(),
        .bram_sel(dma_bram_sel), .bram_req(dma_bram_req), .bram_addr(dma_bram_addr),
        .bram_wdata(dma_bram_wdata), .bram_we(dma_bram_we),
        .bram_ready(dma_bram_ready), .bram_rdata(dma_bram_rdata), .irq(dma_irq));

    dma_sram_fill u_dma_vga (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_vga_dma), .reg_off(bus_addr[4:0]),
        .reg_wdata(bus_wdata), .reg_we(bus_req && |bus_wstrb), .reg_rdata(vga_dma_rdata), .reg_ready(),
        .sdram_req(), .sdram_addr(), .sdram_ready(1), .sdram_rdata(0),
        .sram_req(dma_sram_req), .sram_addr(dma_sram_addr), .sram_wdata(dma_sram_wdata),
        .sram_we(dma_sram_we), .sram_ready(dma_sram_ready), .irq());

    // ---- IRQ controller ----
    irq_controller u_irq (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_irq && bus_addr < 32'h2000_0490), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(irq_rdata), .reg_ready(irq_ready),
        .vga_vsync(VGA_VS), .uart_sys_rx(uart_sys_rx_irq), .dma_done(dma_irq),
        .sd_irq(sd_irq), .i2c_master_irq(), .i2c_slave_irq(), .spi_master_irq(),
        .spi_slave_irq(), .uart_app_rx(), .image_done(),
        .gpio_irq_in({KEY[3],KEY[2],KEY[1],KEY[0]}), .irq_out(cpu_irq));

    // ---- JTAG debug ----
    jtag_dtm u_dtm (.tck(JTAG_TCK), .trst_n(JTAG_TRST_N), .tms(JTAG_TMS),
        .tdi(JTAG_TDI), .tdo(JTAG_TDO),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready), .dmi_busy());
    riscv_debug_module u_dm (.clk(clk_cpu), .rstn(resetn),
        .dmi_addr(dmi_addr), .dmi_wdata(dmi_wdata), .dmi_op(dmi_op),
        .dmi_rdata(dmi_rdata), .dmi_ready(dmi_ready),
        .cpu_halt_req(cpu_halt_req), .cpu_halted(cpu_halted),
        .cpu_resume_req(cpu_resume_req), .cpu_reset_req(cpu_reset_req),
        .cpu_pc(), .sb_req(), .sb_addr(), .sb_wdata(), .sb_wstrb(), .sb_we(),
        .sb_ready(1), .sb_rdata(0));

    // ---- HMI ----
    hmi_periph u_hmi (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_hmi), .addr(bus_addr[4:0]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(hmi_rdata), .ready(hmi_ready),
        .hex0(HEX0),.hex1(HEX1),.hex2(HEX2),.hex3(HEX3),
        .hex4(HEX4),.hex5(HEX5),.hex6(HEX6),.hex7(HEX7),
        .ledr(LEDR), .ledg(LEDG), .key(KEY), .sw(SW), .key_edge_irq());

    // ---- LCD ----
    lcd_hd44780 u_lcd (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_lcd), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(lcd_rdata), .reg_ready(lcd_ready),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON));

    // ---- UART sys + app ----
    uart_sys u_uart_sys (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_uart_sys), .addr(bus_addr[3:2]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(uart_sys_rdata), .ready(uart_sys_ready),
        .txd(UART_TXD), .rxd(UART_RXD));
    uart_periph u_uart_app (.clk(clk_cpu), .rstn(resetn),
        .sel(sel_uart), .addr(bus_addr[3:2]), .wdata(bus_wdata), .wstrb(bus_wstrb),
        .we(bus_req && |bus_wstrb), .rdata(uart_app_rdata), .ready(uart_app_ready),
        .txd(GPIO[35]), .rxd(GPIO[34]));
    assign UART_RTS = UART_CTS;

    // ---- I2C / SPI ----
    i2c_master u_i2c_m (.clk(clk_cpu), .rstn(resetn), .sel(sel_i2c_m), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_m_rdata), .ready(i2c_m_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    i2c_slave u_i2c_s (.clk(clk_cpu), .rstn(resetn), .sel(sel_i2c_s), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(i2c_s_rdata), .ready(i2c_s_ready), .scl(I2C_SCLK), .sda(I2C_SDAT));
    spi_master u_spi_m (.clk(clk_cpu), .rstn(resetn), .sel(sel_spi_m), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_m_rdata), .ready(spi_m_ready), .sclk(), .mosi(), .miso(1'b0), .cs_n());
    spi_slave u_spi_s (.clk(clk_cpu), .rstn(resetn), .sel(sel_spi_s), .addr(bus_addr[3:2]),
        .wdata(bus_wdata), .wstrb(bus_wstrb), .we(bus_req && |bus_wstrb),
        .rdata(spi_s_rdata), .ready(spi_s_ready), .sclk(1'b0), .mosi(1'b0), .miso(), .cs_n(1'b1));

    // ---- SD card ----
    sd_boot_reader u_sd (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_sd), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_we(bus_req && |bus_wstrb), .reg_rdata(sd_rdata), .reg_ready(sd_ready),
        .sdram_req(), .sdram_addr(), .sdram_wdata(), .sdram_wstrb(), .sdram_ready(1),
        .SD_CLK(SD_CLK), .SD_CMD(SD_CMD), .SD_DAT0(SD_DAT[0]), .SD_DAT3(SD_DAT[3]));

    // ---- USB device CY7C67200 ----
    usb_device_cy7c67200 u_usb (.clk(clk_cpu), .rstn(resetn),
        .reg_sel(sel_usb), .reg_off(bus_addr[3:0]), .reg_wdata(bus_wdata),
        .reg_wstrb(bus_wstrb), .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(usb_rdata), .reg_ready(usb_ready), .usb_irq(),
        .OTG_DATA(OTG_DATA), .OTG_ADDR(OTG_ADDR), .OTG_CS_N(OTG_CS_N),
        .OTG_RD_N(OTG_RD_N), .OTG_WR_N(OTG_WE_N), .OTG_INT(OTG_INT), .OTG_RST_N(OTG_RST_N));

    // ---- Caméra D5M (OV5640) — driver complet ----
    assign sel_cam = (bus_addr >= 32'h2000_0700 && bus_addr < 32'h2000_0800);
    d5m_controller u_d5m (
        .clk_sys(clk_cpu), .rstn(resetn),
        .reg_sel(sel_cam), .reg_off(bus_addr[7:0]),
        .reg_wdata(bus_wdata), .reg_wstrb(bus_wstrb),
        .reg_we(bus_req && |bus_wstrb),
        .reg_rdata(cam_rdata), .reg_ready(cam_ready),
        .frame_done_irq(cam_frame_irq),
        .D5M_D(D5M_D), .D5M_FVAL(D5M_FVAL), .D5M_LVAL(D5M_LVAL),
        .D5M_PIXLCLK(D5M_PIXLCLK), .D5M_STROBE(D5M_STROBE),
        .D5M_RESET_N(D5M_RESET_N), .D5M_SCLK(D5M_SCLK),
        .D5M_SDATA(D5M_SDATA), .D5M_TRIGGER(D5M_TRIGGER),
        .D5M_XCLKIN(D5M_XCLKIN),
        .d5m_xclk(d5m_xclk),
        .fb_data(cam_fb_data), .fb_valid(cam_fb_valid),
        .fb_addr(cam_fb_addr), .fb_ready(1'b1)
    );

    // ---- Pass-through stubs ----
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
    assign AUD_XCK = 1'b0; assign AUD_DACDAT = 1'b0;
    assign EEP_I2C_SCLK = 1'b0;

    // ---- Read mux ----
    reg [31:0] bus_rdata_mux;
    always @(*) begin
        case (1'b1)
            sel_bram:      bus_rdata_mux = bram_rdata;
            sel_bram_blk:  bus_rdata_mux = bram_blk_rdata;
            sel_sdram:     bus_rdata_mux = sdram_rdata;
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
            sel_irq:       bus_rdata_mux = irq_rdata;
            default:       bus_rdata_mux = 32'h0;
        endcase
    end
    assign bus_rdata = bus_rdata_mux;
    assign bus_ready = 1'b1;

endmodule
