// ============================================================================
//  gpio.v — GPIO memory-mapped (LEDs, 7-seg, switches, keys)
//    +0x00 : OUT (W: [8:0]=LEDG, [26:9]=LEDR)
//    +0x04 : IN  (R: [3:0]=KEY, [21:4]=SW)
//    +0x08 : SEG7 (W: 32 bits → 8 digits hex)
// ============================================================================
`default_nettype none
module gpio (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    output wire [8:0]  ledg, output wire [17:0] ledr,
    output wire [6:0]  hex0,hex1,hex2,hex3,hex4,hex5,hex6,hex7,
    input  wire [3:0]  key, input  wire [17:0] sw
);
    reg [31:0] out_reg, seg7_reg;
    assign ledg = out_reg[8:0];
    assign ledr = out_reg[26:9];
    seg7_dec h0(.seg(hex0),.hex(seg7_reg[3:0]));
    seg7_dec h1(.seg(hex1),.hex(seg7_reg[7:4]));
    seg7_dec h2(.seg(hex2),.hex(seg7_reg[11:8]));
    seg7_dec h3(.seg(hex3),.hex(seg7_reg[15:12]));
    seg7_dec h4(.seg(hex4),.hex(seg7_reg[19:16]));
    seg7_dec h5(.seg(hex5),.hex(seg7_reg[23:20]));
    seg7_dec h6(.seg(hex6),.hex(seg7_reg[27:24]));
    seg7_dec h7(.seg(hex7),.hex(seg7_reg[31:28]));

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin out_reg<=0; seg7_reg<=0; rdata<=0; ready<=1; end
        else begin
            ready <= 1;
            if (sel && we) case (addr)
                2'b00: out_reg  <= wdata;
                2'b10: seg7_reg <= wdata;
            endcase
            if (sel && !we) case (addr)
                2'b00: rdata <= out_reg;
                2'b01: rdata <= {10'b0, sw, key};
                2'b10: rdata <= seg7_reg;
                default: rdata <= 0;
            endcase
        end
    end
endmodule

module seg7_dec(output reg [6:0] seg, input wire [3:0] hex);
    always @(*) case (hex)
        4'h0:seg=7'b1000000; 4'h1:seg=7'b1111001; 4'h2:seg=7'b0100100;
        4'h3:seg=7'b0110000; 4'h4:seg=7'b0011001; 4'h5:seg=7'b0010010;
        4'h6:seg=7'b0000010; 4'h7:seg=7'b1111000; 4'h8:seg=7'b0000000;
        4'h9:seg=7'b0011000; 4'hA:seg=7'b0001000; 4'hB:seg=7'b0000011;
        4'hC:seg=7'b1000110; 4'hD:seg=7'b0100001; 4'hE:seg=7'b0000110;
        4'hF:seg=7'b0001110;
    endcase
endmodule
`default_nettype wire
