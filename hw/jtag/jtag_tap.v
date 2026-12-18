// ============================================================================
//  jtag_tap.v — JTAG Test Access Port (TAP) Controller IEEE 1149.1
//  conforme RISC-V Debug Spec v0.13 pour le DTM.
//
//  États gérés : Test-Logic-Reset, Run-Test-Idle, Select-DR-Scan,
//  Capture-DR, Shift-DR, Exit1-DR, Pause-DR, Exit2-DR, Update-DR,
//  Select-IR-Scan, Capture-IR, Shift-IR, Exit1-IR, Pause-IR, Exit2-IR, Update-IR
// ============================================================================

`default_nettype none

module jtag_tap (
    // Pins JTAG externes
    input  wire        tck,       // Test Clock
    input  wire        tms,       // Test Mode Select
    input  wire        tdi,       // Test Data In
    output wire        tdo,       // Test Data Out
    input  wire        trst_n,    // Test Reset (optionnel, actif bas)

    // Interface vers le DTM (clock = tck)
    output reg  [4:0]   ir_value,      // instruction sélectionnée
    output reg         ir_update,     // pulse: nouvelle instruction validée
    output reg         dr_capture,    // pulse: capture DR
    output reg         dr_shift,      // pulse: shift DR
    output reg         dr_update,     // pulse: update DR
    input  wire [31:0] dr_in,         // données entrantes (du registre DR sélectionné)
    output reg  [31:0] dr_out,        // données sortantes (vers le registre DR)
    input  wire        dr_shift_out   // bit sortant du DR en shift
);

    // États du TAP (IEEE 1149.1)
    localparam TLR=0, RTI=1, SEL_DR=2, CAP_DR=3, SH_DR=4, EX1_DR=5,
               PA_DR=6, EX2_DR=7, UPD_DR=8, SEL_IR=9, CAP_IR=10,
               SH_IR=11, EX1_IR=12, PA_IR=13, EX2_IR=14, UPD_IR=15;

    reg [3:0] state, next_state;
    reg [4:0] ir_reg;       // registre d'instruction (5 bits min. requis par RISC-V)
    reg       tdo_reg;
    reg       tdo_oe;

    assign tdo = tdo_oe ? tdo_reg : 1'bz;

    // FSM du TAP
    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) state <= TLR;
        else state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            TLR:     next_state = tms ? TLR : RTI;
            RTI:     next_state = tms ? SEL_DR : RTI;
            SEL_DR:  next_state = tms ? SEL_IR : CAP_DR;
            CAP_DR:  next_state = tms ? EX1_DR : SH_DR;
            SH_DR:   next_state = tms ? EX1_DR : SH_DR;
            EX1_DR:  next_state = tms ? UPD_DR : PA_DR;
            PA_DR:   next_state = tms ? EX2_DR : PA_DR;
            EX2_DR:  next_state = tms ? UPD_DR : SH_DR;
            UPD_DR:  next_state = tms ? SEL_DR : RTI;
            SEL_IR:  next_state = tms ? TLR : CAP_IR;
            CAP_IR:  next_state = tms ? EX1_IR : SH_IR;
            SH_IR:   next_state = tms ? EX1_IR : SH_IR;
            EX1_IR:  next_state = tms ? UPD_IR : PA_IR;
            PA_IR:   next_state = tms ? EX2_IR : PA_IR;
            EX2_IR:  next_state = tms ? UPD_IR : SH_IR;
            UPD_IR:  next_state = tms ? SEL_DR : RTI;
        endcase
    end

    // Signaux de contrôle (pulses)
    always @(posedge tck or negedge trst_n) begin
        if (!trst_n) begin
            ir_update <= 0; dr_capture <= 0; dr_shift <= 0; dr_update <= 0;
            ir_reg <= 5'b00001;  // IDCODE par défaut (requis par RISC-V)
            ir_value <= 5'b00001;
        end else begin
            ir_update <= 0; dr_capture <= 0; dr_shift <= 0; dr_update <= 0;
            case (state)
                CAP_IR:  ir_reg <= 5'b00001;       // IDCODE
                SH_IR:   ir_reg <= {tdi, ir_reg[4:1]};
                UPD_IR: begin ir_value <= ir_reg; ir_update <= 1; end
                CAP_DR:  dr_capture <= 1;
                SH_DR:   dr_shift <= 1;
                UPD_DR:  dr_update <= 1;
            endcase
        end
    end

    // TDO mux — dépend de l'état
    always @(*) begin
        case (state)
            SH_DR:  begin tdo_reg = dr_shift_out; tdo_oe = 1; end
            SH_IR:  begin tdo_reg = ir_reg[0];    tdo_oe = 1; end
            default: begin tdo_reg = 1'b0;          tdo_oe = 0; end
        endcase
    end

    // Shift du DR externe géré par le DTM
    // dr_out est le registre DR qui shift vers TDO

endmodule

`default_nettype wire
