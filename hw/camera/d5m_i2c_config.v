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

    localparam N_CONFIG = 79;
    reg [7:0] cfg_idx;

    function [15:0] cfg_rom_addr(input [7:0] idx);
        case (idx)
            8'd0:  cfg_rom_addr = 16'h3008;
            8'd1:  cfg_rom_addr = 16'h3008;
            8'd2:  cfg_rom_addr = 16'h3103;
            8'd3:  cfg_rom_addr = 16'h3103;
            8'd4:  cfg_rom_addr = 16'h4740;
            8'd5:  cfg_rom_addr = 16'h4050;
            8'd6:  cfg_rom_addr = 16'h4051;
            8'd7:  cfg_rom_addr = 16'h3017;
            8'd8:  cfg_rom_addr = 16'h3018;
            8'd9:  cfg_rom_addr = 16'h302C;
            8'd10: cfg_rom_addr = 16'h3108;
            8'd11: cfg_rom_addr = 16'h3630;
            8'd12: cfg_rom_addr = 16'h3635;
            8'd13: cfg_rom_addr = 16'h3A00;
            8'd14: cfg_rom_addr = 16'h3A02;
            8'd15: cfg_rom_addr = 16'h3A03;
            8'd16: cfg_rom_addr = 16'h3A08;
            8'd17: cfg_rom_addr = 16'h3A09;
            8'd18: cfg_rom_addr = 16'h3A0A;
            8'd19: cfg_rom_addr = 16'h3A0B;
            8'd20: cfg_rom_addr = 16'h3A0D;
            8'd21: cfg_rom_addr = 16'h3A0E;
            8'd22: cfg_rom_addr = 16'h3A14;
            8'd23: cfg_rom_addr = 16'h3A15;
            8'd24: cfg_rom_addr = 16'h3A18;
            8'd25: cfg_rom_addr = 16'h3A19;
            8'd26: cfg_rom_addr = 16'h3C00;
            8'd27: cfg_rom_addr = 16'h3C01;
            8'd28: cfg_rom_addr = 16'h3C04;
            8'd29: cfg_rom_addr = 16'h3C05;
            8'd30: cfg_rom_addr = 16'h3C06;
            8'd31: cfg_rom_addr = 16'h3C07;
            8'd32: cfg_rom_addr = 16'h3C08;
            8'd33: cfg_rom_addr = 16'h3C09;
            8'd34: cfg_rom_addr = 16'h3C0A;
            8'd35: cfg_rom_addr = 16'h3C0B;
            8'd36: cfg_rom_addr = 16'h3800;
            8'd37: cfg_rom_addr = 16'h3801;
            8'd38: cfg_rom_addr = 16'h3802;
            8'd39: cfg_rom_addr = 16'h3803;
            8'd40: cfg_rom_addr = 16'h3804;
            8'd41: cfg_rom_addr = 16'h3805;
            8'd42: cfg_rom_addr = 16'h3806;
            8'd43: cfg_rom_addr = 16'h3807;
            8'd44: cfg_rom_addr = 16'h3808;
            8'd45: cfg_rom_addr = 16'h3809;
            8'd46: cfg_rom_addr = 16'h380A;
            8'd47: cfg_rom_addr = 16'h380B;
            8'd48: cfg_rom_addr = 16'h380C;
            8'd49: cfg_rom_addr = 16'h380D;
            8'd50: cfg_rom_addr = 16'h380E;
            8'd51: cfg_rom_addr = 16'h380F;
            8'd52: cfg_rom_addr = 16'h3810;
            8'd53: cfg_rom_addr = 16'h3811;
            8'd54: cfg_rom_addr = 16'h3812;
            8'd55: cfg_rom_addr = 16'h3813;
            8'd56: cfg_rom_addr = 16'h3814;
            8'd57: cfg_rom_addr = 16'h3815;
            8'd58: cfg_rom_addr = 16'h3034;
            8'd59: cfg_rom_addr = 16'h3035;
            8'd60: cfg_rom_addr = 16'h3036;
            8'd61: cfg_rom_addr = 16'h3037;
            8'd62: cfg_rom_addr = 16'h4300;
            8'd63: cfg_rom_addr = 16'h501F;
            8'd64: cfg_rom_addr = 16'h4713;
            8'd65: cfg_rom_addr = 16'h4407;
            8'd66: cfg_rom_addr = 16'h460B;
            8'd67: cfg_rom_addr = 16'h460C;
            8'd68: cfg_rom_addr = 16'h3824;
            8'd69: cfg_rom_addr = 16'h3400;
            8'd70: cfg_rom_addr = 16'h3401;
            8'd71: cfg_rom_addr = 16'h3402;
            8'd72: cfg_rom_addr = 16'h3403;
            8'd73: cfg_rom_addr = 16'h3404;
            8'd74: cfg_rom_addr = 16'h3405;
            8'd75: cfg_rom_addr = 16'h3406;
            8'd76: cfg_rom_addr = 16'h3503;
            8'd77: cfg_rom_addr = 16'h3008;
            8'd78: cfg_rom_addr = 16'h3103;
            default: cfg_rom_addr = 16'h0000;
        endcase
    endfunction

    function [7:0] cfg_rom_data(input [7:0] idx);
        case (idx)
            8'd0:  cfg_rom_data = 8'h82;
            8'd1:  cfg_rom_data = 8'h02;
            8'd2:  cfg_rom_data = 8'h13;
            8'd3:  cfg_rom_data = 8'h03;
            8'd4:  cfg_rom_data = 8'h21;
            8'd5:  cfg_rom_data = 8'h6E;
            8'd6:  cfg_rom_data = 8'h8F;
            8'd7:  cfg_rom_data = 8'hFF;
            8'd8:  cfg_rom_data = 8'hFF;
            8'd9:  cfg_rom_data = 8'h02;
            8'd10: cfg_rom_data = 8'h01;
            8'd11: cfg_rom_data = 8'h2E;
            8'd12: cfg_rom_data = 8'h1C;
            8'd13: cfg_rom_data = 8'h38;
            8'd14: cfg_rom_data = 8'h05;
            8'd15: cfg_rom_data = 8'hC4;
            8'd16: cfg_rom_data = 8'h00;
            8'd17: cfg_rom_data = 8'h93;
            8'd18: cfg_rom_data = 8'h00;
            8'd19: cfg_rom_data = 8'h7B;
            8'd20: cfg_rom_data = 8'h08;
            8'd21: cfg_rom_data = 8'h06;
            8'd22: cfg_rom_data = 8'h05;
            8'd23: cfg_rom_data = 8'hC4;
            8'd24: cfg_rom_data = 8'h00;
            8'd25: cfg_rom_data = 8'hF8;
            8'd26: cfg_rom_data = 8'h04;
            8'd27: cfg_rom_data = 8'hB4;
            8'd28: cfg_rom_data = 8'h28;
            8'd29: cfg_rom_data = 8'h98;
            8'd30: cfg_rom_data = 8'h00;
            8'd31: cfg_rom_data = 8'h08;
            8'd32: cfg_rom_data = 8'h00;
            8'd33: cfg_rom_data = 8'h1C;
            8'd34: cfg_rom_data = 8'h9C;
            8'd35: cfg_rom_data = 8'h40;
            8'd36: cfg_rom_data = 8'h00;
            8'd37: cfg_rom_data = 8'h00;
            8'd38: cfg_rom_data = 8'h00;
            8'd39: cfg_rom_data = 8'h04;
            8'd40: cfg_rom_data = 8'h0A;
            8'd41: cfg_rom_data = 8'h3F;
            8'd42: cfg_rom_data = 8'h07;
            8'd43: cfg_rom_data = 8'h9B;
            8'd44: cfg_rom_data = 8'h05;
            8'd45: cfg_rom_data = 8'h00;
            8'd46: cfg_rom_data = 8'h03;
            8'd47: cfg_rom_data = 8'hC0;
            8'd48: cfg_rom_data = 8'h07;
            8'd49: cfg_rom_data = 8'h68;
            8'd50: cfg_rom_data = 8'h03;
            8'd51: cfg_rom_data = 8'hD8;
            8'd52: cfg_rom_data = 8'h00;
            8'd53: cfg_rom_data = 8'h10;
            8'd54: cfg_rom_data = 8'h00;
            8'd55: cfg_rom_data = 8'h06;
            8'd56: cfg_rom_data = 8'h31;
            8'd57: cfg_rom_data = 8'h31;
            8'd58: cfg_rom_data = 8'h1A;
            8'd59: cfg_rom_data = 8'h11;
            8'd60: cfg_rom_data = 8'h64;
            8'd61: cfg_rom_data = 8'h13;
            8'd62: cfg_rom_data = 8'h30;
            8'd63: cfg_rom_data = 8'h00;
            8'd64: cfg_rom_data = 8'h04;
            8'd65: cfg_rom_data = 8'h04;
            8'd66: cfg_rom_data = 8'h35;
            8'd67: cfg_rom_data = 8'h22;
            8'd68: cfg_rom_data = 8'h02;
            8'd69: cfg_rom_data = 8'h06;
            8'd70: cfg_rom_data = 8'h80;
            8'd71: cfg_rom_data = 8'h04;
            8'd72: cfg_rom_data = 8'h00;
            8'd73: cfg_rom_data = 8'h06;
            8'd74: cfg_rom_data = 8'h00;
            8'd75: cfg_rom_data = 8'h00;
            8'd76: cfg_rom_data = 8'h00;
            8'd77: cfg_rom_data = 8'h02;
            8'd78: cfg_rom_data = 8'h11;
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
    wire [7:0] byte_to_send = (phase == 0) ? 8'hBA :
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
                        shift_reg <= 8'hBA;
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
