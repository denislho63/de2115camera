// ============================================================================
//  sdram_bus_if.v — Interface bus système (50 MHz) ↔ contrôleur SDRAM (100 MHz)
//
//  CDC par TOGGLE (robuste, pas de pulse manqué ni de ready stale) :
//    - req_toggle bascule à chaque nouvelle requête côté 50 MHz
//    - côté 100 MHz, détection de front sur req_toggle → traite la requête
//    - ack_toggle bascule quand le contrôleur a terminé (sdram_ready=1)
//    - côté 50 MHz, détection de front sur ack_toggle → ready=1 (1 cycle)
//    - rdata stable côté 100 MHz, synchronisé 2FF vers 50 MHz
// ============================================================================
`default_nettype none

module sdram_bus_if (
    input  wire        clk_sys,       // 50 MHz
    input  wire        rstn,

    // Côté bus système
    input  wire        req,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output wire        ready,
    output wire [31:0] rdata,

    // Côté contrôleur SDRAM (100 MHz)
    input  wire        sdram_clk,
    output wire        sdram_req,     // pulse 1 cycle à 100 MHz
    output wire [31:0] sdram_addr,
    output wire [31:0] sdram_wdata,
    output wire [3:0]  sdram_wstrb,
    input  wire        sdram_ready,   // niveau à 100 MHz
    input  wire [31:0] sdram_rdata
);

    // ================================================================
    //  100 MHz → 50 MHz : ack_toggle + rdata (déclaré en premier, utilisé avant)
    // ================================================================
    reg ack_toggle_100;
    reg sdram_ready_prev;
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) begin
            ack_toggle_100 <= 0;
            sdram_ready_prev <= 0;
        end else begin
            sdram_ready_prev <= sdram_ready;
            if (sdram_ready && !sdram_ready_prev)
                ack_toggle_100 <= ~ack_toggle_100;
        end
    end

    reg [2:0] ack_toggle_sync;
    reg ack_toggle_prev;
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ack_toggle_sync <= 0;
            ack_toggle_prev <= 0;
        end else begin
            ack_toggle_sync <= {ack_toggle_sync[1:0], ack_toggle_100};
            ack_toggle_prev <= ack_toggle_sync[2];
        end
    end

    // ready = pulse 1 cycle quand ack_toggle change côté 50 MHz
    wire ack_edge = ack_toggle_sync[2] ^ ack_toggle_prev;
    assign ready = ack_edge;

    // rdata : 2FF depuis 100 MHz
    reg [31:0] rdata_sync1, rdata_sync2;
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            rdata_sync1 <= 0; rdata_sync2 <= 0;
        end else begin
            rdata_sync1 <= sdram_rdata;
            rdata_sync2 <= rdata_sync1;
        end
    end
    assign rdata = rdata_sync2;

    // ================================================================
    //  50 MHz → 100 MHz : req par toggle
    // ================================================================
    reg req_toggle_50;
    reg req_active_50;
    reg req_prev_50;
    reg [31:0] addr_50, wdata_50;
    reg [3:0]  wstrb_50;

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            req_toggle_50 <= 0;
            req_active_50 <= 0;
            req_prev_50   <= 0;
            addr_50  <= 0; wdata_50 <= 0; wstrb_50 <= 0;
        end else begin
            req_prev_50 <= req;
            // Nouvelle requête : front montant de req et pas déjà actif
            if (req && !req_prev_50 && !req_active_50) begin
                req_toggle_50 <= ~req_toggle_50;
                req_active_50 <= 1;
                addr_50  <= addr;
                wdata_50 <= wdata;
                wstrb_50 <= wstrb;
            end
            // Requête terminée (ack reçu) : libère
            if (ack_edge) req_active_50 <= 0;
        end
    end

    // 3FF synchronizer pour req_toggle (50 → 100 MHz)
    reg [2:0] req_toggle_sync;
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) req_toggle_sync <= 0;
        else req_toggle_sync <= {req_toggle_sync[1:0], req_toggle_50};
    end

    // Détection de front sur req_toggle côté 100 MHz → pulse 1 cycle
    assign sdram_req = req_toggle_sync[2] ^ req_toggle_sync[1];

    // Latch des données côté 100 MHz (2FF depuis les registres 50 MHz)
    reg [31:0] addr_sync1, addr_sync2;
    reg [31:0] wdata_sync1, wdata_sync2;
    reg [3:0]  wstrb_sync1, wstrb_sync2;

    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) begin
            addr_sync1<=0; addr_sync2<=0;
            wdata_sync1<=0; wdata_sync2<=0;
            wstrb_sync1<=0; wstrb_sync2<=0;
        end else begin
            addr_sync1  <= addr_50;   addr_sync2  <= addr_sync1;
            wdata_sync1 <= wdata_50;  wdata_sync2 <= wdata_sync1;
            wstrb_sync1 <= wstrb_50;  wstrb_sync2 <= wstrb_sync1;
        end
    end

    assign sdram_addr  = {5'b0, addr_sync2[26:0]};
    assign sdram_wdata = wdata_sync2;
    assign sdram_wstrb = wstrb_sync2;

endmodule
`default_nettype wire
