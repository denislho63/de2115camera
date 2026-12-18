// ============================================================================
//  spi_slave.v — Esclave SPI (périphérique) memory-mapped
//  Le FPGA répond comme esclave SPI quand CS est actif.
//  Registres :
//    +0x00 : TX_DATA (W: byte à envoyer)
//    +0x04 : RX_DATA (R: dernier byte reçu)
//    +0x08 : STATUS  (R: bit0=rx_valid, bit1=tx_empty)
// ============================================================================
`default_nettype none
module spi_slave (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    input  wire        sclk, input  wire mosi, output wire miso, input  wire cs_n
);
    reg [7:0] tx_buf, rx_buf, shift;
    reg rx_valid, tx_empty;
    reg [2:0] bit_cnt;
    reg sclk_sync1, sclk_sync2;
    reg miso_r;

    assign miso = miso_r;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            tx_buf <= 0; rx_buf <= 0; shift <= 0; miso_r <= 1;
            rx_valid <= 0; tx_empty <= 1; bit_cnt <= 0;
            sclk_sync1 <= 0; sclk_sync2 <= 0;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;
            sclk_sync1 <= sclk; sclk_sync2 <= sclk_sync1;
            if (sel && we) case (addr)
                2'b00: if (wstrb[0]) begin tx_buf <= wdata[7:0]; tx_empty <= 0; end
            endcase
            if (sel && !we) case (addr)
                2'b00: rdata <= {24'b0, tx_buf};
                2'b01: begin rdata <= {24'b0, rx_buf}; rx_valid <= 0; end
                2'b10: rdata <= {30'b0, tx_empty, rx_valid};
            endcase
            // Front montant SCLK quand CS actif
            if (!cs_n && sclk_sync2 && !sclk_sync1) begin
                shift <= {shift[6:0], mosi};
                miso_r <= tx_buf[7];
                tx_buf <= {tx_buf[6:0], 1'b1};
                bit_cnt <= bit_cnt + 1;
                if (bit_cnt == 7) begin
                    rx_buf <= {shift[6:0], mosi};
                    rx_valid <= 1;
                    bit_cnt <= 0;
                end
            end
            if (cs_n) begin bit_cnt <= 0; miso_r <= 1; end
        end
    end
endmodule
`default_nettype wire
