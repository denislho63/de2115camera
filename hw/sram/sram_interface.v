// ============================================================================
//  sram_interface.v — Interface SRAM IS61WV51216 (512K x 16 bits) DE2-115
//  Frame buffer VGA (port read @ 25 MHz) + accès système DMA/CPU (R/W).
// ============================================================================
`default_nettype none
module sram_interface (
    input  wire        clk_vga, input  wire clk_sys, input  wire rstn,
    input  wire [18:0] vga_addr, output reg [15:0] vga_data, output reg vga_data_valid,
    input  wire        sys_req, input  wire [18:0] sys_addr,
    input  wire [15:0] sys_wdata, input  wire sys_we,
    output reg         sys_ready, output reg [15:0] sys_rdata,
    output reg  [19:0] SRAM_ADDR, inout  wire [15:0] SRAM_DQ,
    output reg  SRAM_CE_N, output reg  SRAM_OE_N, output reg  SRAM_WE_N,
    output reg  SRAM_LB_N, output reg  SRAM_UB_N
);
    reg [15:0] dq_out; reg dq_oe;
    assign SRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;
    reg [1:0] vga_st, sys_st;
    always @(posedge clk_vga or negedge rstn) begin
        if (!rstn) begin vga_st<=0; vga_data<=0; vga_data_valid<=0; SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1; SRAM_LB_N<=0; SRAM_UB_N<=0; dq_oe<=0; end
        else case (vga_st)
            0: begin SRAM_ADDR<={1'b0,vga_addr}; SRAM_CE_N<=0; SRAM_OE_N<=0; SRAM_WE_N<=1; vga_st<=1; end
            1: begin vga_data<=SRAM_DQ; vga_data_valid<=1; vga_st<=2; end
            2: begin SRAM_CE_N<=1; SRAM_OE_N<=1; vga_data_valid<=0; vga_st<=0; end
        endcase
    end
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin sys_st<=0; sys_ready<=1; sys_rdata<=0; end
        else begin sys_ready<=1;
            if (sys_req) begin sys_ready<=0;
                case (sys_st)
                    0: begin SRAM_ADDR<={1'b0,sys_addr}; SRAM_CE_N<=0;
                        if (sys_we) begin SRAM_WE_N<=0; SRAM_OE_N<=1; dq_oe<=1; dq_out<=sys_wdata; end
                        else begin SRAM_WE_N<=1; SRAM_OE_N<=0; dq_oe<=0; end
                        sys_st<=1; end
                    1: begin if (!sys_we) sys_rdata<=SRAM_DQ; SRAM_CE_N<=1; SRAM_WE_N<=1; SRAM_OE_N<=1; dq_oe<=0; sys_ready<=1; sys_st<=0; end
                endcase
            end
        end
    end
endmodule
`default_nettype wire
