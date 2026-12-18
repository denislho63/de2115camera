// ============================================================================
//  sram_interface.v — Interface SRAM IS61WV51216 (512K x 16 bits) DE2-115
//  Frame buffer VGA (port read) + accès système DMA/CPU (R/W).
//  Un seul always pilote les broches SRAM : priorité VGA, sinon accès sys.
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
    reg vga_tick; // 1 pendant un cycle quand une lecture VGA est servie
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            vga_st<=0; sys_st<=0; vga_data<=0; vga_data_valid<=0;
            sys_ready<=1; sys_rdata<=0;
            SRAM_ADDR<=0; SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1;
            SRAM_LB_N<=0; SRAM_UB_N<=0; dq_oe<=0; dq_out<=0; vga_tick<=0;
        end else begin
            vga_tick <= 0;
            // ---------- Port VGA (prioritaire) ----------
            case (vga_st)
                0: begin SRAM_ADDR<={1'b0,vga_addr}; SRAM_CE_N<=0; SRAM_OE_N<=0; SRAM_WE_N<=1; dq_oe<=0; vga_st<=1; end
                1: begin vga_data<=SRAM_DQ; vga_data_valid<=1; vga_st<=2; end
                2: begin SRAM_CE_N<=1; SRAM_OE_N<=1; vga_data_valid<=0; vga_st<=3; vga_tick<=1; end
                3: begin vga_st<=0; end // attente : laisse le port sys passer entre deux lectures VGA
            endcase
            // ---------- Port système (si le bus VGA est idle) ----------
            if (vga_st==3 || vga_st==0) begin
                sys_ready <= 1;
                if (sys_req) begin
                    sys_ready <= 0;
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
    end
endmodule
`default_nettype wire
