// ============================================================================
//  sram_interface.v — Interface SRAM IS61WV51216 (512K x 16 bits) DE2-115
//
//  VGA (clk_vga 25 MHz) : pipeline 1 pixel/cycle
//    - SRAM_ADDR = vga_addr (combinational), CE_N=0, OE_N=0 en permanence
//    - vga_data = SRAM_DQ samplé à chaque cycle (latence 1 cycle, pipeline OK)
//  Sys (clk_sys 50 MHz) : quand requête, gel du VGA (CE_N=1) pendant 2 cycles
//    pour exécuter l'accès sys, puis reprise du VGA.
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

    // ---- CDC clk_sys → clk_vga : requête sys ----
    reg [2:0] req_sync;
    reg [18:0] addr_sync1, addr_sync2;
    reg [15:0] wdata_sync1, wdata_sync2;
    reg        we_sync1, we_sync2;
    // bit0 = échantillon le plus récent : front montant = req_sync[0] & ~req_sync[1]
    wire req_pulse_vga = req_sync[0] & ~req_sync[1];

    always @(posedge clk_vga or negedge rstn) begin
        if (!rstn) begin
            req_sync <= 0;
            addr_sync1<=0; addr_sync2<=0;
            wdata_sync1<=0; wdata_sync2<=0;
            we_sync1<=0; we_sync2<=0;
        end else begin
            req_sync <= {req_sync[1:0], sys_req};
            addr_sync1 <= sys_addr;  addr_sync2 <= addr_sync1;
            wdata_sync1 <= sys_wdata; wdata_sync2 <= wdata_sync1;
            we_sync1 <= sys_we;      we_sync2 <= we_sync1;
        end
    end

    // ---- CDC clk_vga → clk_sys : ack + rdata ----
    reg ack_vga;
    reg [2:0] ack_sync;
    reg [15:0] rdata_vga;
    reg [15:0] rdata_s1, rdata_s2;

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ack_sync <= 0; rdata_s1 <= 0; rdata_s2 <= 0;
            sys_ready <= 0; sys_rdata <= 0;
        end else begin
            ack_sync <= {ack_sync[1:0], ack_vga};
            rdata_s1 <= rdata_vga; rdata_s2 <= rdata_s1;
            // front montant du pulse ack (bit0 = plus récent) ; à ce moment
            // rdata_s1 contient déjà la donnée (capturée 1 cycle plus tôt)
            sys_ready <= ack_sync[0] & ~ack_sync[1];
            if (ack_sync[0] & ~ack_sync[1]) sys_rdata <= rdata_s1;
        end
    end

    // ---- Pilotage broches + capture VGA sur clk_vga ----
    // sys_active : 1 pendant un accès sys (bloque le VGA)
    reg sys_active;
    reg [1:0] sys_st;

    // SRAM_ADDR combinational depuis vga_addr (pipeline)
    always @(posedge clk_vga or negedge rstn) begin
        if (!rstn) begin
            sys_active <= 0; sys_st <= 0;
            vga_data <= 0; vga_data_valid <= 0;
            ack_vga <= 0; rdata_vga <= 0;
            SRAM_ADDR <= 0; SRAM_CE_N <= 1; SRAM_OE_N <= 1; SRAM_WE_N <= 1;
            SRAM_LB_N <= 0; SRAM_UB_N <= 0; dq_oe <= 0; dq_out <= 0;
        end else begin
            ack_vga <= 0;

            if (!sys_active) begin
                // ---- Mode VGA normal : 1 pixel/cycle ----
                SRAM_ADDR <= {1'b0, vga_addr};
                SRAM_CE_N <= 0;
                SRAM_OE_N <= 0;
                SRAM_WE_N <= 1;
                dq_oe <= 0;
                // capture pixel (latence 1 cycle de la SRAM)
                vga_data <= SRAM_DQ;
                vga_data_valid <= 1;
                // requête sys en attente ?
                if (req_pulse_vga) begin
                    sys_active <= 1;
                    sys_st <= 0;
                end
            end else begin
                // ---- Mode SYS : 2 cycles sur clk_vga ----
                case (sys_st)
                    0: begin
                        SRAM_ADDR <= {1'b0, addr_sync2};
                        SRAM_CE_N <= 0;
                        if (we_sync2) begin
                            SRAM_WE_N <= 0; SRAM_OE_N <= 1; dq_oe <= 1; dq_out <= wdata_sync2;
                        end else begin
                            SRAM_WE_N <= 1; SRAM_OE_N <= 0; dq_oe <= 0;
                        end
                        sys_st <= 1;
                    end
                    1: begin
                        if (!we_sync2) rdata_vga <= SRAM_DQ;
                        SRAM_CE_N <= 1; SRAM_WE_N <= 1; SRAM_OE_N <= 1; dq_oe <= 0;
                        ack_vga <= 1;
                        sys_active <= 0;
                        sys_st <= 0;
                        vga_data_valid <= 0;
                    end
                endcase
            end
        end
    end
endmodule
`default_nettype wire
