// ============================================================================
//  sdram_controller.v — Contrôleur SDRAM (accès read/write) pour DE2-115
//
//  S'appuie sur sdram_init.v pour l'initialisation et le refresh.
//  Quand init_done=1 et pas de refresh en cours, gère les accès :
//    ACTIVATE → READ/WRITE (auto-precharge) → retour IDLE
//
//  Interface bus système (100 MHz) :
//    req / addr[31:0] / wdata / wstrb / ready / rdata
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
    input  wire        req,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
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
    localparam S_IDLE     = 4'd0;
    localparam S_ACTIVATE = 4'd1;
    localparam S_TRCD     = 4'd2;
    localparam S_READ     = 4'd3;
    localparam S_READ_WAIT= 4'd4;
    localparam S_WRITE    = 4'd5;

    reg [3:0]  state;
    reg [31:0] timer;

    wire [12:0] row_addr = addr[24:12];
    wire [1:0]  bank_sel = addr[26:25];
    wire [8:0]  col_addr = addr[11:3];

    reg [31:0] dq_out;
    reg        dq_oe;
    assign DRAM_DQ = dq_oe ? dq_out : 32'hZZZZ_ZZZZ;

    // Mux : init a la priorité sur les signaux de commande DRAM
    wire access_active = init_done && !refresh_busy;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            timer <= 0;
            ready <= 0;
            rdata <= 0;
            dq_out <= 0; dq_oe <= 0;
            DRAM_ADDR <= 0; DRAM_BA <= 0;
            DRAM_CAS_N <= 1; DRAM_RAS_N <= 1; DRAM_WE_N <= 1;
            DRAM_CS_N <= 1; DRAM_CKE <= 0; DRAM_DQM <= 4'hF;
        end else begin
            ready <= 0;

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

            if (access_active) begin
                case (state)
                    S_IDLE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        dq_oe <= 0; DRAM_DQM <= 4'hF;
                        if (req) begin
                            state <= S_ACTIVATE;
                            timer <= 0;
                            // ACTIVATE
                            DRAM_CS_N  <= 0;
                            DRAM_RAS_N <= 0;
                            DRAM_CAS_N <= 1;
                            DRAM_WE_N  <= 1;
                            DRAM_ADDR  <= row_addr;
                            DRAM_BA    <= bank_sel;
                        end
                    end

                    S_ACTIVATE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1;
                        if (timer >= T_RCD_CYCLES - 1) begin
                            timer <= 0;
                            if (wstrb != 0) begin
                                state <= S_WRITE;
                                DRAM_CS_N  <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 0;
                                DRAM_ADDR  <= {1'b1, 3'b0, col_addr}; // A10=1 auto-precharge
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
                        end else timer <= timer + 1;
                    end

                    S_TRCD: begin
                        DRAM_CS_N <= 1;
                        if (timer >= T_RCD_CYCLES - 1) begin
                            timer <= 0;
                            if (wstrb != 0) begin
                                state <= S_WRITE;
                                DRAM_CS_N <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 0;
                                DRAM_ADDR <= {1'b1, 3'b0, col_addr}; DRAM_BA <= bank_sel;
                                DRAM_DQM <= ~wstrb; dq_out <= wdata; dq_oe <= 1;
                            end else begin
                                state <= S_READ;
                                DRAM_CS_N <= 0; DRAM_RAS_N <= 1; DRAM_CAS_N <= 0; DRAM_WE_N <= 1;
                                DRAM_ADDR <= {1'b1, 3'b0, col_addr}; DRAM_BA <= bank_sel;
                                DRAM_DQM <= 4'h0; dq_oe <= 0;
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
                            ready <= 1;
                            state <= S_IDLE;
                            DRAM_DQM <= 4'hF;
                        end else timer <= timer + 1;
                    end

                    S_WRITE: begin
                        DRAM_CS_N <= 1; DRAM_RAS_N <= 1; DRAM_CAS_N <= 1; DRAM_WE_N <= 1;
                        dq_oe <= 0; DRAM_DQM <= 4'hF;
                        ready <= 1;
                        state <= S_IDLE;
                    end

                    default: state <= S_IDLE;
                endcase
            end
        end
    end

endmodule
`default_nettype wire
