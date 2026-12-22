`timescale 1ns/1ps
module tb_vga;
  reg clk_vga = 0, clk_sys = 0, rstn = 0;
  always #20 clk_vga = ~clk_vga;   // 25 MHz
  always #10 clk_sys = ~clk_sys;   // 50 MHz

  // ---- modèle puce SRAM 512K x 16 ----
  reg [15:0] mem [0:524287];
  wire [19:0] SRAM_ADDR;
  wire [15:0] SRAM_DQ;
  wire SRAM_CE_N, SRAM_OE_N, SRAM_WE_N, SRAM_LB_N, SRAM_UB_N;
  assign SRAM_DQ = (SRAM_CE_N==1'b0 && SRAM_OE_N==1'b0) ? mem[SRAM_ADDR[18:0]] : 16'hZZZZ;
  always @(posedge clk_vga)
    if (SRAM_CE_N==1'b0 && SRAM_WE_N==1'b0) mem[SRAM_ADDR[18:0]] <= SRAM_DQ;

  // ---- DUT ----
  wire [18:0] fb_addr; wire [15:0] fb_data; wire fb_valid;
  reg  sys_req; reg [18:0] sys_addr; reg [15:0] sys_wdata; reg sys_we;
  wire sys_ready; wire [15:0] sys_rdata;
  wire [7:0] vr, vg, vb; wire hs, vs, blank_n, sync_n;

  sram_interface u_sram (.clk_vga(clk_vga), .clk_sys(clk_sys), .rstn(rstn),
    .vga_addr(fb_addr), .vga_data(fb_data), .vga_data_valid(fb_valid), .vga_lock(1'b0),
    .sys_req(sys_req), .sys_addr(sys_addr), .sys_wdata(sys_wdata), .sys_we(sys_we),
    .sys_ready(sys_ready), .sys_rdata(sys_rdata),
    .SRAM_ADDR(SRAM_ADDR), .SRAM_DQ(SRAM_DQ), .SRAM_CE_N(SRAM_CE_N), .SRAM_OE_N(SRAM_OE_N),
    .SRAM_WE_N(SRAM_WE_N), .SRAM_LB_N(SRAM_LB_N), .SRAM_UB_N(SRAM_UB_N));

  vga_controller u_vga (.clk(clk_vga), .rstn(rstn), .fb_addr(fb_addr), .fb_data(fb_data),
    .fb_valid(fb_valid), .vmode(3'b001), .vlock(1'b0),
    .vga_r(vr), .vga_g(vg), .vga_b(vb), .vga_hs(hs), .vga_vs(vs),
    .vga_blank_n(blank_n), .vga_sync_n(sync_n));

  // ---- maître sys façon pont 32->16 (LO, GAP 3 cyc, HI) ----
  task sys_access(input [18:0] a, input [15:0] d, input we);
    begin
      @(posedge clk_sys);
      sys_req = 1; sys_addr = a; sys_wdata = d; sys_we = we;
      while (!sys_ready) @(posedge clk_sys);
      sys_req = 0; sys_we = 0;
    end
  endtask
  task wr32(input [18:0] base, input [31:0] w);
    begin
      sys_access(base,   w[15:0],  1'b1);
      repeat (3) @(posedge clk_sys);       // GAP pont
      sys_access(base+1, w[31:16], 1'b1);
    end
  endtask
  task rd32(input [18:0] base, output [31:0] r);
    reg [15:0] lo, hi;
    begin
      sys_access(base,   16'h0, 1'b0); lo = sys_rdata;
      repeat (3) @(posedge clk_sys);
      sys_access(base+1, 16'h0, 1'b0); hi = sys_rdata;
      r = {hi, lo};
    end
  endtask

  // ---- capture du flux VGA ----
  integer my_h = 0, my_v = 0, frame = 0;
  reg img [0:524799];   // 640*525 : 1 = pixel allumé (non noir)
  always @(posedge clk_vga) begin
    if (blank_n === 1'b1 && my_h < 640 && my_v < 480)
      img[my_v*640 + my_h] <= ((vr!=0)||(vg!=0)||(vb!=0));
    my_h <= my_h + 1;
    if (my_h == 799) begin my_h <= 0; my_v <= (my_v==524)?0:my_v+1; if (my_v==524) frame <= frame+1; end
  end

  // motif texte : "1P" en col 54 ligne 0, "0p" en col 54 ligne 1  (identique bootloader)
  reg [31:0] mask4 [0:15];
  reg [7:0] font_1 [0:7];
  reg [7:0] font_P [0:7];
  reg [7:0] font_0 [0:7];
  reg [7:0] font_p [0:7];

  task putchar(input integer col, input integer line, input [7:0] g0,g1,g2,g3,g4,g5,g6,g7, input [7:0] fg);
    integer r; reg [7:0] g [0:7]; reg [31:0] fgw, p;
    begin
      g[0]=g0;g[1]=g1;g[2]=g2;g[3]=g3;g[4]=g4;g[5]=g5;g[6]=g6;g[7]=g7;
      fgw = {fg,fg,fg,fg};
      p = line*1280 + col*2;
      for (r=0;r<8;r=r+1) begin
        wr32(p,     mask4[g[r] >> 4] & fgw);
        wr32(p+1,   mask4[g[r] & 15] & fgw);
        p = p + 160;
      end
    end
  endtask

  integer x, y, errors;
  reg [31:0] got, exp;
  initial begin
    mask4[0]=32'h00000000; mask4[1]=32'hFF000000; mask4[2]=32'h00FF0000; mask4[3]=32'hFFFF0000;
    mask4[4]=32'h0000FF00; mask4[5]=32'hFF00FF00; mask4[6]=32'h00FFFF00; mask4[7]=32'hFFFFFF00;
    mask4[8]=32'h000000FF; mask4[9]=32'hFF0000FF; mask4[10]=32'h00FF00FF; mask4[11]=32'hFFFF00FF;
    mask4[12]=32'h0000FFFF; mask4[13]=32'hFF00FFFF; mask4[14]=32'h00FFFFFF; mask4[15]=32'hFFFFFFFF;
    font_1[0]=8'h18; font_1[1]=8'h38; font_1[2]=8'h18; font_1[3]=8'h18;
    font_1[4]=8'h18; font_1[5]=8'h18; font_1[6]=8'h7E; font_1[7]=8'h00;
    font_P[0]=8'h7C; font_P[1]=8'h66; font_P[2]=8'h66; font_P[3]=8'h7C;
    font_P[4]=8'h60; font_P[5]=8'h60; font_P[6]=8'h60; font_P[7]=8'h00;
    font_0[0]=8'h3C; font_0[1]=8'h66; font_0[2]=8'h6E; font_0[3]=8'h76;
    font_0[4]=8'h66; font_0[5]=8'h66; font_0[6]=8'h3C; font_0[7]=8'h00;
    font_p[0]=8'h00; font_p[1]=8'h7C; font_p[2]=8'h66; font_p[3]=8'h66;
    font_p[4]=8'h7C; font_p[5]=8'h60; font_p[6]=8'h60; font_p[7]=8'h00;

    sys_req=0; sys_we=0; sys_addr=0; sys_wdata=0;
    repeat (10) @(posedge clk_vga);
    rstn = 1;
    repeat (100) @(posedge clk_vga);

    // efface tout le bloc 1 (fond noir) : 76800 mots 32 bits
    for (x = 0; x < 76800; x = x + 1) wr32(x*2, 32'h00000000);

    // écrit "0p" ligne 0 col 54 et "1P" ligne 1 col 54 (pendant que le VGA tourne)
    putchar(54, 0, font_0[0],font_0[1],font_0[2],font_0[3],font_0[4],font_0[5],font_0[6],font_0[7], 8'hFF);
    putchar(55, 0, font_p[0],font_p[1],font_p[2],font_p[3],font_p[4],font_p[5],font_p[6],font_p[7], 8'hFF);
    putchar(54, 1, font_1[0],font_1[1],font_1[2],font_1[3],font_1[4],font_1[5],font_1[6],font_1[7], 8'hFF);
    putchar(55, 1, font_P[0],font_P[1],font_P[2],font_P[3],font_P[4],font_P[5],font_P[6],font_P[7], 8'hFF);

    // vérif readback SRAM : mot 32 bits en (line=0,col=54) row 6 = 0x7E -> w0=mask4[7]=0x00FFFF00, w1=mask4[14]=0x00FFFFFF
    rd32(0*1280 + 54*2 + 6*160, got);   exp = {mask4[14], mask4[7]};
    if (got !== exp) $display("READBACK KO row6: got=%h exp=%h", got, exp); else $display("READBACK OK row6: %h", got);
    rd32(0*1280 + 54*2 + 0*160, got);   exp = {mask4[1], mask4[8]};
    if (got !== exp) $display("READBACK KO row0: got=%h exp=%h", got, exp); else $display("READBACK OK row0: %h", got);

    // laisse le VGA tourner 3 trames puis capture
    repeat (3*525*800) @(posedge clk_vga);

    $display("---- rendu VGA x=428..452, y=0..17 ----");
    for (y = 0; y < 18; y = y + 1) begin
      for (x = 428; x < 452; x = x + 1)
        $write("%s", img[y*640+x] ? "#" : ".");
      $write("\n");
    end
    $display("frame=%0d", frame);
    $finish;
  end
endmodule
