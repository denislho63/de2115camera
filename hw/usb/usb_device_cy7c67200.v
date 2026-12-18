// ============================================================================
//  usb_device_cy7c67200.v — Driver USB Device pour CY7C67200 (mode DEVICE)
//  sur DE2-115. Communication avec un PC via USB (periphérique, pas host).
//
//  Le CY7C67200 est connecté au FPGA via l'interface HPI (Host Processor
//  Interface) : bus 16 bits OTG_DATA, OTG_ADDR[1:0], OTG_CS_N, OTG_RD_N,
//  OTG_WR_N, OTG_INT, OTG_RST_N.
//
//  Registres HPI :
//    0x00 HPI_DATA    : données 16 bits (R/W)
//    0x01 HPI_MAILBOX : communication avec le SIE (R/W)
//    0x02 HPI_ADDR    : adresse mémoire interne CY7C67200 (W)
//    0x03 HPI_STATUS  : statut (R)
//
//  Protocole simplifié :
//    - Au boot, le firmware interne du CY7C67200 est chargé (via HPI)
//    - Le FPGA communique avec le PC via les endpoints USB (mailbox)
//    - Les données reçues du PC sont lues via HPI, les données à envoyer
//      sont écrites via HPI.
//
//  Registres memory-mapped pour le CPU (@ 0x2000_0500) :
//    +0x00 CTRL   : bit0=init, bit1=tx_start, bit2=rx_check
//    +0x04 STAT   : bit0=busy, bit1=rx_valid, bit2=tx_done, bit3=usb_connected
//    +0x08 TX_DATA: octet à envoyer au PC (W)
//    +0x0C RX_DATA: octet reçu du PC (R)
//    +0x10 TX_LEN : nombre d'octets à envoyer
//    +0x14 RX_LEN : nombre d'octets reçus
// ============================================================================
`default_nettype none

module usb_device_cy7c67200 (
    input  wire        clk, rstn,

    // Registres CPU
    input  wire        reg_sel,
    input  wire [3:0]  reg_off,
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // IRQ
    output wire        usb_irq,

    // Pins CY7C67200 (HPI)
    inout  wire [15:0] OTG_DATA,
    output wire [1:0]  OTG_ADDR,
    output wire        OTG_CS_N,
    output wire        OTG_RD_N,
    output wire        OTG_WR_N,
    input  wire        OTG_INT,
    output wire        OTG_RST_N
);

    // ---- Registres HPI CY7C67200 ----
    localparam HPI_DATA    = 2'b00;
    localparam HPI_MAILBOX = 2'b01;
    localparam HPI_ADDR    = 2'b10;
    localparam HPI_STATUS  = 2'b11;

    // ---- Registres internes ----
    reg [31:0] ctrl, stat;
    reg [7:0]  tx_byte;
    reg [31:0] tx_len, rx_len;
    reg [7:0]  rx_byte;
    reg        rx_valid;

    // ---- HPI bus driver ----
    reg [15:0] hpi_data_out;
    reg        hpi_data_oe;
    reg [1:0]  hpi_addr;
    reg        hpi_cs, hpi_rd, hpi_wr;

    assign OTG_DATA  = hpi_data_oe ? hpi_data_out : 16'hZZZZ;
    assign OTG_ADDR  = hpi_addr;
    assign OTG_CS_N   = ~hpi_cs;
    assign OTG_RD_N   = ~hpi_rd;
    assign OTG_WR_N   = ~hpi_wr;
    assign OTG_RST_N  = rstn;

    // ---- FSM HPI ----
    localparam S_IDLE=0, S_ADDR=1, S_DATA=2, S_WAIT=3, S_DONE=4;
    reg [2:0] state;
    reg [15:0] hpi_rdata;
    reg [1:0]  target_reg;
    reg        is_write;
    reg [15:0] write_val;

    // Tâche HPI : lire/écrire un registre du CY7C67200
    task hpi_write(input [1:0] r, input [15:0] v);
        begin
            target_reg <= r; write_val <= v; is_write <= 1;
            state <= S_ADDR;
        end
    endtask

    task hpi_read(input [1:0] r);
        begin
            target_reg <= r; is_write <= 0;
            state <= S_ADDR;
        end
    endtask

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            hpi_cs <= 0; hpi_rd <= 0; hpi_wr <= 0;
            hpi_data_oe <= 0; hpi_data_out <= 0; hpi_addr <= 0;
            hpi_rdata <= 0;
            ctrl <= 0; stat <= 0;
            tx_byte <= 0; tx_len <= 0; rx_len <= 0;
            rx_byte <= 0; rx_valid <= 0;
            reg_rdata <= 0; reg_ready <= 1;
        end else begin
            reg_ready <= 1;

            // ---- Accès registres CPU ----
            if (reg_sel && reg_we) case (reg_off)
                4'h0: ctrl     <= reg_wdata;
                4'h2: tx_byte  <= reg_wdata[7:0];
                4'h4: tx_len   <= reg_wdata;
            endcase
            if (reg_sel && !reg_we) case (reg_off)
                4'h0: reg_rdata <= ctrl;
                4'h1: reg_rdata <= stat;
                4'h2: reg_rdata <= {24'b0, tx_byte};
                4'h3: reg_rdata <= {24'b0, rx_byte};
                4'h4: reg_rdata <= tx_len;
                4'h5: reg_rdata <= rx_len;
            endcase

            // ---- FSM HPI ----
            case (state)
                S_IDLE: begin
                    hpi_cs <= 0; hpi_rd <= 0; hpi_wr <= 0; hpi_data_oe <= 0;
                    if (ctrl[0]) begin  // init USB device
                        stat[0] <= 1;   // busy
                        // Charger le firmware CY7C67200 via HPI
                        // (simplifié — en pratique écrire dans la SRAM interne)
                        hpi_write(HPI_MAILBOX, 16'hCE01); // commande init SIE
                        stat[3] <= 1;   // usb_connected (simulé)
                    end
                end
                S_ADDR: begin
                    hpi_addr <= target_reg;
                    hpi_cs <= 1;
                    if (is_write) begin
                        hpi_wr <= 1; hpi_data_oe <= 1; hpi_data_out <= write_val;
                    end else begin
                        hpi_rd <= 1; hpi_data_oe <= 0;
                    end
                    state <= S_DATA;
                end
                S_DATA: begin
                    if (!is_write) hpi_rdata <= OTG_DATA;
                    state <= S_WAIT;
                end
                S_WAIT: begin
                    hpi_cs <= 0; hpi_rd <= 0; hpi_wr <= 0; hpi_data_oe <= 0;
                    state <= S_DONE;
                end
                S_DONE: begin
                    stat[0] <= 0;
                    if (!is_write && target_reg == HPI_MAILBOX) begin
                        // Données reçues du PC via USB
                        rx_byte <= hpi_rdata[7:0];
                        rx_valid <= 1;
                        rx_len <= rx_len + 1;
                    end
                    state <= S_IDLE;
                end
            endcase

            // TX : envoyer un octet au PC via USB (mailbox)
            if (ctrl[1] && tx_len > 0) begin
                hpi_write(HPI_MAILBOX, {8'h00, tx_byte});
                tx_len <= tx_len - 1;
                ctrl[1] <= 0;
                stat[2] <= 1;  // tx_done
            end

            // IRQ externe OTG_INT
            if (OTG_INT) begin
                rx_valid <= 1;
                stat[1] <= 1;
            end
        end
    end

    assign usb_irq = rx_valid | stat[2];

endmodule
`default_nettype wire
