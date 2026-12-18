// ============================================================================
//  sdram_bus_if.v — Interface entre le bus système (50 MHz) et le contrôleur
//  SDRAM (100 MHz). Gère le handshake asynchrone et le mappage d'adresse.
//
//  Le bus système fournit une adresse dans [0x1000_0000 .. 0x11FF_FFFF].
//  L'offset SDRAM = addr[26:0] (32 Mo adressables en mots de 32 bits).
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

    // Registres de synchronisation 2 FF (clk_sys → sdram_clk)
    reg req_sync1, req_sync2;
    reg [31:0] addr_sync1, addr_sync2;
    reg [31:0] wdata_sync1, wdata_sync2;
    reg [3:0]  wstrb_sync1, wstrb_sync2;

    // Registres de retour (sdram_clk → clk_sys)
    reg ready_sync1, ready_sync2;
    reg [31:0] rdata_sync1, rdata_sync2;

    // Détection de front montant sur req côté 100 MHz
    reg req_prev;
    wire req_pulse = req_sync2 & ~req_prev;

    // ---- clk_sys → sdram_clk : sample the request ----
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) begin
            req_sync1 <= 0; req_sync2 <= 0; req_prev <= 0;
            addr_sync1 <= 0; addr_sync2 <= 0;
            wdata_sync1 <= 0; wdata_sync2 <= 0;
            wstrb_sync1 <= 0; wstrb_sync2 <= 0;
        end else begin
            req_sync1   <= req;       req_sync2  <= req_sync1;  req_prev <= req_sync2;
            addr_sync1  <= addr;      addr_sync2 <= addr_sync1;
            wdata_sync1 <= wdata;     wdata_sync2<= wdata_sync1;
            wstrb_sync1 <= wstrb;    wstrb_sync2<= wstrb_sync1;
        end
    end

    assign sdram_req   = req_pulse;
    // Offset : retire les bits de base 0x1000_0000
    assign sdram_addr  = {5'b0, addr_sync2[26:0]};
    assign sdram_wdata = wdata_sync2;
    assign sdram_wstrb = wstrb_sync2;

    // ---- sdram_clk → clk_sys : retour ready/rdata ----
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ready_sync1 <= 0; ready_sync2 <= 0;
            rdata_sync1 <= 0; rdata_sync2 <= 0;
        end else begin
            ready_sync1 <= sdram_ready;  ready_sync2 <= ready_sync1;
            rdata_sync1 <= sdram_rdata;  rdata_sync2 <= rdata_sync1;
        end
    end

    assign ready = ready_sync2;
    assign rdata = rdata_sync2;

endmodule
`default_nettype wire
