// ============================================================================
//  sdram_controller.v — Contrôleur SDRAM (accès read/write) pour DE2-115
//
//  S'appuie sur sdram_init.v pour l'initialisation et le refresh.
//  req_pending : latch la requête reçue même si refresh_busy=1.
//  ready : niveau maintenu à 1 jusqu'à la prochaine requête (CDC fiable).
//
//  Interface bus (100 MHz) :
//    req (pulse) / addr[31:0] / wdata / wstrb / ready (level) / rdata
// ============================================================================
`default_nettype none

module sdram_controller #(
    parameter CLK_FREQ_HZ   = 100_000_000,
    parameter CAS_LATENCY   = 2,
    parameter T_RCD_CYCLES  = 3
) (
    input  wire        clk,          // 100 MHz
    input  wire        rstn,

    // Interface bus
    input  wire        req,           // pulse 1 cycle
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output reg         ready,         // niveau : 1 quand terminé, reste à 1 jusqu'à req suivant
    output reg  [31:0] rdata,

    // Ports SDRAM physiques
    output reg  [12:0] DRAM_ADDR,
    output reg  [1:0]  DRAM_BA,
    output reg         DRAM_CAS_N,
    output reg         DRAM_RAS_N,
    output reg         DRAM_WE_N,
    output reg         DRAM_CS_N,
    output reg         DRAM_CKE,
    output reg  [3:0]  DRAM_DQM,
    inout  wire [31:0] DRAM_DQ,

    // Debug (LEDs) : état interne au moment d'un blocage
    output wire [3:0]  dbg_state,
    output wire        dbg_req_pending,
    output wire        dbg_access_active
);

    assign dbg_state         = state;
    assign dbg_req_pending   = req_pending;
    assign dbg_access_active = access_active;

    // ---- Sous-module init + refresh ----
    wire        init_done, refresh_busy;
    wire        init_cmd_valid;
    wire [12:0] init_cmd_addr;
    wire [1:0]  init_cmd_ba;
    wire        init_cmd_cs_n, init_cmd_ras_n, init_cmd_cas_n, init_cmd_we_n;
    wire        init_cmd_cke;

    sdram_init #(.CLK_FREQ_HZ(CLK_FREQ_HZ)) u_init (
        .clk(clk), .rstn(rstn),
        .init_done(init_done),
        .refresh_busy(refresh_busy),
        .cmd_valid(init_cmd_valid),
        .cmd_addr(init_cmd_addr), .cmd_ba(init_cmd_ba),
        .cmd_cs_n(init_cmd_cs_n), .cmd_ras_n(init_cmd_ras_n),
        .cmd_cas_n(init_cmd_cas_n), .cmd_we_n(init_cmd_we_n),
        .cmd_cke(init_cmd_cke)
    );

    // ---- FSM d'accès ----
    // Row-hit : la ligne (row) reste ouverte entre deux accès ; PRECHARGE seulement
    // au changement de ligne, ACTIVATE seulement si aucune ligne ouverte.
    localparam S_IDLE      = 4'd0;
    localparam S_PRE       = 4'd1;  // PRECHARGE (changement de ligne)
    localparam S_TRCD      = 4'd2;  // attente tRCD après ACTIVATE
    localparam S_READ      = 4'd3;
    localparam S_READ_WAIT = 4'd4;
    localparam S_WRITE     = 4'd5;

    reg [3:0]  state;
    reg [31:0] timer;

    // Ligne actuellement ouverte dans la SDRAM
    reg        row_open;
    reg [12:0] open_row;
    reg [1:0]  open_bank;

    // Latch de requête : req_pending = 1 si une requête est en file ou en cours.
    // Les registres *_pend forment une file de profondeur 1 : addr_lat (accès en
    // cours) n'est jamais modifié pendant un accès — il est chargé depuis *_pend
    // uniquement au départ depuis S_IDLE.
    reg        req_pending;
    reg [31:0] addr_pend, wdata_pend;
    reg [3:0]  wstrb_pend;
    reg [31:0] addr_lat;
    reg [31:0] wdata_lat;
    reg [3:0]  wstrb_lat;

    wire [12:0] row_addr = addr_lat[24:12];
    wire [1:0]  bank_sel = addr_lat[26:25];
    wire [9:0]  col_addr = addr_lat[11:2];  // 10 bits colonne (32-bit bus)
    // A10=0 : pas d'auto-precharge, la ligne reste ouverte (row-hit)
    wire [12:0] col_np   = {3'b0, col_addr};
    // Adresse de la requête en file (utilisée pour les commandes émises depuis
    // S_IDLE, car addr_lat n'est chargé qu'au même front)
    wire [12:0] row_pend = addr_pend[24:12];
    wire [1:0]  bank_pend = addr_pend[26:25];
    wire [9:0]  col_pend = addr_pend[11:2];
    wire [12:0] col_pend_np = {3'b0, col_pend};

    reg [31:0] dq_out;
    reg        dq_oe;
    assign DRAM_DQ = dq_oe ? dq_out : 32'hZZZZ_ZZZZ;

    // Accès actif quand init terminée et pas de refresh en cours
    wire access_active = init_done && !refresh_busy;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            timer <= 0;
            ready <= 0;
            rdata <= 0;
            req_pending <= 0;
            row_open <= 0; open_row <= 0; open_bank <= 0;
            addr_pend <= 0; wdata_pend <= 0; wstrb_pend <= 0;
            addr_lat <= 0; wdata_lat <= 0; wstrb_lat <= 0;
            dq_out <= 0; dq_oe <= 0;
            DRAM_ADDR <= 0; DRAM_BA <= 0;
            DRAM_CAS_N <= 1; DRAM_RAS_N <= 1; DRAM_WE_N <= 1;
            DRAM_CS_N <= 1; DRAM_CKE <= 0; DRAM_DQM <= 4'hF;
        end else begin
            // Latch la requête dans la file d'attente (profondeur 1).
            // Pendant un refresh ou un accès en cours, addr_lat (accès courant)
            // n'est PAS touché : la requête en file est chargée au départ depuis
            // S_IDLE. Si la file est pleine, l'impulsion est perdue mais le
            // watchdog de sdram_bus_if la réémet (réémission niveau).
            if (req && !req_pending) begin
                req_pending <= 1;
                addr_pend   <= addr;
                wdata_pend  <= wdata;
                wstrb_pend  <= wstrb;
            end

            // Par défaut, les signaux de commande viennent de l'init
            if (init_cmd_valid) begin
                DRAM_ADDR  <= init_cmd_addr;
                DRAM_BA    <= init_cmd_ba;
                DRAM_CS_N  <= init_cmd_cs_n;
                DRAM_RAS_N <= init_cmd_ras_n;
                DRAM_CAS_N <= init_cmd_cas_n;
                DRAM_WE_N  <= init_cmd_we_n;
                DRAM_CKE   <= init_cmd_cke;
            end

            // Un refresh auto ferme la ligne ouverte → on oublie le row-hit
            if (!access_active) row_open <= 0;

            if (access_active) begin
                case (state)
                    S_IDLE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        dq_oe <= 0; DRAM_DQM <= 4'hF;
                        if (req_pending) begin
                            // Charge l'accès en file dans les registres actifs
                            addr_lat  <= addr_pend;
                            wdata_lat <= wdata_pend;
                            wstrb_lat <= wstrb_pend;
                            timer <= 0;
                            if (row_open && open_bank == bank_pend && open_row == row_pend) begin
                                // ROW-HIT : commande READ/WRITE directe, sans ACTIVATE
                                if (wstrb_pend != 0) begin
                                    state <= S_WRITE;
                                    DRAM_CS_N <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 0;
                                    DRAM_ADDR <= col_pend_np; DRAM_BA <= bank_pend;
                                    DRAM_DQM  <= ~wstrb_pend;
                                    dq_out    <= wdata_pend;
                                    dq_oe     <= 1;
                                end else begin
                                    state <= S_READ;
                                    DRAM_CS_N <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 1;
                                    DRAM_ADDR <= col_pend_np; DRAM_BA <= bank_pend;
                                    DRAM_DQM  <= 4'h0;
                                    dq_oe     <= 0;
                                end
                            end else if (row_open) begin
                                // Changement de ligne : PRECHARGE ALL d'abord
                                state <= S_PRE;
                                row_open <= 0;
                                DRAM_CS_N <= 0; DRAM_RAS_N <= 0; DRAM_CAS_N <= 1; DRAM_WE_N <= 0;
                                DRAM_ADDR <= 13'b1_0000_0000_0000; // A10=1
                            end else begin
                                // ACTIVATE de la ligne de la requête en file
                                state <= S_TRCD;
                                row_open  <= 1;
                                open_row  <= row_pend;
                                open_bank <= bank_pend;
                                DRAM_CS_N <= 0; DRAM_RAS_N <= 0; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                                DRAM_ADDR <= row_pend;
                                DRAM_BA   <= bank_pend;
                            end
                        end
                    end

                    S_PRE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        if (timer >= 2) begin   // tRP = 3 cycles
                            timer <= 0;
                            state <= S_TRCD;
                            row_open  <= 1;
                            open_row  <= row_pend;
                            open_bank <= bank_pend;
                            DRAM_CS_N <= 0; DRAM_RAS_N <= 0; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                            DRAM_ADDR <= row_pend;
                            DRAM_BA   <= bank_pend;
                        end else timer <= timer + 1;
                    end

                    S_TRCD: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1;
                        if (timer >= T_RCD_CYCLES - 1) begin
                            timer <= 0;
                            if (wstrb_lat != 0) begin
                                state <= S_WRITE;
                                DRAM_CS_N  <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 0;
                                DRAM_ADDR  <= col_np;
                                DRAM_BA    <= bank_sel;
                                DRAM_DQM   <= ~wstrb_lat;
                                dq_out     <= wdata_lat;
                                dq_oe      <= 1;
                            end else begin
                                state <= S_READ;
                                DRAM_CS_N  <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 1;
                                DRAM_ADDR  <= col_np;
                                DRAM_BA    <= bank_sel;
                                DRAM_DQM   <= 4'h0;
                                dq_oe      <= 0;
                            end
                        end else timer <= timer + 1;
                    end

                    S_READ: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        dq_oe <= 0;
                        state <= S_READ_WAIT;
                        timer <= 0;
                    end

                    S_READ_WAIT: begin
                        if (timer >= CAS_LATENCY - 1) begin
                            rdata <= DRAM_DQ;
                            ready <= 1;          // niveau, reste à 1 jusqu'à la prochaine req
                            req_pending <= 0;
                            state <= S_IDLE;
                            DRAM_DQM <= 4'hF;
                        end else timer <= timer + 1;
                    end

                    S_WRITE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        dq_oe <= 0; DRAM_DQM <= 4'hF;
                        ready <= 1;              // niveau
                        req_pending <= 0;
                        state <= S_IDLE;
                    end

                    default: state <= S_IDLE;
                endcase
            end

            // Efface ready quand une nouvelle requête est latchée
            if (req && !req_pending) ready <= 0;
        end
    end

endmodule
`default_nettype wire
