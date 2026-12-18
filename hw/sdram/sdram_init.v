// ============================================================================
//  sdram_init.v — Séquence d'initialisation et refresh périodique SDRAM
//
//  Gère :
//    - Attente 200 µs après power-up (CKE=0 puis CKE=1)
//    - PRECHARGE ALL
//    - 2× AUTO REFRESH
//    - LOAD MODE REGISTER (CL=2, BL=1)
//    - Refresh automatique toutes les REFRESH_CYCLES
//
//  Quand init_done=1, le module passe en mode "refresh only" et émet
//  des auto-refresh périodiques. Le contrôleur principal (sdram_controller)
//  prend le contrôle du bus DRAM quand init_done=1 et pas de refresh en cours.
// ============================================================================
`default_nettype none

module sdram_init #(
    parameter CLK_FREQ_HZ   = 100_000_000,
    parameter REFRESH_US    = 15,
    parameter T_RP_CYCLES   = 3,
    parameter T_RFC_CYCLES  = 7,
    parameter T_MRD_CYCLES  = 3
) (
    input  wire        clk,          // 100 MHz
    input  wire        rstn,

    // Indique que l'init est terminée (reste à 1 ensuite)
    output reg         init_done,

    // Indique qu'un refresh est en cours (bloque les accès normaux)
    output reg         refresh_busy,

    // Interface vers le mux DRAM (commandes)
    output reg         cmd_valid,       // 1 = commande valide sur cmd_*
    output reg  [12:0] cmd_addr,
    output reg  [1:0]  cmd_ba,
    output reg         cmd_cs_n,
    output reg         cmd_ras_n,
    output reg         cmd_cas_n,
    output reg         cmd_we_n,
    output reg         cmd_cke
);

    localparam INIT_WAIT_CYCLES = (CLK_FREQ_HZ / 1_000_000) * 200;
    localparam REFRESH_CYCLES   = (CLK_FREQ_HZ / 1_000_000) * REFRESH_US;

    localparam S_WAIT   = 3'd0;
    localparam S_PRE    = 3'd1;
    localparam S_TRP    = 3'd2;
    localparam S_REF1   = 3'd3;
    localparam S_RFC    = 3'd4;
    localparam S_MRS    = 3'd5;
    localparam S_MRD    = 3'd6;
    localparam S_DONE   = 3'd7;

    reg [2:0]  state;
    reg [31:0] timer;
    reg [31:0] refresh_counter;
    reg        do_refresh;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_WAIT;
            timer <= 0;
            refresh_counter <= 0;
            init_done <= 0;
            refresh_busy <= 0;
            do_refresh <= 0;
            cmd_valid <= 0;
            cmd_addr <= 0; cmd_ba <= 0;
            cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
            cmd_cke <= 0;
        end else begin
            cmd_valid <= 0;

            // Refresh périodique après init
            if (init_done) begin
                if (refresh_counter >= REFRESH_CYCLES) begin
                    refresh_counter <= 0;
                    refresh_busy <= 1;
                    do_refresh <= 1;
                    // Lance AUTO REFRESH
                    cmd_valid <= 1;
                    cmd_cs_n  <= 0;
                    cmd_ras_n <= 0;
                    cmd_cas_n <= 0;
                    cmd_we_n  <= 1;
                    cmd_addr  <= 0;
                    cmd_ba    <= 0;
                    state <= S_RFC;
                    timer <= 0;
                end else begin
                    refresh_counter <= refresh_counter + 1;
                    if (do_refresh) begin
                        // Refresh terminé
                        do_refresh <= 0;
                        refresh_busy <= 0;
                        cmd_valid <= 0;
                    end
                end
            end

            case (state)
                S_WAIT: begin
                    cmd_cke <= 1;
                    if (timer >= INIT_WAIT_CYCLES) begin
                        timer <= 0; state <= S_PRE;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 1; cmd_we_n <= 0;
                        cmd_addr <= 13'b0_1000_0000_0000; // A10=1 PRECHARGE ALL
                    end else timer <= timer + 1;
                end

                S_PRE: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_we_n <= 1;
                    if (timer >= T_RP_CYCLES) begin
                        timer <= 0; state <= S_REF1;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 1;
                    end else timer <= timer + 1;
                end

                S_TRP: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0; state <= S_REF1;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 1;
                    end else timer <= timer + 1;
                end

                S_REF1: begin
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0; state <= S_MRS;
                        cmd_valid <= 1;
                        cmd_cs_n <= 0; cmd_ras_n <= 0; cmd_cas_n <= 0; cmd_we_n <= 0;
                        cmd_addr <= 13'b0_0000_0010_0010; // 0x022: CL=2, BL=1
                    end else timer <= timer + 1;
                end

                S_RFC: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1;
                    if (timer >= T_RFC_CYCLES) begin
                        timer <= 0;
                        if (do_refresh) begin
                            do_refresh <= 0;
                            refresh_busy <= 0;
                            state <= S_DONE;
                        end else begin
                            state <= S_MRS;
                        end
                    end else timer <= timer + 1;
                end

                S_MRS: begin
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
                    if (timer >= T_MRD_CYCLES) begin
                        timer <= 0;
                        state <= S_DONE;
                        init_done <= 1;
                    end else timer <= timer + 1;
                end

                S_MRD: begin
                    cmd_cs_n <= 1;
                    if (timer >= T_MRD_CYCLES) begin
                        timer <= 0; state <= S_DONE; init_done <= 1;
                    end else timer <= timer + 1;
                end

                S_DONE: begin
                    // Mode refresh-only, géré par la logique init_done ci-dessus
                    cmd_cs_n <= 1; cmd_ras_n <= 1; cmd_cas_n <= 1; cmd_we_n <= 1;
                end

                default: state <= S_WAIT;
            endcase
        end
    end

endmodule
`default_nettype wire
