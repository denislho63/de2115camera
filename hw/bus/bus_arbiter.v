// ============================================================================
//  bus_arbiter.v — Arbitre entre le CPU (PicoRV32) et le DMA sur le bus système
//  Priorité : DMA > CPU. Handshake correct avec le PicoRV32 :
//  bus_ready n'est actif que 1 cycle APRÈS bus_req (latence BRAM = 1 cycle).
// ============================================================================
`default_nettype none
module bus_arbiter #(
    parameter PRIORITY_DMA = 1
) (
    input  wire        clk, rstn,

    // Port CPU
    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
    output reg         cpu_gnt,
    output wire        cpu_ready,
    output reg  [31:0] cpu_rdata,

    // Port DMA
    input  wire        dma_req,
    input  wire [31:0] dma_addr,
    input  wire [31:0] dma_wdata,
    input  wire [3:0]  dma_wstrb,
    output reg         dma_gnt,
    output wire        dma_ready,
    output wire [31:0] dma_rdata,

    // Port bus système (master)
    output reg         bus_req,
    output reg  [31:0] bus_addr,
    output reg  [31:0] bus_wdata,
    output reg  [3:0]  bus_wstrb,
    input  wire        bus_ready,
    input  wire [31:0] bus_rdata
);

    // FSM: IDLE → REQ → WAIT_READY → DONE
    localparam S_IDLE = 2'd0, S_REQ = 2'd1, S_WAIT = 2'd2, S_DONE = 2'd3;
    reg [1:0] state;
    reg       is_write;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            cpu_gnt <= 0; dma_gnt <= 0;
            bus_req <= 0; bus_addr <= 0; bus_wdata <= 0; bus_wstrb <= 0;
            is_write <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    bus_req <= 0;
                    if (PRIORITY_DMA && dma_req) begin
                        dma_gnt <= 1; cpu_gnt <= 0;
                        bus_req <= 1; bus_addr <= dma_addr;
                        bus_wdata <= dma_wdata; bus_wstrb <= dma_wstrb;
                        is_write <= |dma_wstrb;
                        state <= S_REQ;
                    end else if (cpu_req) begin
                        cpu_gnt <= 1; dma_gnt <= 0;
                        bus_req <= 1; bus_addr <= cpu_addr;
                        bus_wdata <= cpu_wdata; bus_wstrb <= cpu_wstrb;
                        is_write <= |cpu_wstrb;
                        state <= S_REQ;
                    end else begin
                        cpu_gnt <= 0; dma_gnt <= 0;
                    end
                end
                S_REQ: begin
                    // bus_req was set last cycle. Slave has seen the request at
                    // this clock edge (BRAM latches addr, SRAM latches req → sys_ready<=0).
                    // Always go to S_WAIT; completion gated by bus_ready there.
                    state <= S_WAIT;
                end
                S_WAIT: begin
                    // BRAM: bus_ready=1 always → completes after 1 wait cycle (rdata valid).
                    // SRAM: bus_ready=sram_sys_ready → waits until SRAM FSM finishes.
                    if (bus_ready) begin
                        bus_req <= 0;
                        state <= S_DONE;
                    end
                end
                S_DONE: begin
                    cpu_gnt <= 0; dma_gnt <= 0;
                    state <= S_IDLE;
                end
            endcase
        end
    end

    // cpu_ready / dma_ready asserted in S_WAIT when bus_ready is high.
    // Covers both reads (rdata valid) and writes (slave accepted).
    assign cpu_ready = cpu_gnt && (state == S_WAIT && bus_ready);
    assign dma_ready = dma_gnt && (state == S_WAIT && bus_ready);

    always @(*) begin
        cpu_rdata = bus_rdata;
    end
    assign dma_rdata = bus_rdata;

endmodule
`default_nettype wire
