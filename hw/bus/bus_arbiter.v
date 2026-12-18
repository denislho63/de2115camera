// ============================================================================
//  bus_arbiter.v — Arbitre entre le CPU (PicoRV32) et le DMA sur le bus système
//  Priorité : DMA > CPU (le DMA a la priorité pour les transferts rapides)
//  ou round-robin configurable.
// ============================================================================
`default_nettype none
module bus_arbiter #(
    parameter PRIORITY_DMA = 1   // 1 = DMA prioritaire, 0 = CPU prioritaire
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

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            cpu_gnt <= 0; dma_gnt <= 0;
            bus_req <= 0; bus_addr <= 0; bus_wdata <= 0; bus_wstrb <= 0;
        end else begin
            if (PRIORITY_DMA) begin
                if (dma_req) begin
                    dma_gnt <= 1; cpu_gnt <= 0;
                    bus_req <= 1; bus_addr <= dma_addr;
                    bus_wdata <= dma_wdata; bus_wstrb <= dma_wstrb;
                end else if (cpu_req) begin
                    cpu_gnt <= 1; dma_gnt <= 0;
                    bus_req <= 1; bus_addr <= cpu_addr;
                    bus_wdata <= cpu_wdata; bus_wstrb <= cpu_wstrb;
                end else begin
                    cpu_gnt <= 0; dma_gnt <= 0; bus_req <= 0;
                end
            end else begin
                if (cpu_req) begin
                    cpu_gnt <= 1; dma_gnt <= 0;
                    bus_req <= 1; bus_addr <= cpu_addr;
                    bus_wdata <= cpu_wdata; bus_wstrb <= cpu_wstrb;
                end else if (dma_req) begin
                    dma_gnt <= 1; cpu_gnt <= 0;
                    bus_req <= 1; bus_addr <= dma_addr;
                    bus_wdata <= dma_wdata; bus_wstrb <= dma_wstrb;
                end else begin
                    cpu_gnt <= 0; dma_gnt <= 0; bus_req <= 0;
                end
            end
        end
    end

    assign cpu_ready = cpu_gnt && bus_ready;
    assign dma_ready = dma_gnt && bus_ready;
    always @(*) begin
        cpu_rdata = bus_rdata;
    end
    assign dma_rdata = bus_rdata;

endmodule
`default_nettype wire
