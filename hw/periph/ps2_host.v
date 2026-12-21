// ============================================================================
//  ps2_host.v — Hôte PS/2 dual pour DE2-115 (clavier + souris)
//
//  Les lignes PS/2 (CLK, DAT) sont open-drain avec pull-up : on ne force
//  jamais qu'à 0, sinon on relâche (Z). PS2_CLK/PS2_DAT = clavier (G6/H5),
//  PS2_CLK2/PS2_DAT2 = souris (G5/F5).
//
//  RX (écoute) : front descendant de CLK (horloge générée par le périphérique,
//  10-16,7 kHz) -> on décale DAT dans une trame 11 bits : start(0), 8 données
//  (LSB d'abord), parité impaire, stop(1). Octet validé -> FIFO 16 octets.
//  TX (envoi d'une commande, ex 0xF4 souris) : CLK forcé à 0 >= 100 µs
//  (inhibit), puis DAT à 0 (request-to-send), on relâche CLK, on attend le
//  front descendant de l'horloge esclave, puis on pose chaque bit sur front
//  montant (l'esclave échantillonne sur front descendant), stop, relâche.
//
//  Registres MMIO (base 0x2000_00E0, 2 canaux de 16 octets : ch = bit4 de
//  l'offset, canal 0 = clavier, canal 1 = souris) :
//    ch+0x00 CTRL   (RW) bit0=rx_en, bit1=irq_en, bit2=tx_go (auto-clear, envoie TX_DATA)
//    ch+0x04 STATUS (RO) bit0=rx_valid, bit1=overrun, bit2=tx_busy, bit3=frame_err,
//                        bit4=clk_lvl, bit5=dat_lvl, [15:8]=nb octets FIFO
//    ch+0x08 RX_DATA (RO) lecture = pop FIFO (0xFFFFFFFF si vide)
//    ch+0x0C TX_DATA (RW) octet à envoyer
//  IRQ : ligne 24 (IRQ_PS2) quand un octet entre dans une FIFO (si irq_en).
// ============================================================================
`default_nettype none

module ps2_host (
    input  wire        clk, rstn,
    // Registres CPU
    input  wire        reg_sel,
    input  wire [4:0]  reg_off,     // [4]=canal, [3:2]=registre
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,
    // Broches PS/2 (open-drain)
    inout  wire        ps2_clk0, ps2_dat0,   // canal 0 : clavier
    inout  wire        ps2_clk1, ps2_dat1,   // canal 1 : souris
    output wire        irq
);

    wire [31:0] rdata0, rdata1;
    wire irq0, irq1;

    always @(*) begin
        if (reg_sel && !reg_we)
            reg_rdata = reg_off[4] ? rdata1 : rdata0;
        else
            reg_rdata = 32'h0;
    end

    always @(posedge clk or negedge rstn) begin
        if (!rstn) reg_ready <= 1;
        else        reg_ready <= 1;
    end

    assign irq = irq0 | irq1;

    ps2_channel u_ch0 (.clk(clk), .rstn(rstn),
        .ps2_clk(ps2_clk0), .ps2_dat(ps2_dat0),
        .reg_sel(reg_sel && !reg_off[4]), .reg_off(reg_off[3:2]),
        .reg_wdata(reg_wdata), .reg_wstrb(reg_wstrb),
        .reg_we(reg_we && !reg_off[4]),
        .reg_rdata(rdata0), .irq(irq0));

    ps2_channel u_ch1 (.clk(clk), .rstn(rstn),
        .ps2_clk(ps2_clk1), .ps2_dat(ps2_dat1),
        .reg_sel(reg_sel &&  reg_off[4]), .reg_off(reg_off[3:2]),
        .reg_wdata(reg_wdata), .reg_wstrb(reg_wstrb),
        .reg_we(reg_we &&  reg_off[4]),
        .reg_rdata(rdata1), .irq(irq1));

endmodule

// ============================================================================
//  ps2_channel — un canal PS/2 (RX FIFO + TX hôte + registres)
// ============================================================================
module ps2_channel (
    input  wire        clk, rstn,
    inout  wire        ps2_clk, ps2_dat,
    input  wire        reg_sel,
    input  wire [1:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output wire        irq
);

    // ---- registres ----
    reg [1:0]  ctrl;          // [0]=rx_en [1]=irq_en  (bit2 tx_go géré par le FSM TX)
    reg        tx_go;
    reg        overrun;
    reg        frame_err;
    reg        tx_busy;
    reg [7:0]  tx_data;

    // ---- synchro broches (2FF, lignes idle haut grâce aux pull-up) ----
    reg [1:0] clk_s, dat_s;
    wire clk_fall =  clk_s[1] & ~clk_s[0];
    wire clk_rise = ~clk_s[1] &  clk_s[0];
    wire dat_bit  =  dat_s[0];

    // ---- RX : trame 11 bits ----
    reg [3:0]  rx_cnt;
    reg [10:0] rx_shift;
    reg [7:0]  fifo [0:15];
    reg [4:0]  wptr, rptr;
    wire [4:0] count    = wptr - rptr;
    wire       rx_valid = (count != 5'd0);
    wire       fifo_full= (count == 5'd16);
    wire [10:0] frame   = {dat_bit, rx_shift[10:1]};
    wire frame_ok = (frame[0] == 1'b0) && (frame[10] == 1'b1) && ((^frame[9:1]) == 1'b1);
    wire rx_push  = ctrl[0] && !tx_busy && clk_fall && (rx_cnt == 4'd10) && frame_ok && !fifo_full;
    assign irq = ctrl[1] && rx_push;

    // ---- TX ----
    localparam TX_IDLE=3'd0, TX_INH=3'd1, TX_RTS=3'd2, TX_WAIT=3'd3, TX_BITS=3'd4, TX_REL=3'd5;
    reg [2:0]  tx_st;
    reg [3:0]  tx_bit;
    reg [16:0] tx_cnt;
    reg [10:0] tx_frame;      // {stop=1, parité, 8 data, start=0}
    reg        tx_clk_drv;  // 1 = on force CLK à 0
    reg        tx_dat_drv;  // 1 = on pilote DAT
    reg        tx_dat_val;  // valeur du bit (on ne force que les 0, les 1 = Z/pull-up)

    assign ps2_clk = tx_clk_drv ? 1'b0 : 1'bZ;
    assign ps2_dat = (tx_dat_drv && !tx_dat_val) ? 1'b0 : 1'bZ;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            clk_s <= 2'b11; dat_s <= 2'b11;
            ctrl <= 0; tx_go <= 0; overrun <= 0; frame_err <= 0; tx_busy <= 0;
            tx_data <= 0; tx_st <= TX_IDLE; tx_bit <= 0; tx_cnt <= 0; tx_frame <= 0;
            tx_clk_drv <= 0; tx_dat_drv <= 0; tx_dat_val <= 1;
            rx_cnt <= 0; rx_shift <= 0; wptr <= 0; rptr <= 0;
            reg_rdata <= 0;
        end else begin
            clk_s <= {clk_s[0], ps2_clk};
            dat_s <= {dat_s[0], ps2_dat};

            // ---- RX ----
            if (ctrl[0] && !tx_busy && clk_fall) begin
                rx_shift <= {dat_bit, rx_shift[10:1]};
                if (rx_cnt == 4'd10) begin
                    if (frame_ok) begin
                        if (fifo_full) overrun <= 1;
                        else begin
                            fifo[wptr[3:0]] <= frame[8:1];
                            wptr <= wptr + 1;
                        end
                    end else frame_err <= 1;
                    rx_cnt <= 0;
                end else rx_cnt <= rx_cnt + 1;
            end

            // ---- TX ----
            case (tx_st)
                TX_IDLE: begin
                    tx_clk_drv <= 0; tx_dat_drv <= 0; tx_busy <= 0;
                    if (tx_go) begin
                        tx_go    <= 0;
                        tx_busy  <= 1;
                        tx_frame <= {1'b1, ~(^tx_data), tx_data, 1'b0}; // stop,parité,data,start
                        tx_clk_drv <= 1;      // inhibit : CLK forcé à 0
                        tx_cnt   <= 17'd6000;   // 120 µs à 50 MHz
                        tx_st    <= TX_INH;
                    end
                end
                TX_INH: begin // CLK à 0 >= 100 µs, puis DAT à 0 (request-to-send)
                    if (tx_cnt == 0) begin
                        tx_dat_drv <= 1; tx_dat_val <= 1'b0;  // start bit déjà à 0
                        tx_cnt <= 17'd1000;                   // 20 µs
                        tx_st  <= TX_RTS;
                    end else tx_cnt <= tx_cnt - 1;
                end
                TX_RTS: begin // relâche CLK, attend le 1er front descendant esclave
                    if (tx_cnt == 0) begin
                        tx_clk_drv <= 0;
                        tx_cnt <= 17'd50000;   // 1 ms de timeout
                        tx_st  <= TX_WAIT;
                    end else tx_cnt <= tx_cnt - 1;
                end
                TX_WAIT: begin
                    if (tx_cnt == 0) begin   // timeout -> abandon
                        tx_st <= TX_IDLE; tx_busy <= 0;
                    end else begin
                        tx_cnt <= tx_cnt - 1;
                        if (clk_fall) begin tx_bit <= 1; tx_cnt <= 17'd50000; tx_st <= TX_BITS; end
                    end
                end
                TX_BITS: begin // sur front montant on pose le bit suivant (échantillonné sur front descendant)
                    if (tx_cnt == 0) begin
                        tx_st <= TX_IDLE; tx_busy <= 0;
                    end else begin
                        if (clk_rise) begin
                            tx_cnt <= 17'd50000;
                            if (tx_bit == 4'd11) begin
                                tx_st <= TX_REL; tx_cnt <= 17'd5000;  // 100 µs (ACK)
                            end else begin
                                tx_dat_val <= tx_frame[tx_bit];
                                tx_bit <= tx_bit + 1;
                            end
                        end else tx_cnt <= tx_cnt - 1;
                    end
                end
                TX_REL: begin
                    if (tx_cnt == 0) begin
                        tx_dat_drv <= 0; tx_busy <= 0; tx_st <= TX_IDLE;
                    end else tx_cnt <= tx_cnt - 1;
                end
                default: tx_st <= TX_IDLE;
            endcase

            // ---- registres MMIO ----
            if (reg_sel && reg_we) begin
                case (reg_off)
                    2'b00: begin ctrl <= reg_wdata[1:0]; if (reg_wdata[2]) tx_go <= 1; end
                    2'b01: ;                            // STATUS (RO)
                    2'b10: ;                            // RX_DATA (RO, pop à la lecture)
                    2'b11: tx_data <= reg_wdata[7:0];
                endcase
            end
            if (reg_sel && !reg_we) begin
                case (reg_off)
                    2'b00: reg_rdata <= {29'd0, tx_go, ctrl};
                    2'b01: reg_rdata <= {16'd0, count[4:0], 2'b00, dat_s[0], clk_s[0],
                                         frame_err, tx_busy, overrun, rx_valid};
                    2'b10: reg_rdata <= rx_valid ? {24'd0, fifo[rptr[3:0]]} : 32'hFFFFFFFF;
                    2'b11: reg_rdata <= {24'd0, tx_data};
                endcase
                if (reg_off == 2'b10 && rx_valid) rptr <= rptr + 1;   // pop FIFO
            end
        end
    end

endmodule
`default_nettype wire
