// ============================================================================
//  hmi_periph.v — Interface Homme-Machine (HMI) pour DE2-115
//  Accessible depuis le PicoRV32 via memory-mapped I/O.
//
//  Gère :
//    - 8 afficheurs 7 segments (HEX0-HEX7) : affichage 32 bits en hex
//    - 18 LEDs rouges (LEDR[17:0])
//    - 9 LEDs vertes (LEDG[8:0])
//    - 4 boutons poussoirs (KEY[3:0]) — lecture + IRQ front descendant
//    - 18 interrupteurs (SW[17:0]) — lecture
//
//  Registres memory-mapped (@ 0x2000_0000) :
//    +0x00 HEX       (R/W) : 32 bits → 8 digits hex sur HEX0-HEX7
//    +0x04 LEDR      (R/W) : 18 bits → LEDR[17:0]
//    +0x08 LEDG      (R/W) : 9 bits → LEDG[8:0]
//    +0x0C KEY       (R)   : 4 bits → KEY[3:0] (actif bas, 0=pressé)
//    +0x10 SW        (R)   : 18 bits → SW[17:0]
//    +0x14 KEY_EDGE  (R)   : front descendant détecté sur KEY (pour IRQ)
//    +0x18 KEY_RAW   (R/W) : état brut KEY (lecture sans clear)
//    +0x1C CTRL      (R/W) : bit0 = enable KEY edge IRQ
// ============================================================================
`default_nettype none

module hmi_periph (
    input  wire        clk,
    input  wire        rstn,

    // Bus registres
    input  wire        sel,
    input  wire [4:0]  addr,       // 5 bits d'adresse (32 registres max)
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        we,
    output reg  [31:0] rdata,
    output reg         ready,

    // Pins externes DE2-115
    output wire [6:0]  hex0, hex1, hex2, hex3,
    output wire [6:0]  hex4, hex5, hex6, hex7,
    output wire [17:0] ledr,
    output wire [8:0]  ledg,
    input  wire [3:0]  key,         // actif bas
    input  wire [17:0] sw,

    // IRQ vers le contrôleur d'interruptions (front descendant sur KEY)
    output wire [3:0]  key_edge_irq
);

    // ---- Registres internes ----
    reg [31:0] hex_reg;     // valeur affichée sur les 8 afficheurs
    reg [17:0] ledr_reg;
    reg [8:0]  ledg_reg;
    reg        key_irq_en;

    // ---- Décodeurs 7 segments ----
    seg7_dec u_h0 (.seg(hex0), .hex(hex_reg[3:0]));
    seg7_dec u_h1 (.seg(hex1), .hex(hex_reg[7:4]));
    seg7_dec u_h2 (.seg(hex2), .hex(hex_reg[11:8]));
    seg7_dec u_h3 (.seg(hex3), .hex(hex_reg[15:12]));
    seg7_dec u_h4 (.seg(hex4), .hex(hex_reg[19:16]));
    seg7_dec u_h5 (.seg(hex5), .hex(hex_reg[23:20]));
    seg7_dec u_h6 (.seg(hex6), .hex(hex_reg[27:24]));
    seg7_dec u_h7 (.seg(hex7), .hex(hex_reg[31:28]));

    assign ledr = ledr_reg;
    assign ledg = ledg_reg;

    // ---- Edge detection sur KEY (front descendant : 1→0 car actif bas) ----
    // KEY actif bas : pressé = 0, relâché = 1
    // Front descendant sur le signal actif-bas = front montant sur "pressé"
    // On détecte le passage de 1 à 0 (bouton pressé)
    reg [3:0] key_prev;
    wire [3:0] key_pressed = ~key & key_prev;  // 1→0 sur key = bouton pressé

    always @(posedge clk or negedge rstn) begin
        if (!rstn) key_prev <= 4'b1111;
        else       key_prev <= key;
    end

    // Latch des edges pour IRQ (reste à 1 jusqu'à clear par CPU)
    reg [3:0] key_edge_latch;
    always @(posedge clk or negedge rstn) begin
        if (!rstn) key_edge_latch <= 4'b0000;
        else       key_edge_latch <= key_edge_latch | (key_pressed & {4{key_irq_en}});
    end
    assign key_edge_irq = key_edge_latch;

    // ---- Bus registres ----
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            hex_reg  <= 32'h0;
            ledr_reg <= 18'h0;
            ledg_reg <= 9'h0;
            key_irq_en <= 1'b0;
            rdata <= 0;
            ready <= 1;
        end else begin
            ready <= 1;

            // Écriture
            if (sel && we) begin
                case (addr[4:2])
                    3'b000: begin
                        if (wstrb[0]) hex_reg[7:0]   <= wdata[7:0];
                        if (wstrb[1]) hex_reg[15:8]  <= wdata[15:8];
                        if (wstrb[2]) hex_reg[23:16] <= wdata[23:16];
                        if (wstrb[3]) hex_reg[31:24] <= wdata[31:24];
                    end
                    3'b001: begin
                        if (wstrb[0]) ledr_reg[7:0]  <= wdata[7:0];
                        if (wstrb[1]) ledr_reg[15:8] <= wdata[15:8];
                        if (wstrb[2]) ledr_reg[17:16] <= wdata[17:16];
                    end
                    3'b010: begin
                        if (wstrb[0]) ledg_reg[7:0]  <= wdata[7:0];
                        if (wstrb[1]) ledg_reg[8]    <= wdata[8];
                    end
                    3'b110: if (wstrb[0]) key_irq_en <= wdata[0];
                    3'b111: key_edge_latch <= key_edge_latch & ~wdata[3:0]; // clear edge
                    default: ;
                endcase
            end

            // Lecture
            if (sel && !we) begin
                case (addr[4:2])
                    3'b000: rdata <= hex_reg;
                    3'b001: rdata <= {14'b0, ledr_reg};
                    3'b010: rdata <= {23'b0, ledg_reg};
                    3'b011: rdata <= {28'b0, key};           // KEY actif bas
                    3'b100: rdata <= {14'b0, sw};           // SW
                    3'b101: rdata <= {28'b0, key_edge_latch}; // edge (clear on read optionnel)
                    3'b110: rdata <= {31'b0, key_irq_en};
                    3'b111: rdata <= {28'b0, key_pressed};   // front brut (temps réel)
                    default: rdata <= 32'h0;
                endcase
            end
        end
    end

endmodule

// ---- Décodeur 7 segments (actif bas, commun DE2-115) ----
module seg7_dec (
    output reg [6:0] seg,
    input  wire [3:0] hex
);
    always @(*) begin
        case (hex)
            4'h0: seg = 7'b1000000;
            4'h1: seg = 7'b1111001;
            4'h2: seg = 7'b0100100;
            4'h3: seg = 7'b0110000;
            4'h4: seg = 7'b0011001;
            4'h5: seg = 7'b0010010;
            4'h6: seg = 7'b0000010;
            4'h7: seg = 7'b1111000;
            4'h8: seg = 7'b0000000;
            4'h9: seg = 7'b0011000;
            4'hA: seg = 7'b0001000;
            4'hB: seg = 7'b0000011;
            4'hC: seg = 7'b1000110;
            4'hD: seg = 7'b0100001;
            4'hE: seg = 7'b0000110;
            4'hF: seg = 7'b0001110;
        endcase
    end
endmodule
`default_nettype wire
