// ============================================================================
//  sdcard_spi.v — Contrôleur SD card en mode SPI (pour le DMA)
//  Le DMA y accède par blocs de 512 octets.
//  Protocole SD SPI simplifié : CMD17 (read single block), CMD24 (write).
// ============================================================================
`default_nettype none
module sdcard_spi (
    input  wire        clk, rstn,
    // Port DMA
    input  wire        req,
    input  wire [31:0] block_addr,   // adresse bloc (512 octets)
    input  wire [31:0] wdata,
    input  wire        we,
    input  wire [9:0]  len,          // octets dans ce transfert
    output reg         ready,
    output reg  [31:0] rdata,
    // Pins SD
    output reg         sd_clk,
    output wire        sd_cmd,  // MOSI
    input  wire        sd_dat0, // MISO
    output wire        sd_dat3  // CS
);
    // FSM simplifiée
    localparam S_IDLE=0, S_CMD=1, S_RESP=2, S_DATA=3, S_DONE=4;
    reg [2:0] state;
    reg [7:0] clk_div;
    reg [5:0] bit_cnt;
    reg [47:0] cmd_shift;
    reg [31:0] data_shift;

    assign sd_clk = clk_div[3]; // ~3 MHz
    assign sd_cmd = cmd_shift[47];
    assign sd_dat3 = 1'b0; // CS actif bas

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE; ready <= 1; rdata <= 0;
            clk_div <= 0; bit_cnt <= 0; cmd_shift <= 0; data_shift <= 0;
        end else begin
            clk_div <= clk_div + 1;
            ready <= 1;
            case (state)
                S_IDLE: if (req) begin
                    ready <= 0;
                    // CMD17 (read) ou CMD24 (write)
                    cmd_shift <= we ?
                        {8'h58, block_addr, 8'hFF} :  // CMD24
                        {8'h51, block_addr, 8'hFF};    // CMD17
                    bit_cnt <= 0; state <= S_CMD;
                end
                S_CMD: begin
                    if (bit_cnt < 48) begin
                        cmd_shift <= {cmd_shift[46:0], 1'b1};
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        bit_cnt <= 0; state <= S_RESP;
                    end
                end
                S_RESP: begin
                    if (bit_cnt < 8) begin
                        data_shift <= {data_shift[30:0], sd_dat0};
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        rdata <= data_shift;
                        state <= we ? S_DONE : S_DATA;
                        bit_cnt <= 0;
                    end
                end
                S_DATA: begin
                    // Lire 512 octets bloc par bloc
                    if (bit_cnt < len) begin
                        data_shift <= {data_shift[30:0], sd_dat0};
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        rdata <= data_shift;
                        state <= S_DONE;
                    end
                end
                S_DONE: begin ready <= 1; state <= S_IDLE; end
            endcase
        end
    end
endmodule
`default_nettype wire
