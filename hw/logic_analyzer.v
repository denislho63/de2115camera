// ============================================================================
//  logic_analyzer.v — Mini analyseur logique 16 voies
//
//  Acquisition HW : échantillonne la_bus[15:0] à clk / SAMPLE_DIV et stocke
//  DEPTH mots de 16 bits en BRAM. Trigger sur front montant d'un bit choisi
//  (ou acquisition libre). Restitution faite par le RiscV via MMIO.
//
//  MMIO (base 0x2000_0900) :
//    0x00 CTRL   (W) : bit0 = arm/start, bit1 = reset
//    0x04 STATUS (R) : bit0 = armed, bit1 = capturing, bit2 = done
//    0x08 COUNT  (R) : nombre d'échantillons capturés
//    0x0C TRIG   (RW): index du bit de trigger (0..15), 31 = libre
//    0x10 IDX    (W) : index de lecture
//    0x14 DATA   (R) : échantillon mem[IDX] (16 bits en [15:0])
// ============================================================================
`default_nettype none

module logic_analyzer #(
    parameter DEPTH       = 1024,
    parameter SAMPLE_DIV  = 8,     // horloge d'échantillonnage = clk / SAMPLE_DIV
    parameter DEFAULT_TRIG = 31    // 31 = pas de trigger
) (
    input  wire        clk,
    input  wire        rstn,

    input  wire [15:0] la_bus,

    // MMIO
    input  wire        reg_sel,
    input  wire [7:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready
);

    // ---- Mémoire d'échantillons ----
    reg [15:0] mem [0:DEPTH-1];
    reg [$clog2(DEPTH)-1:0] waddr;
    reg [31:0] count;
    reg [4:0]  trig_bit;

    // ---- Synchroniseur 2FF + horloge d'échantillonnage ----
    reg [15:0] s1, s2, sprev;
    reg [$clog2(SAMPLE_DIV):0] div_cnt;
    wire tick = (div_cnt == 0);

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            div_cnt <= 0;
            s1 <= 0; s2 <= 0; sprev <= 0;
        end else begin
            if (div_cnt == SAMPLE_DIV-1)
                div_cnt <= 0;
            else
                div_cnt <= div_cnt + 1;
            s1 <= la_bus;
            s2 <= s1;
            if (tick) sprev <= s2;
        end
    end

    // ---- FSM d'acquisition ----
    localparam S_IDLE = 2'd0, S_ARMED = 2'd1, S_CAP = 2'd2;
    reg [1:0] state;
    reg       done_r;
    wire trig_hit = (trig_bit == 5'd31) ? 1'b1 :
                    (s2[trig_bit] && !sprev[trig_bit]);

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            waddr <= 0;
            count <= 0;
            done_r <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (reg_sel && reg_we && reg_off[7:2] == 6'h00 && reg_wdata[0]) begin
                        state <= S_ARMED;
                        waddr <= 0;
                        count <= 0;
                        done_r <= 0;
                    end
                    if (reg_sel && reg_we && reg_off[7:2] == 6'h00 && reg_wdata[1])
                        state <= S_IDLE;
                end
                S_ARMED: begin
                    if (tick && trig_hit)
                        state <= S_CAP;
                end
                S_CAP: begin
                    if (tick) begin
                        mem[waddr] <= s2;
                        waddr <= waddr + 1;
                        count <= count + 1;
                        if (waddr == DEPTH-1) begin
                            state <= S_IDLE;
                            done_r <= 1;
                        end
                    end
                end
            endcase
        end
    end

    // ---- Port de lecture (combinatoire : pas de off-by-one sur IDX→DATA) ----
    reg [$clog2(DEPTH)-1:0] idx_reg;
    reg [15:0] data_r;
    always @(*) begin
        data_r = mem[idx_reg];
    end

    // ---- Registres MMIO ----
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            trig_bit <= DEFAULT_TRIG[4:0];
            idx_reg  <= 0;
            reg_rdata <= 0;
            reg_ready <= 0;
        end else begin
            reg_ready <= 0;
            if (reg_sel && reg_we) begin
                case (reg_off[7:2])
                    6'h00: ;                          // CTRL : géré par la FSM
                    6'h03: trig_bit <= reg_wdata[4:0];// 0x0C TRIG
                    6'h04: idx_reg  <= reg_wdata[$clog2(DEPTH)-1:0]; // 0x10 IDX
                    default: ;
                endcase
                reg_ready <= 1;
            end else if (reg_sel && !reg_we) begin
                case (reg_off[7:2])
                    6'h00: reg_rdata <= {31'h0, (state != S_IDLE)};        // 0x00
                    6'h01: reg_rdata <= {29'h0, done_r, state};               // 0x04 STATUS : bit2=done (sticky)
                    6'h02: reg_rdata <= count;                              // 0x08 COUNT
                    6'h03: reg_rdata <= {27'h0, trig_bit};                  // 0x0C TRIG
                    6'h05: reg_rdata <= {16'h0, data_r};                    // 0x14 DATA
                    default: reg_rdata <= 32'h0;
                endcase
                reg_ready <= 1;
            end
        end
    end

endmodule
`default_nettype wire
