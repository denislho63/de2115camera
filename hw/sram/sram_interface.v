// ============================================================================
//  sram_interface.v — Interface SRAM IS61WV51216 (512K x 16 bits) DE2-115
//
//  Architecture :
//   - Toutes les broches SRAM pilotées sur clk_vga (25 MHz) — domaine VGA natif
//   - FSM VGA : lecture frame buffer en continu (4 cycles/lecture)
//   - Port sys (CPU/DMA) : requête crossée clk_sys→clk_vga (2FF), exécutée
//     quand le FSM VGA est idle, puis ack crossé clk_vga→clk_sys (2FF)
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
    reg [2:0] req_sync;       // 3FF
    reg [18:0] addr_sync1, addr_sync2;
    reg [15:0] wdata_sync1, wdata_sync2;
    reg        we_sync1, we_sync2;
    wire req_pulse_vga = req_sync[2] & ~req_sync[1];  // front montant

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
    reg [1:0] ack_sync;
    reg [15:0] rdata_vga;
    reg [1:0] rdata_sync1, rdata_sync2;
    reg [15:0] rdata_s1, rdata_s2;

    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            ack_sync <= 0;
            rdata_s1 <= 0; rdata_s2 <= 0;
            sys_ready <= 0; sys_rdata <= 0;
        end else begin
            ack_sync <= {ack_sync[0], ack_vga};
            rdata_s1 <= rdata_vga; rdata_s2 <= rdata_s1;
            // sys_ready pulse quand ack monte
            sys_ready <= ack_sync[1] & ~ack_sync[0];
            if (ack_sync[1] & ~ack_sync[0]) sys_rdata <= rdata_s2;
        end
    end

    // ---- FSM unique sur clk_vga : pilote VGA ou sys ----
    localparam V_IDLE=2'd0, V_READ=2'd1, V_RWAIT=2'd2, V_DONE=2'd3;
    reg [1:0] vga_st;
    reg [18:0] vga_addr_lat;
    reg       sys_active;      // 1 quand un accès sys est en cours
    reg [1:0]  sys_st;

    always @(posedge clk_vga or negedge rstn) begin
        if (!rstn) begin
            vga_st <= V_IDLE;
            vga_data <= 0; vga_data_valid <= 0;
            vga_addr_lat <= 0;
            sys_active <= 0; sys_st <= 0;
            ack_vga <= 0; rdata_vga <= 0;
            SRAM_ADDR<=0; SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1;
            SRAM_LB_N<=0; SRAM_UB_N<=0; dq_oe<=0; dq_out<=0;
        end else begin
            vga_data_valid <= 0;
            ack_vga <= 0;

            if (!sys_active) begin
                // ---- Mode VGA ----
                case (vga_st)
                    V_IDLE: begin
                        vga_addr_lat <= vga_addr;
                        SRAM_ADDR <= {1'b0, vga_addr};
                        SRAM_CE_N <= 0; SRAM_OE_N <= 0; SRAM_WE_N <= 1; dq_oe <= 0;
                        vga_st <= V_READ;
                        // Vérifie si une requête sys arrive
                        if (req_pulse_vga) begin
                            sys_active <= 1;
                            sys_st <= 0;
                        end
                    end
                    V_READ: begin
                        vga_data <= SRAM_DQ;
                        vga_data_valid <= 1;
                        SRAM_CE_N <= 1; SRAM_OE_N <= 1;
                        vga_st <= V_RWAIT;
                    end
                    V_RWAIT: vga_st <= V_DONE;
                    V_DONE: begin
                        vga_st <= V_IDLE;
                        if (req_pulse_vga) begin
                            sys_active <= 1;
                            sys_st <= 0;
                        end
                    end
                endcase
            end else begin
                // ---- Mode SYS : 2 cycles ----
                case (sys_st)
                    0: begin // émission
                        SRAM_ADDR <= {1'b0, addr_sync2};
                        SRAM_CE_N <= 0;
                        if (we_sync2) begin
                            SRAM_WE_N<=0; SRAM_OE_N<=1; dq_oe<=1; dq_out<=wdata_sync2;
                        end else begin
                            SRAM_WE_N<=1; SRAM_OE_N<=0; dq_oe<=0;
                        end
                        sys_st <= 1;
                    end
                    1: begin // capture + fin
                        if (!we_sync2) rdata_vga <= SRAM_DQ;
                        SRAM_CE_N<=1; SRAM_WE_N<=1; SRAM_OE_N<=1; dq_oe<=0;
                        ack_vga <= 1;
                        sys_active <= 0;
                        sys_st <= 0;
                        vga_st <= V_IDLE;
                    end
                endcase
            end
        end
    end
endmodule
`default_nettype wire
