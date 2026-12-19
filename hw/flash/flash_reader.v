// ============================================================================
//  flash_reader.v — Contrôleur flash Intel 28F128J3 (16 Mo, bus 8 bits) DE2-115
//
//  Flash mappée à 0x6000_0000 (16 Mo). Chaque lecture CPU 32 bits déclenche
//  4 lectures octet dans la flash (FL_DQ[7:0]) assemblées en mot 32 bits.
//
//  Handshake : req → FSM lit 4 octets → ready=1, rdata valide.
//  Latence : ~5 cycles/octet × 4 = ~20 cycles à 50 MHz par mot 32 bits.
//
//  Pins flash : FL_ADDR[22:0], FL_DQ[7:0] (inout), FL_CE_N, FL_OE_N,
//               FL_WE_N, FL_RST_N, FL_WP_N, FL_RY (input, ignoré)
// ============================================================================
`default_nettype none
module flash_reader (
    input  wire        clk, rstn,

    // Bus système
    input  wire        req,           // bus_req && sel_flash
    input  wire [31:0] addr,          // adresse complète (0x6000_0000+)
    output reg         ready,
    output reg  [31:0] rdata,

    // Pins flash externes
    output reg  [22:0] FL_ADDR,
    inout  wire [7:0]  FL_DQ,
    output reg         FL_CE_N,
    output reg         FL_OE_N,
    output reg         FL_WE_N,
    output wire        FL_RST_N,
    output wire        FL_WP_N,
    input  wire        FL_RY
);

    assign FL_RST_N = rstn;
    assign FL_WP_N  = 1'b1;   // pas de protection écriture

    // FSM : IDLE → READ0..3 → DONE
    localparam S_IDLE  = 3'd0;
    localparam S_READ  = 3'd1;  // lecture d'un octet en cours
    localparam S_WAIT  = 3'd2;  // attente tACC
    localparam S_CAP   = 3'd3;  // capture octet
    localparam S_DONE  = 3'd4;

    reg [2:0]  state;
    reg [1:0]  byte_idx;     // 0..3 : quel octet du mot 32 bits
    reg [7:0]  shift;        // octet en cours de réception
    reg [31:0] word;         // mot 32 bits en construction
    reg [3:0]  timer;        // attente tACC (~5 cycles à 50 MHz = 100ns)
    reg        dq_oe;
    reg [7:0]  dq_out;

    assign FL_DQ = dq_oe ? dq_out : 8'hZZ;

    // Offset flash = addr[23:0] (16 Mo adressables en octets, mais on lit par mots)
    wire [22:0] flash_byte_addr = addr[23:1] + {22'b0, byte_idx[1:0]};

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            ready <= 0;
            rdata <= 0;
            byte_idx <= 0;
            word <= 0;
            timer <= 0;
            FL_ADDR <= 0;
            FL_CE_N <= 1;
            FL_OE_N <= 1;
            FL_WE_N <= 1;
            dq_oe <= 0;
            dq_out <= 0;
        end else begin
            ready <= 0;

            case (state)
                S_IDLE: begin
                    FL_CE_N <= 1; FL_OE_N <= 1; FL_WE_N <= 1;
                    if (req) begin
                        byte_idx <= 0;
                        word <= 0;
                        state <= S_READ;
                        // Prépare la première adresse
                        FL_ADDR <= addr[23:1];  // adresse du mot (byte_idx=0)
                    end
                end

                S_READ: begin
                    // Émet la commande de lecture : CE_N=0, OE_N=0, WE_N=1
                    FL_ADDR <= addr[23:1] + {21'b0, byte_idx};
                    FL_CE_N <= 0;
                    FL_OE_N <= 0;
                    FL_WE_N <= 1;
                    dq_oe   <= 0;
                    timer   <= 4;       // ~5 cycles d'attente (tACC ~90ns)
                    state   <= S_WAIT;
                end

                S_WAIT: begin
                    if (timer > 0) begin
                        timer <= timer - 1;
                    end else begin
                        state <= S_CAP;
                    end
                end

                S_CAP: begin
                    // Capture l'octet lu
                    shift <= FL_DQ;
                    // Désactive la lecture
                    FL_CE_N <= 1;
                    FL_OE_N <= 1;
                    // Assemble dans le mot 32 bits (little-endian : byte 0 = bits[7:0])
                    case (byte_idx)
                        2'd0: word[7:0]   <= FL_DQ;
                        2'd1: word[15:8]  <= FL_DQ;
                        2'd2: word[23:16] <= FL_DQ;
                        2'd3: word[31:24] <= FL_DQ;
                    endcase
                    if (byte_idx < 3) begin
                        byte_idx <= byte_idx + 1;
                        state <= S_READ;
                    end else begin
                        rdata <= {FL_DQ, word[23:0]};  // dernier octet + 3 premiers
                        ready <= 1;
                        state <= S_DONE;
                    end
                end

                S_DONE: begin
                    FL_CE_N <= 1; FL_OE_N <= 1; FL_WE_N <= 1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
