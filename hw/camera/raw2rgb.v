// ============================================================================
//  raw2rgb.v — Conversion Bayer RAW10 → RGB565 avec dématriçage simple
//
//  Pattern Bayer RGGB (OV5640) :
//    (x even, y even) = R    (x odd,  y even) = G
//    (x even, y odd)  = G    (x odd,  y odd)  = B
//
//  Stratégie : dématriçage par réplication du canal natif (pas d'interpolation
//  → pas de line buffer, ressources minimales). Chaque pixel RAW 10 bits est
//  converti en RGB565 en prenant les bits hauts du canal natif et en
//  répliquant pour les autres canaux.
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

    // 10 bits → 8 bits (bits hauts)
    wire [7:0] raw8 = raw_data[11:4];
    // Niveaux de gris : R=raw[9:5], G=raw[9:4], B=raw[9:5]
    wire [4:0] raw5 = raw_data[11:7];
    wire [5:0] raw6 = raw_data[11:6];

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            rgb565 <= 0;
            rgb_valid <= 0;
        end else begin
            rgb_valid <= 0;
            if (raw_valid) begin
                // Conversion grayscale uniforme (même slice 8 bits pour R,G,B → pas de teinte Bayer)
                rgb565 <= {raw8[7:3], raw8[7:2], raw8[7:3]};
                rgb_valid <= 1;
            end
        end
    end

endmodule
`default_nettype wire
