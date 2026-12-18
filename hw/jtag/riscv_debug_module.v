// ============================================================================
//  riscv_debug_module.v — Debug Module (DM) conforme RISC-V Debug Spec v0.13
//
//  Registres DM (adressés via DMI, abits=7 → 128 registres max) :
//    0x00 data0        : registre de données 0
//    0x01 data1        : registre de données 1
//    0x04 dmcontrol    : contrôle du DM (haltreq, resumereq, ackhavereset)
//    0x05 dmstatus     : statut (halted, running, allhavereset)
//    0x10 abstracts    : registre abstract command
//    0x11 command      : commande abstraite (access register, access memory)
//    0x16 abstractauto : auto-exécution
//    0x17 progbuf0..15  : buffer de programme (16 registres)
//    0x20 sbcs         : System Bus Access Control/Status
//    0x38 sbaddress0..3 : adresse bus système
//    0x40 sbdata0..3    : données bus système
//
//  Ce module contrôle le PicoRV32 :
//    - haltreq → met le CPU en pause (via cpu_halt)
//    - resumereq → reprend l'exécution
//    - progbuf → exécute des instructions depuis le buffer
//    - sbaccess → accès mémoire via le bus système (quand CPU halted)
// ============================================================================

`default_nettype none

module riscv_debug_module (
    input  wire        clk,           // horloge système (tck ou cpu_clk)
    input  wire        rstn,

    // Interface DMI (depuis le DTM)
    input  wire [6:0]  dmi_addr,
    input  wire [31:0] dmi_wdata,
    input  wire [1:0]  dmi_op,       // 0=NOP, 1=READ, 2=WRITE
    output reg  [31:0] dmi_rdata,
    output reg         dmi_ready,

    // Contrôle du CPU PicoRV32
    output reg         cpu_halt_req,   // demande de halt
    input  wire        cpu_halted,   // CPU est halted
    output reg         cpu_resume_req, // demande de reprise
    output reg         cpu_reset_req,  // reset du CPU
    input  wire [31:0] cpu_pc,       // PC actuel (pour debug)

    // Bus système pour accès mémoire (quand CPU halted)
    output reg         sb_req,
    output reg  [31:0] sb_addr,
    output reg  [31:0] sb_wdata,
    output reg  [3:0]  sb_wstrb,
    output reg         sb_we,
    input  wire        sb_ready,
    input  wire [31:0] sb_rdata
);

    // ---- Registres du DM ----
    reg [31:0] data0, data1, data2, data3;
    reg [31:0] dmcontrol;
    reg [31:0] dmstatus;
    reg [31:0] abstractcs;
    reg [31:0] command;
    reg [31:0] progbuf [0:15];
    reg [31:0] sbcs;
    reg [31:0] sbaddress0;
    reg [31:0] sbdata0;

    // dmcontrol fields
    // [0] haltreq, [1] resumereq, [2] hartreset, [3] ackhavereset,
    // [4] hasel, [26:10] hartsel, [27] hartsello...
    wire haltreq   = dmcontrol[0];
    wire resumereq = dmcontrol[1];

    // dmstatus fields
    // [0] impebreak, [3] allhavereset, [4] anyhavereset,
    // [5] allresumeack, [6] anyresumeack, [7] allnonexistent,
    // [8] anynonexistent, [9] allunavail, [10] anyunavail,
    // [11] allrunning, [12] anyrunning, [13] allhalted, [14] anyhalted,
    // [15] authenticated, [16] authbusy, [17] hasresethaltreq,
    // [18] devtreevalid, [31:28] version (0x2 = v1.0)

    // FSM pour les accès DMI
    localparam S_IDLE = 0, S_READ = 1, S_WRITE = 2, S_BUS = 3;
    reg [1:0] state;
    integer i;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE; dmi_ready <= 1;
            data0 <= 0; data1 <= 0; data2 <= 0; data3 <= 0;
            dmcontrol <= 0; dmstatus <= 32'h00B00000; // version=2 (v1.0)
            abstractcs <= 32'h0800_0001; // progbufsize=8? cmderr=0
            command <= 0;
            sbcs <= 32'h0400_0000; // sbversion=1
            sbaddress0 <= 0; sbdata0 <= 0;
            for (i = 0; i < 16; i = i + 1) progbuf[i] <= 0;
            cpu_halt_req <= 0; cpu_resume_req <= 0; cpu_reset_req <= 0;
            sb_req <= 0; sb_addr <= 0; sb_wdata <= 0; sb_wstrb <= 0; sb_we <= 0;
            dmi_rdata <= 0;
        end else begin
            dmi_ready <= 0;
            cpu_halt_req <= 0;
            cpu_resume_req <= 0;

            // Mise à jour du statut
            dmstatus[13] <= cpu_halted;        // allhalted
            dmstatus[14] <= cpu_halted;        // anyhalted
            dmstatus[11] <= !cpu_halted;        // allrunning
            dmstatus[12] <= !cpu_halted;        // anyrunning

            case (state)
                S_IDLE: begin
                    dmi_ready <= 1;
                    if (dmi_op == 2'b01) begin // READ
                        state <= S_READ;
                        dmi_ready <= 0;
                    end else if (dmi_op == 2'b10) begin // WRITE
                        state <= S_WRITE;
                        dmi_ready <= 0;
                    end
                end

                S_READ: begin
                    case (dmi_addr[6:0])
                        7'h00: dmi_rdata <= data0;
                        7'h01: dmi_rdata <= data1;
                        7'h02: dmi_rdata <= data2;
                        7'h03: dmi_rdata <= data3;
                        7'h04: dmi_rdata <= dmcontrol;
                        7'h05: dmi_rdata <= dmstatus;
                        7'h10: dmi_rdata <= abstractcs;
                        7'h11: dmi_rdata <= command;
                        7'h16: dmi_rdata <= 32'h0; // abstractauto
                        7'h17: dmi_rdata <= progbuf[dmi_addr[3:0]];
                        7'h20: dmi_rdata <= sbcs;
                        7'h38: dmi_rdata <= sbaddress0;
                        7'h40: dmi_rdata <= sbdata0;
                        default: dmi_rdata <= 32'h0;
                    endcase
                    dmi_ready <= 1;
                    state <= S_IDLE;
                end

                S_WRITE: begin
                    case (dmi_addr[6:0])
                        7'h00: data0 <= dmi_wdata;
                        7'h01: data1 <= dmi_wdata;
                        7'h04: begin
                            dmcontrol <= dmi_wdata;
                            // Appliquer haltreq/resumereq
                            if (dmi_wdata[0]) cpu_halt_req <= 1;
                            if (dmi_wdata[1]) cpu_resume_req <= 1;
                            if (dmi_wdata[2]) cpu_reset_req <= 1;
                        end
                        7'h10: abstractcs <= dmi_wdata;
                        7'h11: command <= dmi_wdata;
                        7'h17: progbuf[dmi_addr[3:0]] <= dmi_wdata;
                        7'h20: sbcs <= dmi_wdata;
                        7'h38: sbaddress0 <= dmi_wdata;
                        7'h40: begin
                            sbdata0 <= dmi_wdata;
                            // Lancer un accès bus système en écriture
                            sb_req <= 1; sb_addr <= sbaddress0;
                            sb_wdata <= dmi_wdata; sb_wstrb <= 4'hF; sb_we <= 1;
                            state <= S_BUS;
                        end
                        default: ;
                    endcase
                    if (dmi_addr[6:0] != 7'h40) begin
                        dmi_ready <= 1;
                        state <= S_IDLE;
                    end
                end

                S_BUS: begin
                    if (sb_ready) begin
                        sb_req <= 0; sb_we <= 0;
                        if (!sb_we) sbdata0 <= sb_rdata; // lecture
                        dmi_ready <= 1;
                        state <= S_IDLE;
                    end
                end
            endcase
        end
    end

endmodule

`default_nettype wire
