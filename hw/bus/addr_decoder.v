// ============================================================================
//  addr_decoder.v — Décodeur d'adresses pour le bus système
//
//  Memory map :
//    0x0000_0000 – 0x0000_7FFF   BRAM 32 KB       (code + data CPU)
//    0x1000_0000 – 0x11FF_FFFF   SDRAM 16 MB       (data + buffers DMA)
//    0x2000_0000                 GPIO
//    0x2000_0010                 UART
//    0x2000_0020                 I2C Master
//    0x2000_0030                 I2C Slave (périphérique)
//    0x2000_0040                 SPI Master
//    0x2000_0050                 SPI Slave (périphérique)
//    0x2000_0060                 DMA Controller
//    0x2000_0070                 Timer
//    0x3000_0000                 JTAG UART
// ============================================================================
`default_nettype none
module addr_decoder (
    input  wire [31:0] addr,
    output wire sel_bram,
    output wire sel_sdram,
    output wire sel_gpio,
    output wire sel_uart,
    output wire sel_i2c_master,
    output wire sel_i2c_slave,
    output wire sel_spi_master,
    output wire sel_spi_slave,
    output wire sel_dma,
    output wire sel_timer,
    output wire sel_jtag_uart
);
    assign sel_bram       = (addr <  32'h0000_8000);
    assign sel_sdram      = (addr >= 32'h1000_0000) && (addr < 32'h2000_0000);
    assign sel_gpio       = (addr >= 32'h2000_0000) && (addr < 32'h2000_0010);
    assign sel_uart       = (addr >= 32'h2000_0010) && (addr < 32'h2000_0020);
    assign sel_i2c_master = (addr >= 32'h2000_0020) && (addr < 32'h2000_0030);
    assign sel_i2c_slave  = (addr >= 32'h2000_0030) && (addr < 32'h2000_0040);
    assign sel_spi_master = (addr >= 32'h2000_0040) && (addr < 32'h2000_0050);
    assign sel_spi_slave  = (addr >= 32'h2000_0050) && (addr < 32'h2000_0060);
    assign sel_dma       = (addr >= 32'h2000_0060) && (addr < 32'h2000_0070);
    assign sel_timer     = (addr >= 32'h2000_0070) && (addr < 32'h2000_0080);
    assign sel_jtag_uart  = (addr >= 32'h3000_0000) && (addr < 32'h3000_0010);
endmodule
`default_nettype wire
