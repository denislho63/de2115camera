// ============================================================================
//  d5m_i2c_config.v — Configuration SCCB/I2C de l'OV5640 (caméra D5M)
//
//  Protocole SCCB = I2C-like, adresse esclave 0x78 (write).
//  FSM propre : IDLE → START → SEND_BYTE×3 → ACK×3 → STOP → (next reg) → DONE
// ============================================================================
`default_nettype none

module d5m_i2c_config (
    input  wire        clk,
    input  wire        rstn,

    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    output wire        sclk,
    inout  wire        sdata,

    output wire        init_done,
    output wire        busy,
    output reg         irq
);

    // ---- Registres MMIO ----
    reg [31:0] ctrl_reg;
    reg [15:0] reg_addr;
    reg [7:0]  reg_data;
    reg        start_op;

    assign busy      = (state != S_IDLE);
    assign init_done = done_flag;

    // ---- ROM de configuration OV5640 (640x480) ----
    localparam N_CONFIG = 22;
    reg [7:0] cfg_idx;

    function [15:0] cfg_rom_addr(input [7:0] idx);
        case (idx)
            8'd0:  cfg_rom_addr = 16'h3103;  // PLL bypass → power up
            8'd1:  cfg_rom_addr = 16'h3008;  // 0x82 software reset
            8'd2:  cfg_rom_addr = 16'h3008;  // 0x02 wake up
            8'd3:  cfg_rom_addr = 16'h3103;  // 0x11 PLL bypass
            8'd4:  cfg_rom_addr = 16'h3017;  // 0xFF
            8'd5:  cfg_rom_addr = 16'h3018;  // 0xFF
            8'd6:  cfg_rom_addr = 16'h3034;  // 0x1A PLL
            8'd7:  cfg_rom_addr = 16'h3035;  // 0x11
            8'd8:  cfg_rom_addr = 16'h3036;  // 0x46
            8'd9:  cfg_rom_addr = 16'h3630;  // 0x00
            8'd10: cfg_rom_addr = 16'h3631;  // 0x00
            8'd11: cfg_rom_addr = 16'h3702;  // 0xE0
            8'd12: cfg_rom_addr = 16'h3703;  // 0xE0
            8'd13: cfg_rom_addr = 16'h3704;  // 0xC0
            8'd14: cfg_rom_addr = 16'h3705;  // 0xC0
            8'd15: cfg_rom_addr = 16'h3800;  // timing
            8'd16: cfg_rom_addr = 16'h3808;  // 0x02 → width MSB
            8'd17: cfg_rom_addr = 16'h3809;  // 0x80 → width LSB (640=0x0280)
            8'd18: cfg_rom_addr = 16'h380A;  // 0x01 → height MSB
            8'd19: cfg_rom_addr = 16'h380B;  // 0xE0 → height LSB (480=0x01E0)
            8'd20: cfg_rom_addr = 16'h3814;  // 0x01
            8'd21: cfg_rom_addr = 16'h3621;  // 0x00
            default: cfg_rom_addr = 16'h0000;
        endcase
    endfunction

    function [7:0] cfg_rom_data(input [7:0] idx);
        case (idx)
            8'd0:  cfg_rom_data = 8'h11;
            8'd1:  cfg_rom_data = 8'h82;
            8'd2:  cfg_rom_data = 8'h02;
            8'd3:  cfg_rom_data = 8'h11;
            8'd4:  cfg_rom_data = 8'hFF;
            8'd5:  cfg_rom_data = 8'hFF;
            8'd6:  cfg_rom_data = 8'h1A;
            8'd7:  cfg_rom_data = 8'h11;
            8'd8:  cfg_rom_data = 8'h46;
            8'd9:  cfg_rom_data = 8'h00;
            8'd10: cfg_rom_data = 8'h00;
            8'd11: cfg_rom_data = 8'hE0;
            8'd12: cfg_rom_data = 8'hE0;
            8'd13: cfg_rom_data = 8'hC0;
            8'd14: cfg_rom_data = 8'hC0;
            8'd15: cfg_rom_data = 8'h00;
            8'd16: cfg_rom_data = 8'h02;  // width = 640 → MSB
            8'd17: cfg_rom_data = 8'h80;  // width LSB (0x280 = 640)
            8'd18: cfg_rom_data = 8'h01;  // height = 480 → MSB
            8'd19: cfg_rom_data = 8'hE0;  // height LSB (0x1E0 = 480)
            8'd20: cfg_rom_data = 8'h01;
            8'd21: cfg_rom_data = 8'h00;
            default: cfg_rom_data = 8'h00;
        endcase
    endfunction

    wire [15:0] cfg_addr_now = cfg_rom_addr(cfg_idx);
    wire [7:0]  cfg_data_now = cfg_rom_data(cfg_idx);

    // ---- FSM SCCB ----
    localparam S_IDLE   = 4'd0;
    localparam S_START  = 4'd1;   // condition START
    localparam S_ADDR   = 4'd2;   // envoi adresse esclave 0x78
    localparam S_REGH   = 4'd3;   // envoi reg addr [15:8]
    localparam S_REGL   = 4'd4;   // envoi reg addr [7:0]
    localparam S_DATA   = 4'd5;   // envoi data
    localparam S_ACK    = 4'd6;   // réception ACK (1 bit)
    localparam S_STOP   = 4'd7;   // condition STOP
    localparam S_NEXT   = 4'd8;   // préparer registre suivant

    reg [3:0]  state;
    reg [3:0]  phase;       // quel byte on envoie: 0=addr, 1=regH, 2=regL, 3=data
    reg [3:0]  bit_cnt;     // 0..8
    reg [7:0]  shift_reg;
    reg        sclk_reg;
    reg        sdata_out;
    reg        sdata_oe;
    reg        done_flag;
    reg        ack_error;
    reg [15:0] clk_div_cnt;

    localparam I2C_DIV = 250;  // 50MHz/250 = 200kHz

    assign sclk = sclk_reg;
    assign sdata = sdata_oe ? sdata_out : 1'bz;
    wire sdata_in = sdata;

    // Sélectionne le byte à envoyer selon la phase
    wire [7:0] byte_to_send = (phase == 0) ? 8'h78 :
                              (phase == 1) ? cfg_addr_now[15:8] :
                              (phase == 2) ? cfg_addr_now[7:0] :
                                            cfg_data_now;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            phase <= 0; bit_cnt <= 0; shift_reg <= 0;
            sclk_reg <= 1; sdata_out <= 1; sdata_oe <= 0;
            done_flag <= 0; ack_error <= 0;
            clk_div_cnt <= 0;
            ctrl_reg <= 0; reg_addr <= 0; reg_data <= 0; start_op <= 0;
            reg_rdata <= 0; reg_ready <= 0; irq <= 0;
            cfg_idx <= 0;
        end else begin
            reg_ready <= 0;
            irq <= 0;

            // ---- MMIO ----
            if (reg_sel && reg_we) begin
                case (reg_off[3:2])
                    2'd0: ctrl_reg  <= reg_wdata;
                    2'd1: reg_addr  <= reg_wdata[15:0];
                    2'd2: reg_data  <= reg_wdata[7:0];
                    2'd3: start_op  <= reg_wdata[0];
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

            // ---- FSM ----
            case (state)
                S_IDLE: begin
                    sclk_reg <= 1; sdata_oe <= 0;
                    if (ctrl_reg[0] && !done_flag) begin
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
                    if (clk_div_cnt >= I2C_DIV/2) begin
                        sdata_out <= 0; sdata_oe <= 1;  // SDA fall while SCL=1
                        clk_div_cnt <= 0;
                        phase <= 0;
                        bit_cnt <= 8;
                        shift_reg <= byte_to_send;
                        state <= S_ADDR;
                    end else clk_div_cnt <= clk_div_cnt + 1;
                end

                // États S_ADDR/S_REGH/S_REGL/S_DATA partagent la logique d'envoi
                S_ADDR, S_REGH, S_REGL, S_DATA: begin
                    if (clk_div_cnt == 0) begin
                        sclk_reg <= 0;
                        sdata_out <= shift_reg[7];
                        sdata_oe <= 1;
                        clk_div_cnt <= clk_div_cnt + 1;
                    end else if (clk_div_cnt >= I2C_DIV/2 && clk_div_cnt < I2C_DIV) begin
                        sclk_reg <= 1;
                        clk_div_cnt <= clk_div_cnt + 1;
                    end else if (clk_div_cnt >= I2C_DIV) begin
                        clk_div_cnt <= 0;
                        sclk_reg <= 0;
                        shift_reg <= {shift_reg[6:0], 1'b0};
                        bit_cnt <= bit_cnt - 1;
                        if (bit_cnt == 1) begin
                            // Dernier bit envoyé → ACK
                            sdata_oe <= 0;  // libère SDA pour lire ACK
                            state <= S_ACK;
                        end
                    end else begin
                        clk_div_cnt <= clk_div_cnt + 1;
                    end
                end

                S_ACK: begin
                    if (clk_div_cnt == 0) sclk_reg <= 0;
                    else if (clk_div_cnt >= I2C_DIV/2) begin
                        sclk_reg <= 1;
                        if (clk_div_cnt >= I2C_DIV - 1) begin
                            if (sdata_in) ack_error <= 1; else ack_error <= 0;
                        end
                        if (clk_div_cnt >= I2C_DIV) begin
                            clk_div_cnt <= 0;
                            sclk_reg <= 0;
                            // Phase suivante
                            if (phase < 3) begin
                                phase <= phase + 1;
                                bit_cnt <= 8;
                                shift_reg <= byte_to_send;
                                case (phase)
                                    4'd0: state <= S_REGH;
                                    4'd1: state <= S_REGL;
                                    4'd2: state <= S_DATA;
                                endcase
                            end else begin
                                // Data envoyée → STOP puis registre suivant
                                state <= S_STOP;
                            end
                        end else clk_div_cnt <= clk_div_cnt + 1;
                    end else clk_div_cnt <= clk_div_cnt + 1;
                end

                S_STOP: begin
                    sdata_oe <= 1;
                    if (clk_div_cnt >= I2C_DIV/2) begin
                        sclk_reg <= 1;
                        sdata_out <= 1;  // SDA rise while SCL=1 = STOP
                        if (clk_div_cnt >= I2C_DIV) begin
                            clk_div_cnt <= 0;
                            state <= S_NEXT;
                        end else clk_div_cnt <= clk_div_cnt + 1;
                    end else clk_div_cnt <= clk_div_cnt + 1;
                end

                S_NEXT: begin
                    if (cfg_idx < N_CONFIG - 1) begin
                        cfg_idx <= cfg_idx + 1;
                        phase <= 0;
                        bit_cnt <= 8;
                        shift_reg <= 8'h78;
                        state <= S_START;
                    end else begin
                        done_flag <= 1;
                        irq <= 1;
                        state <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
