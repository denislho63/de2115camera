// ============================================================================
//  clignotant_1hz.v — Clignotant 1 Hz indépendant (pas de CPU, pas de RAM, pas de caméra)
//
//  Basé sur l'horloge 50 MHz : 1 Hz = toggle toutes les 25 000 000 périodes.
//  Sortie led_out = 1 pendant 0,5 s, 0 pendant 0,5 s.
// ============================================================================
`default_nettype none
module clignotant_1hz (
    input  wire clk,       // 50 MHz
    input  wire rstn,
    output wire led_out
);
    localparam HALF_PERIOD = 25_000_000;  // 25M cycles @ 50MHz = 0,5 s

    reg [24:0] counter;     // 25M < 2^25 = 33 554 432 → 25 bits suffisent
    reg        led;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            counter <= 0;
            led <= 0;
        end else if (counter >= HALF_PERIOD - 1) begin
            counter <= 0;
            led <= ~led;
        end else begin
            counter <= counter + 1;
        end
    end

    assign led_out = led;
endmodule
`default_nettype wire
