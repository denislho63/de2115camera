// ============================================================================
//  spi_master.v — Maître SPI memory-mapped
//  Registres :
//    +0x00 : CTRL  (W: bit0=start, bit1=mode[1:0]=CPOL/CPHA, [15:8]=div)
//    +0x04 : DATA  (W=TX byte, R=RX byte)
//    +0x08 : STATUS(R: bit0=busy, bit1=done)
// ============================================================================
`default_nettype none
module spi_master (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    output wire        sclk, output wire mosi, input  wire miso, output wire cs_n
);
    reg [31:0] ctrl, data_reg;
    reg busy, done;
    reg [7:0] shift;
    reg [3:0] bit_cnt;
    reg [15:0] clk_div;
    wire [7:0] div = ctrl[15:8] ? ctrl[15:8] : 8'd2;
    wire spi_clk;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            ctrl <= 0; data_reg <= 0; busy <= 0; done <= 0;
            bit_cnt <= 0; shift <= 0; clk_div <= 0;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;
            clk_div <= clk_div + 1;
            if (sel && we) case (addr)
                2'b00: ctrl <= wdata;
                2'b01: data_reg <= wdata;
            endcase
            if (sel && !we) case (addr)
                2'b00: rdata <= ctrl;
                2'b01: rdata <= {24'b0, data_reg[7:0]};
                2'b10: rdata <= {30'b0, done, busy};
            endcase
            done <= 0;
            if (ctrl[0] && !busy) begin
                busy <= 1; shift <= data_reg[7:0]; bit_cnt <= 0;
            end else if (busy) begin
                if (clk_div >= div) begin
                    clk_div <= 0;
                    shift <= {shift[6:0], miso};
                    bit_cnt <= bit_cnt + 1;
                    if (bit_cnt == 7) begin
                        data_reg <= {shift[6:0], miso};
                        done <= 1; busy <= 0;
                    end
                end
            end
        end
    end
    assign spi_clk = clk_div[7]; // divisé
    assign sclk = busy ? spi_clk : 1'b0;
    assign mosi = shift[7];
    assign cs_n = busy ? 1'b0 : 1'b1;
endmodule
`default_nettype wire
