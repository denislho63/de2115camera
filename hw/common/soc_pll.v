// ============================================================================
//  soc_pll.v — PLL Cyclone IV pour DE2-115 (basé sur DE2_115_QSYS_altpll)
//
//  Entrée  : 50 MHz (CLOCK2_50)
//  c0 = 100 MHz, phase 0      → sdram_clk (contrôleur SDRAM)
//  c1 = 100 MHz, phase -3000 ps (-3 ns ≈ -108°) → DRAM_CLK pin (SDRAM)
//  c2 = 25 MHz               → D5M_XCLKIN (caméra)
//  c3 = 25 MHz               → VGA_CLK (pixel clock 640×480@60)
// ============================================================================
`timescale 1 ps / 1 ps

module soc_pll (
    input  wire        inclk0,   // 50 MHz
    output wire [4:0]  clk,     // clk[0]=100MHz, clk[1]=100MHz-3ns, clk[2]=25MHz, clk[3]=25MHz
    output wire        locked
);

    wire [1:0] sub_wire5 = {1'b0, inclk0};

    altpll altpll_component (
        .inclk     (sub_wire5),
        .clk       (clk),
        .areset    (1'b0),
        .activeclock (),
        .clkbad    (),
        .clkena    ({6{1'b1}}),
        .clkloss   (),
        .clkswitch (1'b0),
        .configupdate (1'b0),
        .enable0   (),
        .extclkena ({4{1'b1}}),
        .fbin      (1'b1),
        .locked    (locked),
        .pfdena    (1'b1),
        .phasecounterselect ({4{1'b0}}),
        .phasedone (),
        .phasestep  (1'b0),
        .phaseupdown (1'b0),
        .scanaclr  (1'b0),
        .scanclk   (1'b0),
        .scandata  (1'b0),
        .scandataout (),
        .scanclkena (1'b0)
    );
    defparam
        altpll_component.bandwidth_type = "AUTO",
        altpll_component.clk0_divide_by = 1,
        altpll_component.clk0_duty_cycle = 50,
        altpll_component.clk0_multiply_by = 2,
        altpll_component.clk0_phase_shift = "0",
        altpll_component.clk1_divide_by = 1,
        altpll_component.clk1_duty_cycle = 50,
        altpll_component.clk1_multiply_by = 2,
        altpll_component.clk1_phase_shift = "-3000",
        altpll_component.clk2_divide_by = 2,
        altpll_component.clk2_duty_cycle = 50,
        altpll_component.clk2_multiply_by = 1,
        altpll_component.clk2_phase_shift = "0",
        altpll_component.clk3_divide_by = 2,
        altpll_component.clk3_duty_cycle = 50,
        altpll_component.clk3_multiply_by = 1,
        altpll_component.clk3_phase_shift = "0",
        altpll_component.compensate_clock = "CLK0",
        altpll_component.inclk0_input_frequency = 20000,
        altpll_component.operation_mode = "NORMAL",
        altpll_component.pll_type = "AUTO",
        altpll_component.port_activeclock = "PORT_UNUSED",
        altpll_component.port_areset = "PORT_USED",
        altpll_component.port_clkbad0 = "PORT_UNUSED",
        altpll_component.port_clkbad1 = "PORT_UNUSED",
        altpll_component.port_clkloss = "PORT_UNUSED",
        altpll_component.port_clkswitch = "PORT_USED",
        altpll_component.port_configupdate = "PORT_USED",
        altpll_component.port_fbin = "PORT_UNUSED",
        altpll_component.port_inclk0 = "PORT_USED",
        altpll_component.port_inclk1 = "PORT_UNUSED",
        altpll_component.port_locked = "PORT_USED",
        altpll_component.port_pfdena = "PORT_USED",
        altpll_component.port_phasecounterselect = "PORT_USED",
        altpll_component.port_phasedone = "PORT_UNUSED",
        altpll_component.port_phasestep = "PORT_USED",
        altpll_component.port_phaseupdown = "PORT_USED",
        altpll_component.port_pllena = "PORT_UNUSED",
        altpll_component.port_scanaclr = "PORT_USED",
        altpll_component.port_scanclk = "PORT_USED",
        altpll_component.port_scandata = "PORT_USED",
        altpll_component.port_scandataout = "PORT_UNUSED",
        altpll_component.port_clk0 = "PORT_USED",
        altpll_component.port_clk1 = "PORT_USED",
        altpll_component.port_clk2 = "PORT_USED",
        altpll_component.port_clk3 = "PORT_USED",
        altpll_component.port_clk4 = "PORT_UNUSED",
        altpll_component.port_clk5 = "PORT_UNUSED",
        altpll_component.port_clkena0 = "PORT_UNUSED",
        altpll_component.port_clkena1 = "PORT_UNUSED",
        altpll_component.port_clkena2 = "PORT_UNUSED",
        altpll_component.port_clkena3 = "PORT_UNUSED",
        altpll_component.port_clkena4 = "PORT_UNUSED",
        altpll_component.port_clkena5 = "PORT_UNUSED",
        altpll_component.port_extclk0 = "PORT_UNUSED",
        altpll_component.port_extclk1 = "PORT_UNUSED",
        altpll_component.port_extclk2 = "PORT_UNUSED",
        altpll_component.port_extclk3 = "PORT_UNUSED",
        altpll_component.width_clock = 5;

endmodule
