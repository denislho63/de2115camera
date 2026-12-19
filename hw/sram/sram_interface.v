// ============================================================================
//  sram_interface.v — Interface SRAM IS61WV51216 (512K x 16 bits) DE2-115
//  Frame buffer VGA (port read) + accès système DMA/CPU (R/W).
//
//  Principe : quand sys_busy=1, le FSM VGA est gelé et le port sys a le
//  contrôle exclusif des broches SRAM pendant 2 cycles (issue + capture).
//  Handshake : sys_ready=0 dès détection requête (busy), sys_ready=1 quand
//  terminé (1 cycle), sys_rdata valide ce cycle-là.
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

    // ---- FSM système (latch requête + exécution) ----
    reg        sys_busy;
    reg [1:0]  sys_st;
    reg [18:0] sys_addr_lat;
    reg [15:0] sys_wdata_lat;
    reg        sys_we_lat;

    // ---- FSM VGA (gelé quand sys_busy) ----
    reg [1:0] vga_st;

    // FSM sys : latch + progression (tourne à chaque cycle quand busy)
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            sys_busy<=0; sys_st<=0; sys_ready<=1; sys_rdata<=0;
            sys_addr_lat<=0; sys_wdata_lat<=0; sys_we_lat<=0;
        end else begin
            if (!sys_busy) begin
                if (sys_req) begin
                    sys_busy      <= 1;
                    sys_ready     <= 0;
                    sys_addr_lat  <= sys_addr;
                    sys_wdata_lat <= sys_wdata;
                    sys_we_lat    <= sys_we;
                    sys_st        <= 0;
                end else begin
                    sys_ready <= 1;
                end
            end else begin
                case (sys_st)
                    0: sys_st <= 1;  // cycle d'émission (pins pilotés ci-dessous)
                    1: begin          // cycle de capture / fin
                        if (!sys_we_lat) sys_rdata <= SRAM_DQ;
                        sys_ready <= 1;
                        sys_busy  <= 0;
                        sys_st    <= 0;
                    end
                endcase
            end
        end
    end

    // FSM VGA : avance seulement quand pas sys_busy
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            vga_st<=0; vga_data<=0; vga_data_valid<=0;
        end else if (!sys_busy) begin
            case (vga_st)
                0: vga_st <= 1;
                1: begin vga_data <= SRAM_DQ; vga_data_valid <= 1; vga_st <= 2; end
                2: begin vga_data_valid <= 0; vga_st <= 3; end
                3: vga_st <= 0;
            endcase
        end
        // si sys_busy → vga_st gelé, vga_data_valid reste à sa valeur
    end

    // ---- Pilotage unique des broches SRAM ----
    always @(posedge clk_sys or negedge rstn) begin
        if (!rstn) begin
            SRAM_ADDR<=0; SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1;
            SRAM_LB_N<=0; SRAM_UB_N<=0; dq_oe<=0; dq_out<=0;
        end else if (sys_busy) begin
            // Port système : contrôle exclusif
            case (sys_st)
                0: begin // émission
                    SRAM_ADDR <= {1'b0, sys_addr_lat};
                    SRAM_CE_N <= 0;
                    if (sys_we_lat) begin
                        SRAM_WE_N<=0; SRAM_OE_N<=1; dq_oe<=1; dq_out<=sys_wdata_lat;
                    end else begin
                        SRAM_WE_N<=1; SRAM_OE_N<=0; dq_oe<=0;
                    end
                end
                1: begin // fin d'accès
                    SRAM_CE_N<=1; SRAM_WE_N<=1; SRAM_OE_N<=1; dq_oe<=0;
                end
            endcase
        end else begin
            // Port VGA
            case (vga_st)
                0: begin SRAM_ADDR<={1'b0,vga_addr}; SRAM_CE_N<=0; SRAM_OE_N<=0; SRAM_WE_N<=1; dq_oe<=0; end
                1: begin SRAM_CE_N<=0; SRAM_OE_N<=0; SRAM_WE_N<=1; dq_oe<=0; end // maintien lecture
                2: begin SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1; dq_oe<=0; end
                3: begin SRAM_CE_N<=1; SRAM_OE_N<=1; SRAM_WE_N<=1; dq_oe<=0; end
            endcase
        end
    end
endmodule
`default_nettype wire
