// ============================================================================
//  lcd_hd44780.v — Driver LCD 16x2 HD44780 sur DE2-115
//
//  Le LCD DE2-115 est un 2 lignes × 16 caractères, contrôleur HD44780.
//  Interface : 8 bits données (LCD_DATA), RS (Register Select),
//  RW (Read/Write), EN (Enable), ON (power), BLON (backlight).
//
//  Protocole HD44780 (mode 8 bits) :
//    - RS=0 : commande (instruction), RS=1 : caractère (donnée)
//    - RW=0 : écriture, RW=1 : lecture
//    - EN : front haut puis bas pour valider
//    - Timing : EN pulse ≥ 450 ns, cycle ≥ 1 µs
//
//  Commandes principales :
//    0x01 : clear display
//    0x02 : return home
//    0x0C : display ON, cursor OFF
//    0x38 : function set 8 bits, 2 lignes, 5x8
//    0x80 | addr : set DDRAM address
//
//  Registres memory-mapped (@ 0x2000_0600) :
//    +0x00 DATA  : W = caractère à écrire à la position courante
//    +0x04 CMD   : W = commande HD44780 à envoyer
//    +0x08 CTRL : W = bit0=clear, bit1=home, bit2=set_addr[6:0]...
//    +0x0C STAT : R = bit0=busy
//    +0x10 POS  : W = position curseur (0-15 ligne 0, 0x40-0x4F ligne 1)
// ============================================================================
`default_nettype none

module lcd_hd44780 (
    input  wire        clk, rstn,

    // Registres CPU
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // Pins LCD
    inout  wire [7:0]  LCD_DATA,
    output wire        LCD_EN,
    output wire        LCD_RS,
    output wire        LCD_RW,
    output wire        LCD_ON,
    output wire        LCD_BLON
);

    // LCD toujours allumé + rétroéclairé
    assign LCD_ON   = 1'b1;
    assign LCD_BLON = 1'b1;
    assign LCD_RW   = 1'b0;   // mode écriture uniquement

    // Bus données en sortie (écriture seule)
    reg [7:0] lcd_data_out;
    assign LCD_DATA = lcd_data_out;

    // Registres internes
    reg [7:0]  lcd_cmd;       // caractère/commande à envoyer
    reg        lcd_rs;       // 0=commande, 1=donnée
    reg        lcd_pending;   // une écriture est en attente
    reg [7:0]  cursor_pos;   // position curseur (DDRAM addr)

    // FSM LCD (timing HD44780 @ 50 MHz)
    // EN pulse = 1 µs (50 cycles), délai entre commandes = 50 µs (2500 cycles)
    localparam S_IDLE=0, S_SETUP=1, S_EN_HIGH=2, S_EN_LOW=3, S_WAIT=4;
    reg [2:0] state;
    reg [15:0] timer;

    // Position courante pour auto-incrément
    reg [7:0] ddram_addr;

    // ---- Commandes HD44780 ----
    localparam CMD_CLEAR   = 8'h01;
    localparam CMD_HOME    = 8'h02;
    localparam CMD_ENTRY   = 8'h06;  // increment, no shift
    localparam CMD_DISPLAY = 8'h0C;  // display ON, cursor OFF
    localparam CMD_FUNCSET = 8'h38;  // 8 bits, 2 lignes, 5x8
    localparam CMD_SETDDRAM= 8'h80;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            timer <= 0;
            lcd_data_out <= 0;
            lcd_cmd <= 0;
            lcd_rs <= 0;
            lcd_pending <= 0;
            cursor_pos <= 0;
            ddram_addr <= 8'h80;  // début ligne 0
            reg_rdata <= 0;
            reg_ready <= 1;
        end else begin
            reg_ready <= 1;

            // ---- Accès registres CPU ----
            if (reg_sel && reg_we) begin
                case (reg_off[3:2])
                    2'b00: begin  // DATA : écrire un caractère
                        lcd_cmd <= reg_wdata[7:0];
                        lcd_rs  <= 1;  // donnée
                        lcd_pending <= 1;
                    end
                    2'b01: begin  // CMD : envoyer commande
                        lcd_cmd <= reg_wdata[7:0];
                        lcd_rs  <= 0;  // commande
                        lcd_pending <= 1;
                    end
                    2'b10: begin  // POS : set cursor
                        ddram_addr <= CMD_SETDDRAM | (reg_wdata[6:0]);
                        lcd_cmd <= CMD_SETDDRAM | (reg_wdata[6:0]);
                        lcd_rs <= 0;
                        lcd_pending <= 1;
                    end
                    2'b11: begin  // CTRL : clear/home/init
                        case (reg_wdata[1:0])
                            2'b00: begin lcd_cmd <= CMD_FUNCSET; lcd_rs <= 0; lcd_pending <= 1; end
                            2'b01: begin lcd_cmd <= CMD_DISPLAY; lcd_rs <= 0; lcd_pending <= 1; end
                            2'b10: begin lcd_cmd <= CMD_CLEAR;   lcd_rs <= 0; lcd_pending <= 1; end
                            2'b11: begin lcd_cmd <= CMD_HOME;    lcd_rs <= 0; lcd_pending <= 1; end
                        endcase
                    end
                endcase
            end
            if (reg_sel && !reg_we) begin
                case (reg_off[3:2])
                    2'b00: reg_rdata <= {24'b0, lcd_cmd};
                    2'b01: reg_rdata <= {31'b0, lcd_pending};  // busy
                    2'b10: reg_rdata <= {24'b0, ddram_addr};
                    2'b11: reg_rdata <= {24'b0, cursor_pos};
                endcase
            end

            // ---- FSM d'envoi LCD ----
            case (state)
                S_IDLE: begin
                    if (lcd_pending) begin
                        lcd_data_out <= lcd_cmd;
                        timer <= 0;
                        state <= S_SETUP;
                    end
                end
                S_SETUP: begin
                    // RS déjà positionné, EN bas
                    if (timer < 50) timer <= timer + 1;  // 1 µs setup
                    else begin timer <= 0; state <= S_EN_HIGH; end
                end
                S_EN_HIGH: begin
                    // EN haut pendant 1 µs
                    if (timer < 50) timer <= timer + 1;
                    else begin timer <= 0; state <= S_EN_LOW; end
                end
                S_EN_LOW: begin
                    // EN bas, attendre 50 µs avant prochaine commande
                    if (timer < 2500) timer <= timer + 1;
                    else begin
                        timer <= 0;
                        lcd_pending <= 0;
                        // auto-incrément curseur si c'était une donnée
                        if (lcd_rs) begin
                            if (ddram_addr == 8'h8F) ddram_addr <= 8'hC0;  // ligne 0 → ligne 1
                            else if (ddram_addr == 8'hCF) ddram_addr <= 8'h80; // ligne 1 → ligne 0
                            else ddram_addr <= ddram_addr + 1;
                            cursor_pos <= ddram_addr;
                        end
                        state <= S_IDLE;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // EN = pulse pendant S_EN_HIGH
    assign LCD_EN = (state == S_EN_HIGH) ? 1'b1 : 1'b0;
    assign LCD_RS = lcd_rs;

endmodule
`default_nettype wire
