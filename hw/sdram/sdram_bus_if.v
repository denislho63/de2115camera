// ============================================================================
//  sdram_bus_if.v — Interface entre le bus système (50 MHz) et le contrôleur
//  SDRAM (100 MHz). CDC robuste par niveaux (pas de pulses) :
//    - req : niveau, maintenu tant que bus_req=1, synchronisé 2FF vers 100MHz
//    - ready : niveau maintenu côté 100MHz jusqu'à la prochaine requête,
//      synchronisé 2FF vers 50MHz → garanti capturé
//    - rdata : stable côté 100MHz, synchronisé 2FF vers 50MHz
// ============================================================================
`default_nettype none

module sdram_bus_if (
    input  wire        clk_sys,       // 50 MHz (bus système)
    input  wire        rstn,

    // Côté bus système
    input  wire        req,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output wire        ready,
    output wire [31:0] rdata,

    // Côté contrôleur SDRAM (100 MHz)
    input  wire        sdram_clk,     // 100 MHz
    output wire        sdram_req,
    output wire [31:0] sdram_addr,
    output wire [31:0] sdram_wdata,
    output wire [3:0]  sdram_wstrb,
    input  wire        sdram_ready,
    input  wire [31:0] sdram_rdata
);

    // ---- clk_sys → sdram_clk : req/addr/wdata en niveau, 2FF ----
    reg req_sync1, req_sync2;
    reg [31:0] addr_sync1, addr_sync2;
    reg [31:0] wdata_sync1, wdata_sync2;
    reg [3:0]  wstrb_sync1, wstrb_sync2;

    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) begin
            req_sync1 <= 0; req_sync2 <= 0;
            addr_sync1 <= 0; addr_sync2 <= 0;
            wdata_sync1 <= 0; wdata_sync2 <= 0;
            wstrb_sync1 <= 0; wstrb_sync2 <= 0;
        end else begin
            req_sync1   <= req;       req_sync2  <= req_sync1;
            addr_sync1  <= addr;      addr_sync2 <= addr_sync1;
            wdata_sync1 <= wdata;     wdata_sync2<= wdata_sync1;
            wstrb_sync1 <= wstrb;    wstrb_sync2<= wstrb_sync1;
        end
    end

    // req_pulse : front montant de req_sync2 (1 cycle à 100 MHz)
    reg req_prev;
    wire req_pulse = req_sync2 & ~req_prev;
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) req_prev <= 0;
        else req_prev <= req_sync2;
    end

    assign sdram_req   = req_pulse;
    assign sdram_addr  = {5'b0, addr_sync2[26:0]};
    assign sdram_wdata = wdata_sync2;
    assign sdram_wstrb = wstrb_sync2;

    // ---- sdram_clk → clk_sys : ready en NIVEAU (maintenu jusqu'à prochaine req) ----
    // Côté 100 MHz : ready_100 = 1 quand le contrôleur a terminé, reste à 1
    // jusqu'à la prochaine requête (req_pulse)
    reg ready_100;
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) ready_100 <= 0;
        else if (sdram_ready) ready_100 <= 1;
        else if (req_pulse)  ready_100 <= 0;
    end

    // 2FF vers 50 MHz : ready_100 est un niveau → capturé fiablement.
    // Sur front montant de req (nouvelle transaction), on clear ready
    // pour éviter que le arbiter ne voie un ready stale de la transaction précédente.
    reg ready_sync1, ready_sync2;
    reg [31:0] rdata_sync1, rdata_sync2;
    reg req_prev_sys;

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ready_sync1 <= 0; ready_sync2 <= 0;
            rdata_sync1 <= 0; rdata_sync2 <= 0;
            req_prev_sys <= 0;
        end else begin
            if (req && !req_prev_sys) begin
                // Nouvelle requête : clear ready immédiatement
                ready_sync1 <= 0;
                ready_sync2 <= 0;
            end else begin
                ready_sync1 <= ready_100;
                ready_sync2 <= ready_sync1;
            end
            rdata_sync1 <= sdram_rdata;
            rdata_sync2 <= rdata_sync1;
            req_prev_sys <= req;
        end
    end

    assign ready = ready_sync2;
    assign rdata = rdata_sync2;

endmodule
`default_nettype wire
