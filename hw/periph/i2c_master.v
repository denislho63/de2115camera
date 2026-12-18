// ============================================================================
//  i2c_master.v — Maître I2C memory-mapped
//  Registres :
//    +0x00 : CTRL   (W: bit0=start, bit1=read, bit2=stop, [9:8]=speed)
//    +0x04 : ADDR   (W: [6:0]=slave addr, [7]=R/W)
//    +0x08 : DATA   (W=TX byte, R=RX byte)
//    +0x0C : STATUS (R: bit0=busy, bit1=done, bit2=ack_error)
// ============================================================================
`default_nettype none
module i2c_master (
    input  wire        clk, rstn,
    input  wire        sel, input  wire [1:0] addr,
    input  wire [31:0] wdata, input  wire [3:0] wstrb, input  wire we,
    output reg  [31:0] rdata, output reg ready,
    output wire        scl, inout wire sda
);
    reg [31:0] ctrl, addr_reg, data_reg;
    reg busy, done, ack_err;
    reg scl_out, sda_out, sda_oe;
    assign scl = scl_out;
    assign sda = sda_oe ? sda_out : 1'bz;

    // FSM I2C simplifiée
    localparam S_IDLE=0, S_START=1, S_ADDR=2, S_ACK1=3, S_DATA=4, S_ACK2=5, S_STOP=6;
    reg [2:0] state;
    reg [3:0] bit_cnt;
    reg [7:0] shift;
    reg [31:0] clk_div; reg clk_en;
    wire i2c_clk = clk_div[8]; // ~97 kHz

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE; busy <= 0; done <= 0; ack_err <= 0;
            scl_out <= 1; sda_out <= 1; sda_oe <= 0;
            ctrl <= 0; addr_reg <= 0; data_reg <= 0;
            clk_div <= 0; bit_cnt <= 0; shift <= 0;
            rdata <= 0; ready <= 1;
        end else begin
            ready <= 1;
            clk_div <= clk_div + 1;
            done <= 0;
            if (sel && we) case (addr)
                2'b00: ctrl <= wdata;
                2'b01: addr_reg <= wdata;
                2'b10: data_reg <= wdata;
            endcase
            if (sel && !we) case (addr)
                2'b00: rdata <= ctrl;
                2'b01: rdata <= addr_reg;
                2'b10: rdata <= {24'b0, data_reg[7:0]};
                2'b11: rdata <= {29'b0, ack_err, done, busy};
            endcase
            case (state)
                S_IDLE: begin
                    scl_out <= 1; sda_oe <= 0; busy <= 0;
                    if (ctrl[0]) begin busy <= 1; state <= S_START; bit_cnt <= 0; end
                end
                S_START: begin sda_oe <= 1; sda_out <= 0; scl_out <= 0; state <= S_ADDR; shift <= {addr_reg[6:0], ctrl[1]}; end
                S_ADDR: begin
                    if (bit_cnt < 8) begin
                        sda_out <= shift[7]; shift <= {shift[6:0],1'b1};
                        scl_out <= ~scl_out; bit_cnt <= bit_cnt + 1;
                    end else begin state <= S_ACK1; sda_oe <= 0; end
                end
                S_ACK1: begin
                    scl_out <= 1;
                    if (sda) ack_err <= 1;
                    state <= S_DATA; bit_cnt <= 0; shift <= data_reg[7:0];
                end
                S_DATA: begin
                    if (bit_cnt < 8) begin
                        if (ctrl[1]) begin // read
                            sda_oe <= 0; scl_out <= ~scl_out;
                            shift <= {shift[6:0], sda};
                        end else begin
                            sda_oe <= 1; sda_out <= shift[7];
                            shift <= {shift[6:0],1'b1}; scl_out <= ~scl_out;
                        end
                        bit_cnt <= bit_cnt + 1;
                    end else begin
                        data_reg <= {24'b0, shift};
                        state <= S_ACK2; sda_oe <= 0;
                    end
                end
                S_ACK2: begin scl_out <= 1; state <= S_STOP; end
                S_STOP: begin
                    sda_oe <= 1; sda_out <= 1; scl_out <= 1;
                    done <= 1; busy <= 0; state <= S_IDLE;
                end
            endcase
        end
    end
endmodule
`default_nettype wire
