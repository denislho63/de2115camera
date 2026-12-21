// ============================================================================
//  sdram_bus_if.v — Interface bus système (50 MHz) ↔ contrôleur SDRAM (100 MHz)
//  + port caméra dédié + port DMA dédié (dma_xfer).
//  Un seul maître à la fois (verrouillages) : priorité caméra > DMA > bus CPU.
//
//  CDC par TOGGLE :
//    - req_toggle bascule à chaque nouvelle requête côté 50 MHz
//    - ack_toggle bascule quand le contrôleur a terminé
//    - ready = pulse 1 cycle sur front ack, routé vers le maître demandeur
// ============================================================================
`default_nettype none

module sdram_bus_if (
    input  wire        clk_sys,       // 50 MHz
    input  wire        rstn,

    // Côté bus système (CPU/DMA via arbiter)
    input  wire        req,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    output wire        ready,
    output wire [31:0] rdata,

    // Côté caméra (prioritaire)
    input  wire        cam_req,
    input  wire [31:0] cam_addr,
    input  wire [31:0] cam_wdata,
    input  wire [3:0]  cam_wstrb,
    output wire        cam_ready,

    // Côté DMA (dma_xfer) — prioritaire sur le bus CPU, exclusif avec la caméra
    input  wire        dma_req,
    input  wire [31:0] dma_addr,
    input  wire [31:0] dma_wdata,
    input  wire [3:0]  dma_wstrb,
    output wire        dma_ready,

    // Côté contrôleur SDRAM (100 MHz)
    input  wire        sdram_clk,
    output wire        sdram_req,
    output wire [31:0] sdram_addr,
    output wire [31:0] sdram_wdata,
    output wire [3:0]  sdram_wstrb,
    input  wire        sdram_ready,
    input  wire [31:0] sdram_rdata
);

    // ================================================================
    //  Mux requête : caméra / DMA / bus CPU.
    //  Grâce aux verrouillages exclusifs, un seul maître est actif à la
    //  fois (le CPU est suspendu pendant cam_sdram_busy et lock_sdram) :
    //  la priorité du mux n'a plus d'importance, seul un port est actif.
    // ================================================================
    wire        m_req   = cam_req | dma_req | req;
    wire [31:0] m_addr  = cam_req ? cam_addr  : (dma_req ? dma_addr  : addr);
    wire [31:0] m_wdata = cam_req ? cam_wdata : (dma_req ? dma_wdata : wdata);
    wire [3:0]  m_wstrb = cam_req ? cam_wstrb : (dma_req ? dma_wstrb : wstrb);

    // ================================================================
    //  100 MHz → 50 MHz : ack_toggle + rdata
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

    wire ack_edge = ack_toggle_sync[2] ^ ack_toggle_prev;
    // Un seul maître a une requête en cours à la fois (verrouillages exclusifs :
    // cam_sdram_busy bloque le DMA, lock_sdram bloque la caméra, et le CPU est
    // suspendu pendant cam_sdram_busy / lock_sdram côté soc_core). L'ack est donc
    // diffusé tel quel à tous les ports : seul le maître demandeur a req actif.
    assign ready     = ack_edge;   // bus système
    assign dma_ready = ack_edge;   // DMA
    assign cam_ready = ack_edge;   // caméra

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
            req_prev_50 <= m_req;
            // Emission sur front montant de m_req uniquement : un seul maître
            // émet entre deux ack (verrouillages), donc aucune requête fantôme.
            if (m_req && !req_prev_50 && !req_active_50) begin
                req_toggle_50 <= ~req_toggle_50;
                req_active_50 <= 1;
                addr_50  <= m_addr;
                wdata_50 <= m_wdata;
                wstrb_50 <= m_wstrb;
            end
            // Un seul maître à la fois : toute requête émise est acquittée
            // (elle est latched dans le contrôleur même pendant un refresh)
            // -> plus de watchdog de réémission, plus d'impulsion perdue.
            if (ack_edge) req_active_50 <= 0;
        end
    end

    reg [2:0] req_toggle_sync;
    always @(posedge sdram_clk or negedge rstn) begin
        if (!rstn) req_toggle_sync <= 0;
        else req_toggle_sync <= {req_toggle_sync[1:0], req_toggle_50};
    end

    assign sdram_req = req_toggle_sync[2] ^ req_toggle_sync[1];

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
