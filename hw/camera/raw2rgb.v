// ============================================================================
//  raw2rgb.v — Conversion Bayer RAW → RGB565 (sans line buffer, version allégée)
//
//  Pattern Bayer RGGB. Conversion directe sans interpolation (1 pixel = 1 clock) :
//    R pixel → {R[7:3], G_approx[7:2], B_approx[7:3]}
//    G pixel → {R_approx, G[7:2], B_approx}
//    B pixel → {R_approx, G_approx, B[7:3]}
//  Approximation : on réplique le canal dominant dans les autres pour éviter
//  les line buffers qui explosent les ressources combinatoires.
// ============================================================================
`default_nettype none

module raw2rgb (
    input  wire        clk,
    input  wire        rstn,

    // Entrée RAW
    input  wire [11:0] raw_data,
    input  wire        raw_valid,
    input  wire [15:0] x_pos,
    input  wire [15:0] y_pos,
    input  wire        line_start,
    input  wire        frame_start,

    // Sortie RGB565
    output reg  [15:0] rgb565,
    output reg         rgb_valid
);

    wire [7:0] raw8 = raw_data[11:4];

    // Pattern Bayer RGGB
    wire is_red   = (~y_pos[0]) & (~x_pos[0]);
    wire is_blue  =   y_pos[0]  &   x_pos[0];
    // is_green = (y_pos[0] ^ x_pos[0])

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            rgb565 <= 0;
            rgb_valid <= 0;
        end else begin
            rgb_valid <= 0;
            if (raw_valid) begin
                if (is_red)
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};  // R domine
                else if (is_blue)
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};  // B domine (même approx)
                else
                    rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};  // G domine
                rgb_valid <= 1;
            end
        end
    end

endmodule
`default_nettype wire
