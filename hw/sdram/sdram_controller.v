// ============================================================================
//  sdram_controller.v — Contrôleur SDRAM pour Terasic DE2-115
//
//  Puce : ISSI IS42S16160 (2 × 16 bits = 32 bits, 32 Mo, 4 banks)
//  Fréquence : 100 MHz (sdram_clk), horloge DRAM_CLK = sdram_clk (phase 0°)
//
//  Interface côté bus système (clk_cpu = 50 MHz) :
//    - req       : demande d'accès (1 = read, wstrb != 0 = write)
//    - addr      : adresse 32 bits (espace 0x1000_0000..0x11FF_FFFF mappé)
//    - wdata     : données d'écriture
//    - wstrb     : masque d'octets (4 bits)
//    - ready     : accès terminé (1 cycle)
//    - rdata     : données lues
//
//  Ports SDRAM physiques :
//    DRAM_ADDR[12:0], DRAM_BA[1:0], DRAM_DQ[31:0] (inout),
//    DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N, DRAM_CKE, DRAM_DQM[3:0]
//
//  Séquence d'init (power-up) :
//    1. Attente 200 µs (CKE=0)
//    2. PRECHARGE ALL (RAS=0, CAS=1, WE=0, A10=1)
//    3. AUTO REFRESH × 2 (RAS=0, CAS=0, WE=1)
//    4. LOAD MODE REGISTER (RAS=0, CAS=0, WE=0, BA=0, A=0x022 → CL=2, burst=1)
//    5. Mode normal : READ/WRITE avec auto-precharge (A10=1)
//
//  Refresh périodique : AUTO REFRESH toutes les 15.625 µs (64 ms / 4096 rows)
// ============================================================================
`default_nettype none

module sdram_controller #(
    parameter CLK_FREQ_HZ   = 100_000_000,   // 100 MHz
    parameter REFRESH_US    = 15,            // période refresh en µs (64ms/4096 = 15.625µs)
    parameter T_RP_CYCLES   = 3,              // RAS precharge time (3 cycles @ 100MHz = 30ns > 20ns)
    parameter T_RFC_CYCLES  = 7,              // auto refresh cycle (70ns → 7 cycles)
    parameter T_MRD_CYCLES  = 3,              // mode register set (3 cycles)
    parameter T_RCD_CYCLES  = 3,              // RAS to CAS delay (3 cycles)
    parameter CAS_LATENCY   = 2               // CL=2
) (
    input  wire        clk,          // 100 MHz (sdram_clk)
    input  wire        rstn,

    // Interface bus système (asynchrone côté 50 MHz, handshake ready)
    input  wire        req,
    input  wire [31:0] addr,         // adresse dans l'espace SDRAM (0x1000_0000..)
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,        // 0 = read, != 0 = write
    output reg         ready,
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
    inout  wire [31:0] DRAM_DQ
);

    // -----------------------------------------------------------------------
    // Constantes de timing
    // -----------------------------------------------------------------------
    localparam INIT_WAIT_CYCLES = (CLK_FREQ_HZ / 1_000_000) * 200;  // 200 µs = 20000 cycles @ 100MHz
    localparam REFRESH_CYCLES   = (CLK_FREQ_HZ / 1_000_000) * REFRESH_US; // ~1562 cycles @ 100MHz

    // -----------------------------------------------------------------------
    // États de la FSM
    // -----------------------------------------------------------------------
    localparam S_INIT_WAIT   = 4'd0;
    localparam S_INIT_PRE    = 4'd1;
    localparam S_INIT_TRP    = 4'd2;
    localparam S_INIT_REF1   = 4'd3;
    localparam S_INIT_RFC1   = 4'd4;
    localparam S_INIT_REF2   = 4'd5;
    localparam S_INIT_RFC2   = 4'd6;
    localparam S_INIT_MRS    = 4'd7;
    localparam S_INIT_MRD    = 4'd8;
    localparam S_IDLE        = 4'd9;
    localparam S_ACTIVATE    = 4'd10;
    localparam S_TRCD       = 4'd11;
    localparam S_READ       = 4'd12;
    localparam S_READ_WAIT  = 4'd13;
    localparam S_WRITE      = 4'd14;
    localparam S_PRECHARGE  = 4'd15;

    reg [3:0]  state;
    reg [31:0] timer;
    reg [31:0] refresh_counter;

    // Adresse décodée : row[24:12], col[11:3], bank[2:1], byte/word[?]
    // addr SDRAM = addr[26:0] (32 Mo = 2^25 octets, mais bus 32 bits → 2^23 mots)
    // Mapping : A[12:0] = row/col, BA[1:0] = bank
    //   row  = addr[24:12]  (13 bits)
    //   bank = addr[26:25]   (2 bits → 4 banks)
    //   col  = addr[11:3]    (9 bits, burst=1 → A0..A8 + A10 pour auto-precharge)
    wire [12:0] row_addr = addr[24:12];
    wire [1:0]  bank_sel = addr[26:25];
    wire [8:0]  col_addr = addr[11:3];

    // Buffer de données bidirectionnel
    reg [31:0] dq_out;
    reg        dq_oe;
    assign DRAM_DQ = dq_oe ? dq_out : 32'hZZZZ_ZZZZ;

    // -----------------------------------------------------------------------
    // FSM principale
    // -----------------------------------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state            <= S_INIT_WAIT;
            timer            <= 0;
            refresh_counter  <= 0;
            ready            <= 0;
            rdata            <= 0;
            DRAM_ADDR        <= 0;
            DRAM_BA          <= 0;
            DRAM_CAS_N       <= 1;
            DRAM_RAS_N       <= 1;
            DRAM_WE_N        <= 1;
            DRAM_CS_N        <= 1;
            DRAM_CKE         <= 0;
            DRAM_DQM         <= 4'hF;
            dq_out           <= 0;
            dq_oe            <= 0;
        end else begin
            ready <= 0;  // ready est un pulse de 1 cycle

            // Gestion du refresh périodique
            if (refresh_counter >= REFRESH_CYCLES) begin
                refresh_counter <= 0;
                // Si on est idle, lancer un auto-refresh
                if (state == S_IDLE) begin
                    state <= S_INIT_REF1;  // réutilise l'état refresh
                    timer <= 0;
                    DRAM_CS_N  <= 0;
                    DRAM_RAS_N <= 0;
                    DRAM_CAS_N <= 0;
                    DRAM_WE_N  <= 1;
                    DRAM_ADDR  <= 0;
                    DRAM_BA    <= 0;
                end
            end else begin
                refresh_counter <= refresh_counter + 1;
            end

            case (state)
                // ---- Attente 200 µs après power-up ----
                S_INIT_WAIT: begin
                    DRAM_CKE <= 1;
                    if (timer >= INIT_WAIT_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_PRE;
                        // PRECHARGE ALL : CS=0, RAS=0, CAS=1, WE=0, A10=1
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 1;
                        DRAM_WE_N  <= 0;
                        DRAM_ADDR  <= 13'b0_1000_0000_0000; // A10=1
                        DRAM_BA    <= 0;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // ---- tRP après PRECHARGE ----
                S_INIT_PRE: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_WE_N <= 1;
                    if (timer >= T_RP_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_REF1;
                        // AUTO REFRESH #1
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 0;
                        DRAM_WE_N  <= 1;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // ---- tRFC après REFRESH #1 ----
                S_INIT_TRP: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_REF2;
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 0;
                        DRAM_WE_N  <= 1;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_REF1: begin
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_REF2;
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 0;
                        DRAM_WE_N  <= 1;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_RFC1: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_MRS;
                        // LOAD MODE REGISTER : BA=0, A=0x022 (CL=2, burst length=1, sequential)
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 0;
                        DRAM_WE_N  <= 0;
                        DRAM_ADDR  <= 13'b0_0000_0010_0010; // 0x022
                        DRAM_BA    <= 0;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_REF2: begin
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        state <= S_INIT_MRS;
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 0;
                        DRAM_WE_N  <= 0;
                        DRAM_ADDR  <= 13'b0_0000_0010_0010;
                        DRAM_BA    <= 0;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_RFC2: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        state <= S_IDLE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_MRS: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                    if (timer >= T_MRD_CYCLES) begin
                        timer <= 0;
                        state <= S_IDLE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_INIT_MRD: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1;
                    if (timer >= T_MRD_CYCLES) begin
                        timer <= 0;
                        state <= S_IDLE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // ---- IDLE : attend une requête ou un refresh ----
                S_IDLE: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                    dq_oe <= 0;
                    if (req) begin
                        state <= S_ACTIVATE;
                        timer <= 0;
                        // ACTIVATE : CS=0, RAS=0, CAS=1, WE=1, addr=row, BA=bank
                        DRAM_CS_N  <= 0;
                        DRAM_RAS_N <= 0;
                        DRAM_CAS_N <= 1;
                        DRAM_WE_N  <= 1;
                        DRAM_ADDR  <= row_addr;
                        DRAM_BA    <= bank_sel;
                    end
                end

                // ---- tRCD après ACTIVATE ----
                S_ACTIVATE: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1;
                    if (timer >= T_RCD_CYCLES - 1) begin
                        timer <= 0;
                        if (wstrb != 0) begin
                            state <= S_WRITE;
                            // WRITE avec auto-precharge : CS=0, RAS=1, CAS=0, WE=0, A10=1
                            DRAM_CS_N  <= 0;
                            DRAM_RAS_N <= 1;
                            DRAM_CAS_N <= 0;
                            DRAM_WE_N  <= 0;
                            DRAM_ADDR  <= {1'b1, 3'b0, col_addr}; // A10=1 (auto-precharge), col dans A8..A0
                            DRAM_BA    <= bank_sel;
                            DRAM_DQM   <= ~wstrb;  // masque inversé (0 = octet actif)
                            dq_out     <= wdata;
                            dq_oe      <= 1;
                        end else begin
                            state <= S_READ;
                            // READ avec auto-precharge : CS=0, RAS=1, CAS=0, WE=1, A10=1
                            DRAM_CS_N  <= 0;
                            DRAM_RAS_N <= 1;
                            DRAM_CAS_N <= 0;
                            DRAM_WE_N  <= 1;
                            DRAM_ADDR  <= {1'b1, 3'b0, col_addr};
                            DRAM_BA    <= bank_sel;
                            DRAM_DQM   <= 4'h0;
                            dq_oe      <= 0;
                        end
                    end else begin
                        timer <= timer + 1;
                    end
                end

                S_TRCD: begin
                    DRAM_CS_N <= 1;
                    if (timer >= T_RCD_CYCLES - 1) begin
                        timer <= 0;
                        if (wstrb != 0) begin
                            state <= S_WRITE;
                            DRAM_CS_N  <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 0;
                            DRAM_ADDR  <= {1'b1, 3'b0, col_addr};
                            DRAM_BA    <= bank_sel;
                            DRAM_DQM   <= ~wstrb;
                            dq_out     <= wdata;
                            dq_oe      <= 1;
                        end else begin
                            state <= S_READ;
                            DRAM_CS_N  <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 1;
                            DRAM_ADDR  <= {1'b1, 3'b0, col_addr};
                            DRAM_BA    <= bank_sel;
                            DRAM_DQM   <= 4'h0;
                            dq_oe      <= 0;
                        end
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // ---- READ : données disponibles après CAS_LATENCY ----
                S_READ: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                    dq_oe <= 0;
                    state <= S_READ_WAIT;
                    timer <= 0;
                end

                S_READ_WAIT: begin
                    if (timer >= CAS_LATENCY - 1) begin
                        rdata <= DRAM_DQ;
                        ready <= 1;
                        state <= S_IDLE;
                        DRAM_DQM <= 4'hF;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // ---- WRITE : auto-precharge lance le cycle, on attend tRP ----
                S_WRITE: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                    dq_oe <= 0;
                    DRAM_DQM <= 4'hF;
                    ready <= 1;
                    state <= S_IDLE;
                end

                // ---- PRECHARGE (si utilisé séparément) ----
                S_PRECHARGE: begin
                    DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                    dq_oe <= 0;
                    if (timer >= T_RP_CYCLES) begin
                        state <= S_IDLE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
