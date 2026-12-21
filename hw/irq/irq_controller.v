// ============================================================================
//  irq_controller.v — Contrôleur d'interruptions pour PicoRV32 (32 lignes IRQ)
//
//  Sources d'interruption (mappées sur irq[31:0] du PicoRV32) :
//
//   IRQ#  Source                    Description
//   ----  -----------------------   ------------------------------------------
//   0     Timer 0                   Timer 32 bits 0 a atteint sa valeur
//   1     Timer 1                   Timer 32 bits 1
//   2     Timer 2                   Timer 32 bits 2
//   3     Timer 3                   Timer 32 bits 3
//   4     GPIO front montant 0    GPIO[0] rising edge
//   5     GPIO front montant 1    GPIO[1] rising edge
//   6     GPIO front montant 2    GPIO[2] rising edge
//   7     GPIO front montant 3    GPIO[3] rising edge
//   8     GPIO front descendant 0   GPIO[0] falling edge
//   9     GPIO front descendant 1   GPIO[1] falling edge
//   10    GPIO front descendant 2   GPIO[2] falling edge
//   11    GPIO front descendant 3   GPIO[3] falling edge
//   12    VGA VSync (fin image)    Fin d'affichage d'une frame VGA → ideal
//                                 pour DMA nouvelle image SDRAM→SRAM
//   13    UART système RX           Caractère reçu sur UART sys 460800
//   14    DMA done                  Transfert DMA terminé
//   15    SD card                   SD card prête / IRQ
//   16    I2C master                Transaction I2C master terminée
//   17    I2C slave                 Adresse match / données reçues
//   18    SPI master                Transfert SPI master terminé
//   19    SPI slave                 Données reçues en slave
//   20    UART app RX               UART application
//   21    Image                     Transfert image terminé (caméra/DMA)
//   22-31 Réservé
//
//  Registres memory-mapped (@ 0x2000_0400) :
//    +0x00 IRQ_STATUS   (R)  : bits pending (1 = IRQ en attente)
//    +0x04 IRQ_ENABLE   (R/W): masque (1 = autorisée)
//    +0x08 IRQ_CLEAR    (W)  : écrire 1 sur un bit pour acquitter
//    +0x0C IRQ_RAW      (R)  : état brut des sources (sans masque)
//
//  Timers (4 × 32 bits, @ 0x2000_0440 + n*0x10) :
//    +0x00 VALUE  (R/W) : valeur courante du compteur
//    +0x04 COMPARE(R/W) : valeur de comparaison → IRQ quand VALUE >= COMPARE
//    +0x08 CTRL   (R/W) : bit0=enable, bit1=auto_reload
//
//  GPIO edge detection (@ 0x2000_0480) :
//    +0x00 GPIO_IN   (R)   : état actuel des 4 GPIO d'IRQ
//    +0x04 EDGE_CFG  (R/W) : bit n = 1 → front montant, 0 → front descendant
// ============================================================================
`default_nettype none

module irq_controller (
    input  wire        clk,
    input  wire        rstn,

    // Registres CPU
    input  wire        reg_sel,
    input  wire [7:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // Sources externes d'IRQ
    input  wire        vga_vsync,        // fin d'affichage frame VGA
    input  wire        uart_sys_rx,    // caractère reçu UART sys
    input  wire        dma_done,
    input  wire        sd_irq,
    input  wire        i2c_master_irq,
    input  wire        i2c_slave_irq,
    input  wire        spi_master_irq,
    input  wire        spi_slave_irq,
    input  wire        uart_app_rx,
    input  wire        image_done,       // transfert image terminé
    input  wire        ps2_irq,          // hôte PS/2 : octet reçu (FIFO non vide)

    // GPIO pour edge detection (4 entrées)
    input  wire [3:0]  gpio_irq_in,

    // Sortie vers PicoRV32
    output wire [31:0] irq_out
);

    // ---- Registres IRQ ----
    reg [31:0] irq_status;    // pending
    reg [31:0] irq_enable;    // mask
    wire [31:0] irq_raw;      // sources brutes

    // ---- Timers 32 bits (4) ----
    reg [31:0] timer_value [0:3];
    reg [31:0] timer_compare [0:3];
    reg [31:0] timer_ctrl [0:3];
    wire [3:0]  timer_irq;

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : timers
            always @(posedge clk or negedge rstn) begin
                if (!rstn) begin
                    timer_value[gi]   <= 0;
                    timer_compare[gi] <= 32'hFFFFFFFF;
                    timer_ctrl[gi]    <= 0;
                end else begin
                    if (timer_ctrl[gi][0]) begin  // enable
                        if (timer_value[gi] >= 32'hFFFFFFFF)
                            timer_value[gi] <= timer_ctrl[gi][1] ? 0 : 32'hFFFFFFFF;
                        else
                            timer_value[gi] <= timer_value[gi] + 1;
                    end
                    // Si auto_reload et atteint compare → reset
                    if (timer_ctrl[gi][1] && timer_value[gi] >= timer_compare[gi])
                        timer_value[gi] <= 0;
                    // Écriture registre CPU sur ce timer (prioritaire sur le comptage)
                    if (reg_sel && reg_we && reg_off >= 8'h40 && reg_off < 8'h80
                        && t_sel == gi[1:0]) begin
                        case (reg_off[3:2])
                            2'b00: timer_value[gi]   <= reg_wdata;
                            2'b01: timer_compare[gi] <= reg_wdata;
                            2'b10: timer_ctrl[gi]    <= reg_wdata;
                        endcase
                    end
                end
            end
            assign timer_irq[gi] = (timer_value[gi] >= timer_compare[gi]) && timer_ctrl[gi][0];
        end
    endgenerate

    // ---- Edge detection GPIO (4 entrées) ----
    reg [3:0] gpio_prev;
    reg [3:0] edge_cfg;       // 1=rising, 0=falling pour chaque GPIO
    wire [3:0] gpio_rising, gpio_falling;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            gpio_prev <= 4'b0;
        end else begin
            gpio_prev <= gpio_irq_in;
        end
    end

    assign gpio_rising  = gpio_irq_in & ~gpio_prev;   // front montant
    assign gpio_falling = ~gpio_irq_in & gpio_prev;   // front descendant

    // Sélection selon edge_cfg : si edge_cfg[i]=1 → rising, sinon falling
    wire [3:0] gpio_edge;
    wire [1:0] t_sel;          // sélection timer (déclaré au niveau module)
    assign t_sel = reg_off[5:4];
    assign gpio_edge[0] = edge_cfg[0] ? gpio_rising[0]  : gpio_falling[0];
    assign gpio_edge[1] = edge_cfg[1] ? gpio_rising[1]  : gpio_falling[1];
    assign gpio_edge[2] = edge_cfg[2] ? gpio_rising[2]  : gpio_falling[2];
    assign gpio_edge[3] = edge_cfg[3] ? gpio_rising[3]  : gpio_falling[3];

    // ---- Agrégation des sources brutes ----
    // irq_raw[0..3]   = timers
    // irq_raw[4..7]   = GPIO rising (edge_cfg=1) ou front sélectionné
    // irq_raw[8..11]  = GPIO falling
    // irq_raw[12]     = VGA vsync
    // irq_raw[13]     = UART sys RX
    // irq_raw[14]     = DMA done
    // irq_raw[15]     = SD
    // irq_raw[16]     = I2C master
    // irq_raw[17]     = I2C slave
    // irq_raw[18]     = SPI master
    // irq_raw[19]     = SPI slave
    // irq_raw[20]     = UART app RX
    // irq_raw[21]     = Image done
    // irq_raw[24]     = PS/2 (octet reçu)
    assign irq_raw = {
        7'b0,                           // [31:25] réservé
        ps2_irq,                        // [24]
        2'b0,                           // [23:22] réservé
        image_done,                     // [21]
        uart_app_rx,                    // [20]
        spi_slave_irq,                  // [19]
        spi_master_irq,                 // [18]
        i2c_slave_irq,                  // [17]
        i2c_master_irq,                 // [16]
        sd_irq,                        // [15]
        dma_done,                       // [14]
        uart_sys_rx,                    // [13]
        vga_vsync,                      // [12]
        gpio_falling[3],               // [11]
        gpio_falling[2],               // [10]
        gpio_falling[1],               // [9]
        gpio_falling[0],               // [8]
        gpio_rising[3],                // [7]
        gpio_rising[2],                // [6]
        gpio_rising[1],                // [5]
        gpio_rising[0],                // [4]
        timer_irq[3],                   // [3]
        timer_irq[2],                   // [2]
        timer_irq[1],                   // [1]
        timer_irq[0]                    // [0]
    };

    // ---- Latch des IRQ pending (front montant) ----
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            irq_status <= 0;
        end else begin
            // Set sur front montant des sources
            irq_status <= irq_status | irq_raw;
            // Clear par écriture CPU
            if (reg_sel && reg_we && reg_off == 8'h08 && reg_wstrb[0])
                irq_status[7:0]   <= irq_status[7:0]   & ~reg_wdata[7:0];
            if (reg_sel && reg_we && reg_off == 8'h08 && reg_wstrb[1])
                irq_status[15:8]  <= irq_status[15:8]  & ~reg_wdata[15:8];
            if (reg_sel && reg_we && reg_off == 8'h08 && reg_wstrb[2])
                irq_status[23:16] <= irq_status[23:16] & ~reg_wdata[23:16];
            if (reg_sel && reg_we && reg_off == 8'h08 && reg_wstrb[3])
                irq_status[31:24] <= irq_status[31:24] & ~reg_wdata[31:24];
        end
    end

    // ---- Sortie vers PicoRV32 : pending AND enable ----
    assign irq_out = irq_status & irq_enable;

    // ---- Accès registres CPU ----
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            reg_rdata  <= 0;
            reg_ready  <= 1;
            irq_enable <= 0;
            edge_cfg   <= 4'b1111;
        end else begin
            reg_ready <= 1;
            // Registres IRQ globaux : 0x00-0x0F
            if (reg_off < 8'h10) begin
                if (reg_we) begin
                    case (reg_off[3:2])
                        2'b00: if (reg_wstrb[0]) irq_enable[7:0]   <= reg_wdata[7:0];   // 0x04
                        2'b01: if (reg_wstrb[0]) irq_enable[15:8]  <= reg_wdata[15:8];
                        2'b10: if (reg_wstrb[0]) irq_enable[23:16] <= reg_wdata[23:16];
                        2'b11: if (reg_wstrb[0]) irq_enable[31:24] <= reg_wdata[31:24];
                    endcase
                end else begin
                    case (reg_off[3:2])
                        2'b00: reg_rdata <= irq_status;   // 0x00 STATUS
                        2'b01: reg_rdata <= irq_enable;   // 0x04 ENABLE
                        2'b10: reg_rdata <= irq_raw;      // 0x08 RAW (lecture seule)
                        2'b11: reg_rdata <= irq_out;      // 0x0C active
                    endcase
                end
            end
            // Timers : 0x40 + n*0x10
            else if (reg_off >= 8'h40 && reg_off < 8'h80) begin
                if (!reg_we) begin
                    case (reg_off[3:2])
                        2'b00: reg_rdata <= timer_value[t_sel];
                        2'b01: reg_rdata <= timer_compare[t_sel];
                        2'b10: reg_rdata <= timer_ctrl[t_sel];
                        2'b11: reg_rdata <= {28'b0, timer_irq};
                    endcase
                end
            end
            // GPIO edge : 0x80
            else if (reg_off == 8'h80) begin
                if (reg_we) edge_cfg <= reg_wdata[3:0];
                else        reg_rdata <= {28'b0, gpio_irq_in};
            end
        end
    end

endmodule
`default_nettype wire
