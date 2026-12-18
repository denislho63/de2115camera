// ============================================================================
//  vga_controller.v — Contrôleur VGA 640x480@60Hz (25.175 MHz pixel clock)
//  Lit les pixels depuis la SRAM (frame buffer) via sram_reader.
//  Timings standard VESA 640x480@60 :
//    H: 640 visible + 16 front + 96 sync + 48 back = 800 total
//    V: 480 visible + 10 front + 2 sync + 33 back = 525 total
// ============================================================================
`default_nettype none
module vga_controller (
    input  wire        clk,         // 25.175 MHz pixel clock
    input  wire        rstn,
    // Frame buffer read port (depuis sram_reader)
    output reg  [18:0] fb_addr,     // adresse SRAM (512K mots 16 bits)
    input  wire [15:0] fb_data,    // pixel 16 bits (5R-6G-5B)
    input  wire        fb_valid,
    // VGA pins
    output reg  [7:0]  vga_r, vga_g, vga_b,
    output reg         vga_hs, vga_vs,
    output wire        vga_blank_n,
    output wire        vga_sync_n
);
    localparam H_VISIBLE=640, H_FRONT=16, H_SYNC=96, H_BACK=48, H_TOTAL=800;
    localparam V_VISIBLE=480, V_FRONT=10, V_SYNC=2, V_BACK=33, V_TOTAL=525;

    reg [9:0] h_cnt;
    reg [9:0] v_cnt;

    // Compteurs
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin h_cnt <= 0; v_cnt <= 0; end
        else begin
            if (h_cnt < H_TOTAL-1) h_cnt <= h_cnt + 1;
            else begin
                h_cnt <= 0;
                if (v_cnt < V_TOTAL-1) v_cnt <= v_cnt + 1;
                else v_cnt <= 0;
            end
        end
    end

    // Syncs (actif bas)
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin vga_hs <= 1; vga_vs <= 1; end
        else begin
            vga_hs <= !(h_cnt >= H_VISIBLE+H_FRONT && h_cnt < H_VISIBLE+H_FRONT+H_SYNC);
            vga_vs <= !(v_cnt >= V_VISIBLE+V_FRONT && v_cnt < V_VISIBLE+V_FRONT+V_SYNC);
        end
    end

    // Zone visible
    wire visible = (h_cnt < H_VISIBLE) && (v_cnt < V_VISIBLE);

    // Adresse frame buffer : y*640 + x (1 pixel 16 bits par adresse)
    always @(posedge clk) begin
        if (visible) fb_addr <= v_cnt * H_VISIBLE + h_cnt;
        else fb_addr <= fb_addr; // garde
    end

    // RGB output (5-6-5 → 8-8-8)
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin vga_r <= 0; vga_g <= 0; vga_b <= 0; end
        else if (visible && fb_valid) begin
            vga_r <= {fb_data[15:11], fb_data[15:13]};   // 5→8 bits
            vga_g <= {fb_data[10:5],  fb_data[10:8]};      // 6→8 bits
            vga_b <= {fb_data[4:0],  fb_data[4:2]};       // 5→8 bits
        end else begin
            vga_r <= 0; vga_g <= 0; vga_b <= 0;
        end
    end

    assign vga_blank_n = visible;
    assign vga_sync_n  = 1'b0;

endmodule
`default_nettype wire
