// ============================================================================
//  i2c_slave.v — Esclave I2C (périphérique) memory-mapped
//  Le FPGA répond comme un esclave I2C à l'adresse configurée.
//  Registres :
//    +0x00 : ADDR   (W: [6:0]=slave address)
//    +0x04 : TX_DATA (W: byte à envoyer au master)
//    +0x08 : RX_DATA (R: dernier byte reçu du master)
//    +0x0C : STATUS (R: bit0=addr_match, bit1=rx_valid, bit2=tx_empty)
// ============================================================================
`default_nettype none
module i2c_slave (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    input  wire        scl, inout wire sda
);
    reg [6:0] slave_addr;
    reg [7:0] tx_buf, rx_buf;
    reg addr_match, rx_valid, tx_empty;
    reg sda_out, sda_oe;
    assign sda = sda_oe ? sda_out : 1'bz;

    localparam S_IDLE=0, S_ADDR=1, S_ACK=2, S_RX=3, S_TX=4;
    reg [2:0] state;
    reg [3:0] bit_cnt;
    reg [7:0] shift;
    reg scl_sync1, scl_sync2, sda_sync;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            slave_addr <= 7'h50; tx_buf <= 0; rx_buf <= 0;
            addr_match <= 0; rx_valid <= 0; tx_empty <= 1;
            sda_out <= 1; sda_oe <= 0; state <= S_IDLE;
            bit_cnt <= 0; shift <= 0;
            scl_sync1 <= 1; scl_sync2 <= 1; sda_sync <= 1;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;
            scl_sync1 <= scl; scl_sync2 <= scl_sync1;
            sda_sync <= sda;
            if (sel && we) case (addr)
                2'b00: if (wstrb[0]) slave_addr <= wdata[6:0];
                2'b01: if (wstrb[0]) begin tx_buf <= wdata[7:0]; tx_empty <= 0; end
            endcase
            if (sel && !we) case (addr)
                2'b00: rdata <= {25'b0, slave_addr};
                2'b01: rdata <= {24'b0, tx_buf};
                2'b10: begin rdata <= {24'b0, rx_buf}; rx_valid <= 0; end
                2'b11: rdata <= {29'b0, tx_empty, rx_valid, addr_match};
            endcase
            // Détection front montant SCL
            if (scl_sync2 && !scl_sync1) begin
                case (state)
                    S_IDLE: begin bit_cnt <= 0; state <= S_ADDR; end
                    S_ADDR: begin
                        shift <= {shift[6:0], sda_sync};
                        if (bit_cnt == 7) begin
                            addr_match <= (shift[7:1] == slave_addr);
                            state <= S_ACK;
                        end
                        bit_cnt <= bit_cnt + 1;
                    end
                    S_ACK: begin
                        sda_oe <= 1; sda_out <= addr_match ? 0 : 1;
                        state <= rx_valid ? S_TX : S_RX; // simplifié
                    end
                    S_RX: begin
                        shift <= {shift[6:0], sda_sync};
                        if (bit_cnt == 7) begin rx_buf <= {shift[6:0], sda_sync}; rx_valid <= 1; state <= S_IDLE; end
                        bit_cnt <= bit_cnt + 1;
                    end
                    S_TX: begin
                        sda_oe <= 1; sda_out <= tx_buf[7];
                        tx_buf <= {tx_buf[6:0], 1'b1};
                        if (bit_cnt == 7) begin tx_empty <= 1; state <= S_IDLE; end
                        bit_cnt <= bit_cnt + 1;
                    end
                endcase
            end
        end
    end
endmodule
`default_nettype wire
