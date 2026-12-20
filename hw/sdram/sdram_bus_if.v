// ============================================================================
//  sdram_bus_if.v — Interface bus système (50 MHz) ↔ contrôleur SDRAM (100 MHz)
//  + port caméra dédié (prioritaire sur le bus CPU pendant la capture)
//
//  CDC par TOGGLE :
//    - req_toggle bascule à chaque nouvelle requête côté 50 MHz (bus OU caméra)
//    - ack_toggle bascule quand le contrôleur a terminé
//    - ready = pulse 1 cycle sur front ack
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
    //  Mux requête : caméra prioritaire, MAIS le bus CPU passe à tour
    //  de rôle quand les deux demandent (évite l'affamement du CPU
    //  pendant une capture continue).
    // ================================================================
    reg prio_cpu;   // 0 = caméra prioritaire, 1 = CPU prioritaire
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) prio_cpu <= 0;
        else if (cam_req && req) prio_cpu <= ~prio_cpu;  // alternance
        else if (!cam_req) prio_cpu <= 0;
        else if (!req) prio_cpu <= 1;
    end
    wire cam_sel = cam_req && (!req || !prio_cpu);
    wire sel_req = cam_sel ? cam_req : req;   // requête servie (front à émettre vers le contrôleur)
    wire        m_req   = cam_req | req;
    wire [31:0] m_addr  = cam_sel ? cam_addr  : addr;
    wire [31:0] m_wdata = cam_sel ? cam_wdata : wdata;
    wire [3:0]  m_wstrb = cam_sel ? cam_wstrb : wstrb;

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
    assign ready     = ack_edge & ~cam_sel;   // ack vers le demandeur servi
    assign cam_ready = ack_edge &  cam_sel;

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
            // front sur la requête SERVIE (pas m_req = cam_req|req, sinon le CPU
            // n'émettrait jamais de requête pendant une capture continue)
            req_prev_50 <= sel_req;
            if (sel_req && !req_prev_50 && !req_active_50) begin
                req_toggle_50 <= ~req_toggle_50;
                req_active_50 <= 1;
                addr_50  <= m_addr;
                wdata_50 <= m_wdata;
                wstrb_50 <= m_wstrb;
            end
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
