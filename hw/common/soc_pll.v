// PLL stub — remplacer par ALTPLL MegaWizard (c0=100MHz, c1=100MHz -108°,
// c2=25MHz, c3=25.175MHz). En attendant, toutes les sorties recopient l'horloge.
module soc_pll(input wire inclk0, output wire c0, c1, c2, c3);
    assign c0 = inclk0; assign c1 = inclk0; assign c2 = inclk0; assign c3 = inclk0;
endmodule
