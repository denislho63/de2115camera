// ============================================================================
//  DE2115camera.v — TOP-LEVEL du projet Quartus pour la DE2-115
//  Généré par Terasic System Builder (ports officiels DE2-115)
//  + ports GPIO/HSMC/D5M/JTAG ajoutés
//
//  Ce fichier est le wrapper : il déclare les ports, génère les horloges
//  (PLL), le reset, et instancie soc_core qui contient tout le SoC RISC-V.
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
//  PLL + Reset + SoC core
//=======================================================

    wire clk_cpu, sdram_clk, dram_clk_pin, vga_clk, d5m_xclk;
    wire pll_locked;
    wire resetn;
    wire [8:0] ledg_soc;   // LEDG venant du SoC (HMI)
    wire [17:0] ledr_soc; // LEDR venant du SoC (HMI)
    wire [7:0] dbg_leds;  // sondes debug SDRAM → LEDR[17:10]
    wire [7:0] dbg_leds2; // sondes debug SRAM/CPU → LEDG[7:0]

    assign clk_cpu = CLOCK_50;

    wire [4:0] pll_clk;
    soc_pll u_pll (.inclk0(CLOCK2_50), .clk(pll_clk), .locked(pll_locked));
    assign sdram_clk    = pll_clk[0];  // 100 MHz
    assign dram_clk_pin = pll_clk[1];  // 100 MHz -3ns (DRAM_CLK)
    assign d5m_xclk     = pll_clk[2];  // 25 MHz
    assign vga_clk      = pll_clk[3];  // 25 MHz

    assign DRAM_CLK   = dram_clk_pin;
    assign VGA_CLK    = vga_clk;
    assign D5M_XCLKIN = d5m_xclk;

    // Reset actif tant que KEY[0] pressé OU PLL pas locké
    reset_sync u_rst (.clk(clk_cpu), .rst_n(KEY[0] & pll_locked), .rstn_o(resetn));

    // ---- Clignotant 1 Hz indépendant sur LEDG[8] (OU avec HMI) ----
    wire blink_1hz;
    clignotant_1hz u_blink (.clk(clk_cpu), .rstn(resetn), .led_out(blink_1hz));

    soc_core u_soc (
        .clk_cpu(clk_cpu), .sdram_clk(sdram_clk), .vga_clk(vga_clk), .d5m_xclk(d5m_xclk),
        .rstn(resetn),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3),
        .HEX4(HEX4), .HEX5(HEX5), .HEX6(HEX6), .HEX7(HEX7),
        .LEDR(ledr_soc), .LEDG(ledg_soc), .KEY(KEY), .SW(SW),
        .LCD_DATA(LCD_DATA), .LCD_EN(LCD_EN), .LCD_RS(LCD_RS),
        .LCD_RW(LCD_RW), .LCD_ON(LCD_ON), .LCD_BLON(LCD_BLON),
        .UART_TXD(UART_TXD), .UART_RXD(UART_RXD),
        .PS2_CLK(PS2_CLK), .PS2_DAT(PS2_DAT), .PS2_CLK2(PS2_CLK2), .PS2_DAT2(PS2_DAT2),
        .GPIO(GPIO),
        .I2C_SCLK(I2C_SCLK), .I2C_SDAT(I2C_SDAT),
        .SD_CLK(SD_CLK), .SD_CMD(SD_CMD), .SD_DAT(SD_DAT),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
        .VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_BLANK_N(VGA_BLANK_N), .VGA_SYNC_N(VGA_SYNC_N),
        .SRAM_ADDR(SRAM_ADDR), .SRAM_DQ(SRAM_DQ),
        .SRAM_CE_N(SRAM_CE_N), .SRAM_OE_N(SRAM_OE_N), .SRAM_WE_N(SRAM_WE_N),
        .SRAM_LB_N(SRAM_LB_N), .SRAM_UB_N(SRAM_UB_N),
        .DRAM_ADDR(DRAM_ADDR), .DRAM_BA(DRAM_BA),
        .DRAM_CAS_N(DRAM_CAS_N), .DRAM_RAS_N(DRAM_RAS_N),
        .DRAM_WE_N(DRAM_WE_N), .DRAM_CS_N(DRAM_CS_N),
        .DRAM_CKE(DRAM_CKE), .DRAM_DQM(DRAM_DQM), .DRAM_DQ(DRAM_DQ),
        .OTG_DATA(OTG_DATA), .OTG_ADDR(OTG_ADDR), .OTG_CS_N(OTG_CS_N),
        .OTG_RD_N(OTG_RD_N), .OTG_WE_N(OTG_WE_N), .OTG_RST_N(OTG_RST_N), .OTG_INT(OTG_INT),
        .D5M_D(D5M_D), .D5M_FVAL(D5M_FVAL), .D5M_LVAL(D5M_LVAL),
        .D5M_PIXLCLK(D5M_PIXLCLK), .D5M_STROBE(D5M_STROBE),
        .D5M_RESET_N(D5M_RESET_N), .D5M_SCLK(D5M_SCLK),
        .D5M_SDATA(D5M_SDATA), .D5M_TRIGGER(D5M_TRIGGER),
        .JTAG_TCK(JTAG_TCK), .JTAG_TMS(JTAG_TMS), .JTAG_TDI(JTAG_TDI),
        .JTAG_TDO(JTAG_TDO), .JTAG_TRST_N(JTAG_TRST_N),
        .FL_ADDR(FL_ADDR), .FL_DQ(FL_DQ),
        .FL_CE_N(FL_CE_N), .FL_OE_N(FL_OE_N), .FL_WE_N(FL_WE_N),
        .FL_RST_N(FL_RST_N), .FL_WP_N(FL_WP_N), .FL_RY(FL_RY),
        .dbg_leds(dbg_leds), .dbg_leds2(dbg_leds2)
    );

    // ---- Pass-through stubs pour ports non utilisés ----
    assign UART_RTS = UART_CTS;
    // LEDs : LEDG[8] = clignotant 1Hz (indépendant) OU HMI, les autres = HMI seul
    assign LEDR = ledr_soc | {dbg_leds, 10'b0};  // LEDR[17:10] = sondes debug SDRAM
    assign LEDG = {blink_1hz | ledg_soc[8], ledg_soc[7:0] | dbg_leds2};
    assign ENET0_GTX_CLK = ENET0_INT_N; assign ENET1_GTX_CLK = ENET1_INT_N;
    assign ENET0_MDC = ENET0_RX_COL; assign ENET1_MDC = ENET1_RX_COL;
    assign ENET0_RST_N = ENET0_RX_CRS; assign ENET1_RST_N = ENET1_RX_CRS;
    assign ENET0_TX_DATA = ENET0_RX_DATA; assign ENET1_TX_DATA = ENET1_RX_DATA;
    assign ENET0_TX_EN = ENET0_RX_DV; assign ENET1_TX_EN = ENET1_RX_DV;
    assign ENET0_TX_ER = ENET0_TX_CLK; assign ENET1_TX_ER = ENET1_TX_CLK;
    assign TD_RESET_N = TD_VS;
    // Flash pins gérés par soc_core (flash_reader), on retire les stubs
    assign HSMC_TX_D_P = HSMC_RX_D_P;
    assign HSMC_CLKOUT_P1 = HSMC_CLKIN_P1; assign HSMC_CLKOUT_P2 = HSMC_CLKIN_P2;
    assign HSMC_CLKOUT0 = HSMC_CLKIN0;
    assign SMA_CLKOUT = SMA_CLKIN;
    // PS2 gérés par soc_core (ps2_host : clavier PS2_CLK/DAT, souris PS2_CLK2/DAT2)
    assign AUD_XCK = 1'b0; assign AUD_DACDAT = 1'b0;
    assign EEP_I2C_SCLK = 1'b0;

endmodule
