// ============================================================================
//  uart_periph.v — UART complète (TX + RX) memory-mapped
//  Registres :
//    +0x00 : DATA  (W=TX char, R=RX char)
//    +0x04 : STATUS (R: bit0=rx_valid, bit1=tx_busy, bit2=rx_overrun)
//    +0x08 : CTRL  (W: bits[15:0]=divisor baudrate)
// ============================================================================
`default_nettype none
module uart_periph #(parameter CLK_FREQ=50000000) (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    output wire        txd, input  wire rxd
);
    reg [15:0] baud_div;
    reg [31:0] tx_cnt; reg [3:0] tx_idx; reg [9:0] tx_sh; reg tx_busy;
    reg [31:0] rx_cnt; reg [3:0] rx_idx; reg [9:0] rx_sh; reg rx_active;
    reg [7:0] rx_data; reg rx_valid, rx_overrun;
    reg rx_sync1, rx_sync2;

    localparam BAUD_DEFAULT = 115200;
    wire [15:0] div_val = (baud_div == 0) ? (CLK_FREQ / BAUD_DEFAULT) : baud_div;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            baud_div <= 0; tx_busy <= 0; tx_cnt <= 0; tx_idx <= 0; tx_sh <= 0;
            rx_active <= 0; rx_cnt <= 0; rx_idx <= 0; rx_valid <= 0; rx_data <= 0;
            rx_overrun <= 0; rx_sync1 <= 1; rx_sync2 <= 1;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;
            // Sync RX
            rx_sync1 <= rxd; rx_sync2 <= rx_sync1;
            // TX
            if (sel && we && addr == 2'b00 && wstrb[0] && !tx_busy) begin
                tx_sh <= {1'b1, wdata[7:0], 1'b0}; tx_busy <= 1; tx_cnt <= 0; tx_idx <= 0;
            end else if (tx_busy) begin
                if (tx_cnt >= div_val - 1) begin
                    tx_cnt <= 0; tx_idx <= tx_idx + 1;
                    if (tx_idx == 9) tx_busy <= 0;
                end else tx_cnt <= tx_cnt + 1;
            end
            // RX
            if (!rx_active && rx_sync2 == 0) begin
                rx_active <= 1; rx_cnt <= div_val / 2; rx_idx <= 0;
            end else if (rx_active) begin
                if (rx_cnt >= div_val - 1) begin
                    rx_cnt <= 0;
                    rx_sh <= {rx_sync2, rx_sh[9:1]};
                    rx_idx <= rx_idx + 1;
                    if (rx_idx == 9) begin
                        rx_active <= 0;
                        if (rx_valid) rx_overrun <= 1;
                        rx_data <= rx_sh[8:1]; rx_valid <= 1;
                    end
                end else rx_cnt <= rx_cnt + 1;
            end
            // Read
            if (sel && !we) begin
                case (addr)
                    2'b00: begin rdata <= {24'b0, rx_data}; if (addr==0) rx_valid <= 0; end
                    2'b01: rdata <= {29'b0, rx_overrun, tx_busy, rx_valid};
                    2'b10: rdata <= {16'b0, baud_div};
                    default: rdata <= 0;
                endcase
            end
            if (sel && we && addr == 2'b10 && wstrb[0]) baud_div <= wdata[15:0];
            if (sel && we && addr == 2'b01) rx_overrun <= 0; // clear
        end
    end
    // TX output
    reg txd_r;
    always @(posedge clk) txd_r <= tx_busy ? tx_sh[tx_idx] : 1'b1;
    assign txd = txd_r;
endmodule
`default_nettype wire
