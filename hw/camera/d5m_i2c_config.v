// ============================================================================
//  d5m_i2c_config.v — Configuration SCCB/I2C de l'OV5640 (caméra D5M)
//
//  Protocole SCCB (Serial Camera Control Bus) = I2C-like :
//    - Adresse esclave OV5640 : 0x78 (write) / 0x79 (read)
//    - SCLK = D5M_SCLK, SDATA = D5M_SDATA (bidirectionnel)
//
//  Séquence d'init typique (résolution 640x480, RAW10, 30fps) :
//    1. Reset via D5M_RESET_N
//    2. Attente 10ms
//    3. Écriture des registres de config (liste ci-dessous)
//
//  Interface avec le bus système via registres MMIO.
// ============================================================================
`default_nettype none

module d5m_i2c_config (
    input  wire        clk,           // 50 MHz système
    input  wire        rstn,

    // Registres MMIO
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // Interface I2C/SCCB vers D5M
    output wire        sclk,
    inout  wire        sdata,

    // Status
    output wire        init_done,
    output wire        busy,
    output reg         irq
);

    // Registres internes
    // 0x00 CTRL : bit0=start_init, bit1=soft_reset
    // 0x04 STATUS : bit0=busy, bit1=done, bit2=ack_error
    // 0x08 REG_ADDR : adresse registre OV5640 (16 bits)
    // 0x0C REG_DATA : donnée à écrire (8 bits)
    // 0x10 REG_WCMD : bit0=write, bit1=read, bit0 of wdata = start
    reg [31:0] ctrl_reg;
    reg [15:0] reg_addr;
    reg [7:0]  reg_data;
    reg        start_op;

    assign busy      = state != S_IDLE;
    assign init_done = done_flag;

    // ---- Table de configuration OV5640 pour 640x480 RAW ----
    // (sous-ensemble des registres essentiels — à compléter selon datasheet)
    localparam N_CONFIG = 20;
    reg [15:0] cfg_addr [0:N_CONFIG-1];
    reg [7:0]  cfg_data [0:N_CONFIG-1];
    reg [7:0]  cfg_idx;

    initial begin
        // Config de base OV5640 : 640x480, 30fps, RAW10, PLL bypass
        cfg_addr[0]  = 16'h3103; cfg_data[0]  = 8'h11; // PLL bypass, clock enable
        cfg_addr[1]  = 16'h3008; cfg_data[1]  = 8'h82; // software reset
        cfg_addr[2]  = 16'h3008; cfg_data[2]  = 8'h02; // wake up
        cfg_addr[3]  = 16'h3103; cfg_data[3]  = 8'h03; // PLL: 0x03 = 10MHz→48MHz
        cfg_addr[4]  = 16'h3017; cfg_data[4]  = 8'hFF; // PAD output enable
        cfg_addr[5]  = 16'h3018; cfg_data[5]  = 8'hFF;
        cfg_addr[6]  = 16'h3630; cfg_data[6]  = 8'h00;
        cfg_addr[7]  = 16'h3631; cfg_data[7]  = 8'h00;
        cfg_addr[8]  = 16'h3702; cfg_data[8]  = 8'hE0;
        cfg_addr[9]  = 16'h3703; cfg_data[9]  = 8'hE0;
        cfg_addr[10] = 16'h3704; cfg_data[10] = 8'hC0;
        cfg_addr[11] = 16'h3705; cfg_data[11] = 8'hC0; //ISP
        cfg_addr[12] = 16'h3800; cfg_data[12] = 8'h00; // TIMING X start H
        cfg_addr[13] = 16'h3801; cfg_data[13] = 8'h00;
        cfg_addr[14] = 16'h3802; cfg_data[14] = 8'h00; // Y start H
        cfg_addr[15] = 16'h3804; cfg_data[15] = 16'h05; // X end = 1296 → 640x480
        cfg_addr[16] = 16'h3806; cfg_data[16] = 16'h03; // Y end
        cfg_addr[17] = 16'h3808; cfg_data[17] = 8'h02; // width = 640
        cfg_addr[18] = 16'h380A; cfg_data[18] = 8'h01; // height = 480
        cfg_addr[19] = 16'h3034; cfg_data[19] = 8'h1A; // PLL ctrl
        cfg_idx = 0;
    end

    // ---- FSM I2C/SCCB ----
    localparam S_IDLE       = 3'd0;
    localparam S_START      = 3'd1;
    localparam S_SEND_ADDR  = 3'd2;
    localparam S_SEND_REG_H = 3'd3;
    localparam S_SEND_REG_L = 3'd4;
    localparam S_SEND_DATA  = 3'd5;
    localparam S_ACK        = 3'd6;
    localparam S_STOP       = 3'd7;

    reg [2:0]  state;
    reg [7:0]  bit_cnt;
    reg [7:0]  shift_reg;
    reg        sclk_reg;
    reg        sdata_out;
    reg        sdata_oe;
    reg        done_flag;
    reg        ack_error;
    reg [15:0] clk_div_cnt;

    localparam I2C_DIV = 250;  // 50MHz / 250 = 200kHz SCCB

    assign sclk = sclk_reg;
    assign sdata = sdata_oe ? sdata_out : 1'bz;

    // Lecture registre SCCB (input)
    wire sdata_in = sdata;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            sclk_reg <= 1; sdata_out <= 1; sdata_oe <= 0;
            done_flag <= 0; ack_error <= 0;
            bit_cnt <= 0; shift_reg <= 0;
            clk_div_cnt <= 0;
            ctrl_reg <= 0; reg_addr <= 0; reg_data <= 0; start_op <= 0;
            reg_rdata <= 0; reg_ready <= 0; irq <= 0;
            cfg_idx <= 0;
        end else begin
            reg_ready <= 0;
            irq <= 0;

            // ---- Accès registres MMIO ----
            if (reg_sel && reg_we) begin
                case (reg_off[3:2])
                    2'd0: ctrl_reg  <= reg_wdata;  // 0x00 CTRL
                    2'd1: reg_addr  <= reg_wdata[15:0]; // 0x04 REG_ADDR
                    2'd2: reg_data  <= reg_wdata[7:0];   // 0x08 REG_DATA
                    2'd3: start_op  <= reg_wdata[0];     // 0x0C CMD
                endcase
                reg_ready <= 1;
            end
            if (reg_sel && !reg_we) begin
                case (reg_off[3:2])
                    2'd0: reg_rdata <= ctrl_reg;
                    2'd1: reg_rdata <= {16'h0, reg_addr};
                    2'd2: reg_rdata <= {24'h0, reg_data};
                    2'd3: reg_rdata <= {29'h0, done_flag, busy, ack_error};
                endcase
                reg_ready <= 1;
            end

            // ---- FSM SCCB ----
            case (state)
                S_IDLE: begin
                    sclk_reg <= 1; sdata_oe <= 0;
                    if (ctrl_reg[0] && !done_flag) begin
                        // Lance la séquence d'init
                        state <= S_START;
                        cfg_idx <= 0;
                        clk_div_cnt <= 0;
                    end else if (start_op) begin
                        state <= S_START;
                        clk_div_cnt <= 0;
                        start_op <= 0;
                    end
                end

                S_START: begin
                    // Condition START : SDA passe de 1 à 0 pendant SCL=1
                    if (clk_div_cnt >= I2C_DIV/2) begin
                        sdata_out <= 0; sdata_oe <= 1;
                        clk_div_cnt <= 0;
                        state <= S_SEND_ADDR;
                        bit_cnt <= 8;
                        shift_reg <= 8'h78; // adresse OV5640 write
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end
                end

                S_SEND_ADDR, S_SEND_REG_H, S_SEND_REG_L, S_SEND_DATA: begin
                    // Envoi bit par bit, MSB first
                    if (clk_div_cnt == 0) begin
                        sclk_reg <= 0;
                        sdata_out <= shift_reg[7];
                        sdata_oe <= 1;
                        clk_div_cnt <= clk_div_cnt + 1;
                    end else if (clk_div_cnt >= I2C_DIV/2) begin
                        sclk_reg <= 1;
                        clk_div_cnt <= clk_div_cnt + 1;
                        if (clk_div_cnt >= I2C_DIV) begin
                            clk_div_cnt <= 0;
                            shift_reg <= {shift_reg[6:0], 1'b0};
                            bit_cnt <= bit_cnt - 1;
                            if (bit_cnt == 1) begin
                                // Dernier bit envoyé, passer à ACK ou suivant
                                if (state == S_SEND_ADDR) begin
                                    state <= S_ACK;
                                    sdata_oe <= 0; // libère SDA pour ACK
                                    shift_reg <= {cfg_addr[cfg_idx][15:8]};
                                end else if (state == S_SEND_REG_H) begin
                                    state <= S_ACK;
                                    sdata_oe <= 0;
                                    shift_reg <= {cfg_addr[cfg_idx][7:0]};
                                end else if (state == S_SEND_REG_L) begin
                                    state <= S_ACK;
                                    sdata_oe <= 0;
                                    shift_reg <= cfg_data[cfg_idx];
                                end else begin // S_SEND_DATA
                                    state <= S_ACK;
                                    sdata_oe <= 0;
                                end
                            end
                        end
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end
                end

                S_ACK: begin
                    if (clk_div_cnt == 0) sclk_reg <= 0;
                    else if (clk_div_cnt >= I2C_DIV/2) begin
                        sclk_reg <= 1;
                        if (!sdata_in) begin
                            // ACK reçu
                            ack_error <= 0;
                            if (state == S_ACK) begin
                                // Passe à l'étape suivante selon ce qu'on vient d'envoyer
                                // (simplifié : on avance dans la séquence)
                            end
                        end else begin
                            ack_error <= 1;
                        end
                        if (clk_div_cnt >= I2C_DIV) begin
                            clk_div_cnt <= 0;
                            sclk_reg <= 0;
                            // Avance la FSM
                            case (prev_state)
                                S_SEND_ADDR:  state <= S_SEND_REG_H;
                                S_SEND_REG_H: state <= S_SEND_REG_L;
                                S_SEND_REG_L: state <= S_SEND_DATA;
                                S_SEND_DATA: begin
                                    state <= S_STOP;
                                    // Incrémente l'index de config
                                    if (cfg_idx < N_CONFIG-1) begin
                                        cfg_idx <= cfg_idx + 1;
                                        state <= S_START; // siguiente registre
                                    end else begin
                                        done_flag <= 1;
                                        irq <= 1;
                                        state <= S_IDLE;
                                    end
                                end
                            endcase
                        end
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end
                end

                S_STOP: begin
                    if (clk_div_cnt >= I2C_DIV/2) begin
                        sclk_reg <= 1;
                        sdata_out <= 1; sdata_oe <= 1;
                        state <= S_IDLE;
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // Suivi de l'état précédent pour la FSM ACK
    reg [2:0] prev_state;
    always @(posedge clk) begin
        if (state != S_ACK) prev_state <= state;
    end

endmodule
`default_nettype wire
