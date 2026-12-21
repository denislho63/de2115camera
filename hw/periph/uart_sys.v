// ============================================================================
//  uart_sys.v — UART système dédiée, 460800 bauds, RX+TX
//  Utilisée pour les logs de démarrage du bootloader et de l'application.
//
//  Registres memory-mapped (@ 0x2000_0300) :
//    +0x00 DATA  : W = TX char, R = RX char
//    +0x04 STAT  : R = bit0: rx_valid, bit1: tx_busy
//    +0x08 CTRL  : W = bits[15:0] = diviseur (0 = défaut 460800)
//
//  460800 bauds @ 50 MHz → diviseur = 50_000_000 / 460800 ≈ 108
// ============================================================================
`default_nettype none

module uart_sys #(parameter CLK_FREQ = 50_000_000, parameter BAUD = 460800) (
    input  wire        clk,
    input  wire        rstn,

    // Bus registres
    input  wire        sel,
    input  wire [1:0]  addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        we,
    output reg  [31:0] rdata,
    output reg         ready,

    // Pins UART
    output wire        txd,
    input  wire        rxd,

    // Debug pour l'analyseur logique (mode LA_UART_MODE de la_config.v)
    output wire [13:0] dbg   // {rx_shift[9:0], rx_active, rx_valid, tx_busy, rxd_sync2}
);
    localparam [15:0] DIV_DEFAULT = CLK_FREQ / BAUD;  // ≈ 217 pour 460800 @ 100 MHz

    reg [15:0] baud_div;
    wire [15:0] div_val = (baud_div == 0) ? DIV_DEFAULT : baud_div;

    // ---- TX ----
    reg        tx_busy;
    reg [31:0] tx_cnt;
    reg [3:0]  tx_idx;
    reg [9:0]  tx_shift;
    reg        txd_r;

    // ---- RX ----
    reg        rx_active;
    reg [31:0] rx_cnt;
    reg [3:0]  rx_idx;
    reg [9:0]  rx_shift;
    reg [7:0]  rx_data;
    reg        rx_valid;
    reg        rxd_sync1, rxd_sync2;

    assign txd = txd_r;
    assign dbg = {rx_shift, rx_active, rx_valid, tx_busy, rxd_sync2};

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            baud_div <= 0;
            tx_busy <= 0; tx_cnt <= 0; tx_idx <= 0; tx_shift <= 0; txd_r <= 1;
            rx_active <= 0; rx_cnt <= 0; rx_idx <= 0; rx_data <= 0; rx_valid <= 0;
            rxd_sync1 <= 1; rxd_sync2 <= 1;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;

            // Synchronisation RX
            rxd_sync1 <= rxd;
            rxd_sync2 <= rxd_sync1;

            // ---- TX : écrire un caractère ----
            if (sel && we && addr == 2'b00 && wstrb[0] && !tx_busy) begin
                tx_shift <= {1'b1, wdata[7:0], 1'b0};  // stop + data + start
                tx_busy  <= 1;
                tx_cnt   <= 0;
                tx_idx   <= 0;
            end else if (tx_busy) begin
                if (tx_cnt >= div_val - 1) begin
                    tx_cnt  <= 0;
                    txd_r   <= tx_shift[tx_idx];
                    tx_idx  <= tx_idx + 1;
                    if (tx_idx == 9) tx_busy <= 0;
                end else begin
                    tx_cnt <= tx_cnt + 1;
                end
            end else begin
                txd_r <= 1'b1;  // ligne au repos
            end

            // ---- RX : recevoir un caractère ----
            if (!rx_active && rxd_sync2 == 1'b0) begin
                // front descendant = start bit
                rx_active <= 1;
                rx_cnt    <= div_val / 2;  // échantillonner au milieu du bit
                rx_idx    <= 0;
            end else if (rx_active) begin
                if (rx_cnt >= div_val - 1) begin
                    rx_cnt <= 0;
                    rx_shift <= {rxd_sync2, rx_shift[9:1]};
                    rx_idx <= rx_idx + 1;
                    if (rx_idx == 9) begin
                        rx_active <= 0;
                        rx_data  <= rx_shift[8:1];  // 8 bits de données
                        rx_valid <= 1;
                    end
                end else begin
                    rx_cnt <= rx_cnt + 1;
                end
            end

            // ---- Lecture registres ----
            if (sel && !we) begin
                case (addr)
                    2'b00: begin
                        rdata <= {24'b0, rx_data};
                        rx_valid <= 0;  // clear on read
                    end
                    2'b01: rdata <= {30'b0, tx_busy, rx_valid};
                    2'b10: rdata <= {16'b0, baud_div};
                    default: rdata <= 0;
                endcase
            end

            // ---- Écriture registre CTRL (baud divisor) ----
            if (sel && we && addr == 2'b10 && wstrb[0]) begin
                baud_div <= wdata[15:0];
            end
        end
    end

endmodule
`default_nettype wire
