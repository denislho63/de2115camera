// ============================================================================
//  sdram_init.v — Séquence d'initialisation et refresh périodique SDRAM
//
//  Séquence init :
//    1. Attente 200 µs, CKE=1
//    2. PRECHARGE ALL
//    3. AUTO REFRESH #1 (tRFC)
//    4. AUTO REFRESH #2 (tRFC)
//    5. LOAD MODE REGISTER (CL=2, BL=1) — 0x022
//    6. init_done=1 → refresh périodique toutes les 7 µs (tREFI = 7,8 µs)
// ============================================================================
`default_nettype none

module sdram_init #(
    parameter CLK_FREQ_HZ   = 100_000_000,
    parameter REFRESH_US    = 7,   // tREFI = 7,8 µs (64 ms / 8192 rows) — 15 µs dépassait la rétention
    parameter T_RP_CYCLES   = 3,
    parameter T_RFC_CYCLES  = 7,
    parameter T_MRD_CYCLES  = 3
) (
    input  wire        clk,          // 100 MHz
    input  wire        rstn,

    output reg         init_done,
    output reg         refresh_busy,

    output reg         cmd_valid,
    output reg  [12:0] cmd_addr,
    output reg  [1:0]  cmd_ba,
    output reg         cmd_cs_n,
    output reg         cmd_ras_n,
    output reg         cmd_cas_n,
    output reg         cmd_we_n,
    output reg         cmd_cke
);

    localparam INIT_WAIT_CYCLES = (CLK_FREQ_HZ / 1_000_000) * 200;   // 20000
    localparam REFRESH_CYCLES   = (CLK_FREQ_HZ / 1_000_000) * REFRESH_US; // 1500

    // États init
    localparam S_WAIT  = 4'd0;
    localparam S_PRE   = 4'd1;  // PRECHARGE ALL émis, attente tRP
    localparam S_REF1  = 4'd2;  // AUTO REFRESH #1 émis, attente tRFC
    localparam S_REF2  = 4'd3;  // AUTO REFRESH #2 émis, attente tRFC
    localparam S_MRS   = 4'd4;  // LOAD MODE REGISTER émis, attente tMRD
    // États refresh périodique
    localparam S_RFC   = 4'd5;  // AUTO REFRESH périodique, attente tRFC
    localparam S_DONE  = 4'd6;  // idle, init_done=1

    reg [3:0]  state;
    reg [31:0] timer;
    reg [31:0] refresh_counter;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_WAIT;
            timer <= 0;
            refresh_counter <= 0;
            init_done <= 0;
            refresh_busy <= 0;
            cmd_valid <= 0;
            cmd_addr <= 0; cmd_ba <= 0;
            cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
            cmd_cke <= 0;
        end else begin
            cmd_valid <= 0;

            case (state)
                // ---- 1. Attente 200 µs avec CKE=1 ----
                S_WAIT: begin
                    cmd_cke <= 1;
                    if (timer >= INIT_WAIT_CYCLES) begin
                        timer <= 0; state <= S_PRE;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 1; cmd_we_n <= 0;
                        cmd_addr <= 13'b1_0000_0000_0000; // A10=1 PRECHARGE ALL
                    end else timer <= timer + 1;
                end

                // ---- 2. Attente tRP après PRECHARGE, puis AUTO REFRESH #1 ----
                S_PRE: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_we_n <= 1;
                    if (timer >= T_RP_CYCLES) begin
                        timer <= 0; state <= S_REF1;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 1;
                    end else timer <= timer + 1;
                end

                // ---- 3. Attente tRFC après REF#1, puis AUTO REFRESH #2 ----
                S_REF1: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0; state <= S_REF2;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 1;
                    end else timer <= timer + 1;
                end

                // ---- 4. Attente tRFC après REF#2, puis LOAD MODE REGISTER ----
                S_REF2: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0; state <= S_MRS;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 0;
                        cmd_addr <= 13'b0_0000_0010_0010; // 0x022: CL=2, BL=1
                    end else timer <= timer + 1;
                end

                // ---- 5. Attente tMRD après MRS, puis DONE ----
                S_MRS: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
                    if (timer >= T_MRD_CYCLES) begin
                        timer <= 0;
                        state <= S_DONE;
                        init_done <= 1;
                    end else timer <= timer + 1;
                end

                // ---- 6. Refresh périodique ----
                S_RFC: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        refresh_busy <= 0;
                        state <= S_DONE;
                    end else timer <= timer + 1;
                end

                // ---- 7. Idle : init_done=1, refresh périodique ----
                S_DONE: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
                    if (refresh_counter >= REFRESH_CYCLES) begin
                        refresh_counter <= 0;
                        refresh_busy <= 1;
                        state <= S_RFC;
                        timer <= 0;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 1;
                        cmd_addr <= 0; cmd_ba <= 0;
                    end else begin
                        refresh_counter <= refresh_counter + 1;
                    end
                end

                default: state <= S_WAIT;
            endcase
        end
    end

endmodule
`default_nettype wire
