// ============================================================================
//  jtag_dtm.v — JTAG Debug Transport Module (DTM)
//  conforme RISC-V External Debug Specification v0.13.2
//
//  Registres implémentés :
//    - IDCODE  (IR=0x01, 32 bits) : identifiant du composant
//    - DTMCS   (IR=0x10, 32 bits) : contrôle/status du DTM
//    - DMI     (IR=0x11, 41 bits) : Debug Module Interface
//      ┌────────────────────────────────────────────┐
//      │ 41 bits : [40]=op, [39:34]=addr, [33:0]=data  │
//      │ op: 0=NOP, 1=READ, 2=WRITE                  │
//      └────────────────────────────────────────────┘
//
//  Le DMI permet d'accéder au Debug Module (DM) à l'adresse spécifiée.
// ============================================================================

`default_nettype none

module jtag_dtm (
    input  wire        tck,
    input  wire        trst_n,
    input  wire        tms,
    input  wire        tdi,
    output wire        tdo,

    // Interface vers le Debug Module (DM) — domaine tck
    output reg  [6:0]  dmi_addr,     // adresse registre DM
    output reg  [31:0] dmi_wdata,   // données à écrire
    output reg  [1:0]  dmi_op,      // 0=NOP, 1=READ, 2=WRITE
    input  wire [31:0] dmi_rdata,   // données lues
    input  wire        dmi_ready,    // DM a traité la requête
    output wire        dmi_busy     // DTM en cours de transaction
);

    // IDCODE du DTM (version 1, part number 0x0001, manufacturer 0x489)
    localparam [31:0] IDCODE_VAL = 32'h00000001;

    // Registres IR
    localparam IR_IDCODE = 5'h01;
    localparam IR_DTMCS  = 5'h10;
    localparam IR_DMI    = 5'h11;
    localparam IR_BYPASS = 5'h1F;

    // Registres DR
    reg [31:0] dr_idcode;
    reg [31:0] dr_dtmcs;
    reg [40:0] dr_dmi;       // 41 bits
    reg [31:0] dr_bypass;

    // DTMCS fields (RISC-V Debug Spec v0.13)
    // [31:18] = version (0x1 = v0.13)
    // [17:16] = abits (nombre de bits d'adresse DMI = 7 → 0x6? en fait abits=6 pour addr 7 bits)
    // [15:12] = zero
    // [11:10] = dmistat
    // [9:4]   = abits = 6 (7 address bits)
    // [3:0]   = version = 1
    localparam [31:0] DTMCS_RESET = {14'h0001, 2'b00, 6'd6, 4'h1};

    // État interne
    reg [4:0]  ir;
    wire [4:0]  ir_next;
    wire        ir_update, dr_capture, dr_shift, dr_update;
    wire [31:0] dr_shift_in;
    wire        dr_shift_bit;

    // Instance du TAP
    jtag_tap u_tap (
        .tck(tck), .tms(tms), .tdi(tdi), .tdo(tdo), .trst_n(trst_n),
        .ir_value(ir_next), .ir_update(ir_update),
        .dr_capture(dr_capture), .dr_shift(dr_shift), .dr_update(dr_update),
        .dr_in(dr_shift_in), .dr_out(), .dr_shift_out(dr_shift_bit)
    );

    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) ir <= IR_IDCODE;
        else if (ir_update) ir <= ir_next;
    end

    // Sélection du registre DR selon l'IR
    reg [40:0] dr_selected;   // max 41 bits (DMI)
    reg [5:0]  dr_len;         // longueur du DR sélectionné

    always @(*) begin
        case (ir)
            IR_IDCODE: begin dr_selected = {9'b0, dr_idcode}; dr_len = 32; end
            IR_DTMCS:  begin dr_selected = {9'b0, dr_dtmcs};  dr_len = 32; end
            IR_DMI:    begin dr_selected = dr_dmi;             dr_len = 41; end
            IR_BYPASS: begin dr_selected = {41{1'b0}};          dr_len = 1;  end
            default:   begin dr_selected = {9'b0, dr_idcode};  dr_len = 32; end
        endcase
    end

    // Capture / Shift / Update du DR
    reg [40:0] dr_shift_reg;
    assign dr_shift_bit = dr_shift_reg[0];
    assign dr_shift_in = dr_selected[40:32]; // MSB pour le mux

    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) begin
            dr_idcode <= IDCODE_VAL;
            dr_dtmcs  <= DTMCS_RESET;
            dr_dmi    <= 41'h0;
            dr_bypass <= 0;
            dr_shift_reg <= 0;
            dmi_op <= 0;
            dmi_addr <= 0;
            dmi_wdata <= 0;
        end else begin
            // Capture DR
            if (dr_capture) begin
                case (ir)
                    IR_IDCODE: dr_shift_reg <= {9'b0, dr_idcode};
                    IR_DTMCS:  dr_shift_reg <= {9'b0, dr_dtmcs};
                    IR_DMI:    dr_shift_reg <= dr_dmi;
                    IR_BYPASS: dr_shift_reg <= 0;
                    default:   dr_shift_reg <= {9'b0, dr_idcode};
                endcase
            end
            // Shift DR
            if (dr_shift) begin
                dr_shift_reg <= {tdi, dr_shift_reg[40:1]};
            end
            // Update DR
            if (dr_update) begin
                case (ir)
                    IR_IDCODE: dr_idcode <= dr_shift_reg[31:0];
                    IR_DTMCS:  begin
                        dr_dtmcs <= dr_shift_reg[31:0];
                        // dtmcs[31] = dmihardreset, [30] = dmireset
                        // gérés ici si nécessaire
                    end
                    IR_DMI: begin
                        dr_dmi <= dr_shift_reg[40:0];
                        // Lancer la transaction DMI
                        dmi_op    <= dr_shift_reg[40:39];  // op
                        dmi_addr  <= dr_shift_reg[38:32];   // addr (7 bits)
                        dmi_wdata <= dr_shift_reg[31:0];    // data
                    end
                    default: ;
                endcase
            end
            // Lire la réponse DMI (quand ready)
            if (dmi_ready && ir == IR_DMI) begin
                dr_dmi <= {2'b00, dmi_addr, dmi_rdata}; // op=0 (success), data
            end
        end
    end

    assign dmi_busy = (dr_dmi[40:39] != 2'b00) && !dmi_ready;

endmodule

`default_nettype wire
