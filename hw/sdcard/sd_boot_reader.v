// ============================================================================
//  sd_boot_reader.v — Contrôleur SD card SPI dédié au boot
//  Lit des secteurs bruts (512 octets) depuis la SD vers la SDRAM.
//  Pas de file system — juste des lectures raw de secteurs.
//
//  Registres memory-mapped (@ 0x2000_0200) :
//    +0x00 CTRL  : bit0=start_read, bit1=busy
//    +0x04 STAT  : bit0=busy, bit1=done, bit2=error
//    +0x08 ADDR  : numéro de secteur (LBA)
//    +0x0C DATA  : données (lecture mot par mot, 512 octets)
//    +0x10 LEN   : nombre d'octets (512)
//    +0x14 DST   : adresse SDRAM destination (le hardware écrit directement)
// ============================================================================
`default_nettype none

module sd_boot_reader (
    input  wire        clk, rstn,

    // Registres CPU
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // Port SDRAM (écriture directe du secteur lu)
    output reg         sdram_req,
    output reg  [31:0] sdram_addr,
    output reg  [31:0] sdram_wdata,
    output reg  [3:0]  sdram_wstrb,
    input  wire        sdram_ready,

    // Pins SD card (mode SPI)
    output wire        SD_CLK,
    output wire        SD_CMD,    // MOSI
    input  wire        SD_DAT0,   // MISO
    output wire        SD_DAT3    // CS (actif bas)
);

    // Registres
    reg [31:0] ctrl, stat, addr_reg, len_reg, dst_reg;
    reg [31:0] data_out;

    // FSM SPI
    localparam S_IDLE=0, S_INIT=1, S_CMD=2, S_RESP=3, S_DATA=4, S_WRITE_SDRAM=5, S_DONE=6;
    reg [2:0] state;
    reg [7:0] clk_div;
    reg [9:0] bit_cnt;
    reg [47:0] cmd_shift;
    reg [31:0] shift_in;
    reg [31:0] byte_cnt;

    assign SD_CLK  = clk_div[3];          // ~3 MHz SPI
    assign SD_CMD  = cmd_shift[47];
    assign SD_DAT3 = 1'b0;                 // CS toujours actif en mode boot

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            ctrl <= 0; stat <= 0; addr_reg <= 0; len_reg <= 512; dst_reg <= 0;
            reg_rdata <= 0; reg_ready <= 1;
            clk_div <= 0; bit_cnt <= 0; cmd_shift <= 0; shift_in <= 0;
            byte_cnt <= 0; sdram_req <= 0; sdram_addr <= 0;
            sdram_wdata <= 0; sdram_wstrb <= 0;
        end else begin
            clk_div <= clk_div + 8'd1;
            reg_ready <= 1;

            // Accès registres CPU (reg_off = bus_addr[5:2], index de mot 32 bits)
            if (reg_sel && reg_we) case (reg_off)
                4'h0: ctrl     <= reg_wdata;   // 0x00
                4'h2: addr_reg <= reg_wdata;   // 0x08
                4'h4: len_reg  <= reg_wdata;   // 0x10
                4'h5: dst_reg  <= reg_wdata;   // 0x14
            endcase
            if (reg_sel && !reg_we) case (reg_off)
                4'h0: reg_rdata <= ctrl;       // 0x00
                4'h1: reg_rdata <= stat;       // 0x04
                4'h2: reg_rdata <= addr_reg;   // 0x08
                4'h3: reg_rdata <= len_reg;    // 0x0C
                4'h4: reg_rdata <= {32'b0};    // 0x10 (len en write, 0 en read)
                4'h5: reg_rdata <= dst_reg;    // 0x14
            endcase

            case (state)
                S_IDLE: begin
                    stat[0] <= 0;
                    if (ctrl[0]) begin  // start_read
                        stat[0] <= 1;   // busy
                        stat[1] <= 0;   // not done
                        stat[2] <= 0;   // clear error
                        byte_cnt <= 0;
                        // CMD17 : READ_SINGLE_BLOCK
                        // cmd = 0x51, arg = addr*512 (byte address) ou addr (LBA selon SDHC)
                        cmd_shift <= {8'h51, addr_reg, 8'hFF};
                        bit_cnt <= 0;
                        state <= S_CMD;
                    end
                end

                S_CMD: begin
                    if (bit_cnt < 48) begin
                        cmd_shift <= {cmd_shift[46:0], 1'b1};
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        bit_cnt <= 0;
                        state <= S_RESP;
                    end
                end

                S_RESP: begin
                    // Lire la réponse R1 (8 bits) puis le data token 0xFE
                    if (bit_cnt < 16) begin
                        shift_in <= {shift_in[30:0], SD_DAT0};
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        bit_cnt <= 0;
                        // R1 = 8 premiers bits reçus (shift_in[15:8] après 16 bits)
                        // Bit 7 de R1 est toujours 0 pour une réponse valide.
                        // Si bit 7 = 1 → pas de carte (MISO pull-up 0xFF) ou ligne morte
                        if (shift_in[15]) begin
                            stat[2] <= 1;  // error : pas de carte
                            state <= S_DONE;
                        end else begin
                            state <= S_DATA;
                        end
                    end
                end

                S_DATA: begin
                    // Lire len_reg octets (512) et écrire en SDRAM
                    if (byte_cnt < len_reg) begin
                        shift_in <= {shift_in[30:0], SD_DAT0};
                        bit_cnt <= bit_cnt + 1;
                        if (bit_cnt == 7) begin
                            // 1 octet reçu, l'accumuler dans un mot 32 bits
                            bit_cnt <= 0;
                            byte_cnt <= byte_cnt + 1;
                            // Écrire en SDRAM tous les 4 octets
                            if ((byte_cnt & 3) == 3) begin
                                sdram_req <= 1;
                                sdram_addr <= dst_reg + byte_cnt - 3;
                                sdram_wdata <= {shift_in[7:0], shift_in[15:8], shift_in[23:16], shift_in[31:24]};
                                sdram_wstrb <= 4'hF;
                                state <= S_WRITE_SDRAM;
                            end
                        end
                    end else begin
                        state <= S_DONE;
                    end
                end

                S_WRITE_SDRAM: begin
                    if (sdram_ready) begin
                        sdram_req <= 0;
                        state <= S_DATA;
                    end
                end

                S_DONE: begin
                    stat[0] <= 0;  // not busy
                    stat[1] <= 1;  // done
                    ctrl[0] <= 0;
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
`default_nettype wire
