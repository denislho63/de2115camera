// ============================================================================
//  cam_capture_engine.v — Moteur de capture caméra D5M → SDRAM double buffer
//
//  Fonctionnalités :
//    - Reçoit les pixels RGB565 depuis d5m_controller (dom D5M_PIXLCLK)
//    - CDC 2FF vers clk_sys (50 MHz)
//    - Écrit les pixels en SDRAM via port dédié (prioritaire sur le bus CPU)
//    - Double buffer : buffer 0 et buffer 1 alternés à chaque trame
//    - Déclenchement : bit CPU (CTRL), GPIO (ext_trig), ou timer interne
//    - Status MMIO + IRQ frame_done
//
//  Registres MMIO (base caméra 0x2000_0700, offsets 0x20-0x3F) :
//    +0x20 CAM_CTRL   : bit0=start_capture, bit1=sw_trigger, bit2=enable_timer,
//                       bit3=enable_gpio_trig, bit4=single_shot
//    +0x24 CAM_STATUS : bit0=busy, bit1=frame_done, bit2=buffer_idx (0/1),
//                       bit3=trig_gpio_level
//    +0x28 CAM_WIDTH  : largeur image (ex: 1280)
//    +0x2C CAM_HEIGHT : hauteur image (ex: 960)
//    +0x30 CAM_BUF0   : adresse SDRAM buffer 0 (défaut 0x1000_0000)
//    +0x34 CAM_BUF1   : adresse SDRAM buffer 1 (défaut 0x1000_0000 + IMG_SIZE)
//    +0x38 CAM_TIMER  : période timer en ms (0 = désactivé)
//    +0x3C CAM_FRAME_CNT : compteur de trames capturées (RO)
// ============================================================================
`default_nettype none

module cam_capture_engine (
    input  wire        clk,           // 50 MHz sys
    input  wire        rstn,
    input  wire        pix_clk,       // D5M_PIXLCLK : domaine des pixels entrants

    // Pixels venant de d5m_controller (dom D5M_PIXLCLK)
    input  wire [15:0] pix_data,
    input  wire        pix_valid,
    input  wire        frame_start,   // pulse début trame (pixclk dom)
    input  wire        frame_end,     // pulse fin trame (pixclk dom)

    // Triggers externes
    input  wire        ext_trig,      // GPIO (front montant = capture)

    // Verrouillage SDRAM par le DMA (dma_xfer) : aucune demande d'image
    // ne peut être déclenchée tant que le DMA est actif sur la SDRAM
    input  wire        sdram_dma_lock,
    // 1 pendant un cycle caméra SDRAM : de la demande (trigger accepté)
    // jusqu'à la fin de l'écriture SDRAM de la trame
    output wire        cam_sdram_busy,

    // Port SDRAM dédié (prioritaire)
    output reg         sdram_req,
    output reg  [31:0] sdram_addr,
    output reg  [31:0] sdram_wdata,
    output reg  [3:0]  sdram_wstrb,
    input  wire        sdram_ready,
    input  wire [31:0] sdram_rdata,   // non utilisé en écriture

    // MMIO
    input  wire        reg_sel,
    input  wire [5:0]  reg_off,       // 0x20-0x3F → index 8-15
    input  wire [31:0] reg_wdata,
    input  wire [3:0]  reg_wstrb,
    input  wire        reg_we,
    output reg  [31:0] reg_rdata,
    output reg         reg_ready,

    // IRQ + status
    output wire        frame_done_irq,
    output wire [1:0]  buffer_status   // dernier buffer écrit (0 ou 1)
);

    // ---- Registres ----
    reg [31:0] cam_ctrl;       // 0x20
    reg [31:0] cam_width;      // 0x28
    reg [31:0] cam_height;     // 0x2C
    reg [31:0] cam_buf0;       // 0x30
    reg [31:0] cam_buf1;       // 0x34
    reg [31:0] cam_timer_ms;   // 0x38
    reg [31:0] frame_cnt;      // 0x3C

    wire start_capture  = cam_ctrl[0];
    wire sw_trigger     = cam_ctrl[1];
    reg  sw_trig_prev;
    wire sw_trig_pulse  = sw_trigger & ~sw_trig_prev;  // front montant uniquement
    wire enable_timer   = cam_ctrl[2];
    wire enable_gpio    = cam_ctrl[3];
    wire single_shot    = cam_ctrl[4];

    // ---- CDC : pixclk → clk ----
    reg [15:0] pix_sync1, pix_sync2;
    reg        val_sync1, val_sync2, val_prev;
    reg        fsync1, fsync2, fsync_prev;
    reg        esync1, esync2, esync_prev;

    wire frame_start_pulse = fsync2 & ~fsync_prev;
    wire frame_end_pulse   = esync2 & ~esync_prev;

    // ================================================================
    //  FIFO pixels dual-clock 1024×16 : written @ pix_clk, read @ clk.
    //  (pix_valid reste haut toute la ligne : pas de détection de front,
    //   chaque pixel pixclk est empilé dans la FIFO.)
    // ================================================================
    localparam FIFO_DEPTH = 2048;
    reg [15:0] fifo_mem [0:FIFO_DEPTH-1];
    reg [11:0] wr_ptr_bin, wr_ptr_g;
    reg [11:0] rd_ptr_bin, rd_ptr_g;
    reg [11:0] rd_ptr_g_s1, rd_ptr_g_s2;   // vers domaine écriture
    reg [11:0] wr_ptr_g_s1, wr_ptr_g_s2;   // vers domaine lecture
    reg [11:0] wr_ptr_bin_s1, wr_ptr_bin_s2; // ptr binaire écriture, resynchronisé côté lecture

    wire [11:0] wr_ptr_g_next = (wr_ptr_bin + 1) ^ ((wr_ptr_bin + 1) >> 1);
    wire [11:0] rd_ptr_g_next = (rd_ptr_bin + 1) ^ ((rd_ptr_bin + 1) >> 1);
    wire fifo_full  = (wr_ptr_g == {{~rd_ptr_g_s2[11:10], rd_ptr_g_s2[9:0]}});
    wire fifo_empty = (rd_ptr_g == wr_ptr_g_s2);
    reg  fifo_rd;                  // pop (1 cycle) — piloté par le FSM
    reg  fifo_flush;                // 1 cycle : rd_ptr := wr_ptr (vide la FIFO)
    wire [15:0] fifo_dout = fifo_mem[rd_ptr_bin[10:0]];

    // écriture @ pix_clk
    always @(posedge pix_clk or negedge rstn) begin
        if (!rstn) begin
            wr_ptr_bin <= 0; wr_ptr_g <= 0;
            rd_ptr_g_s1 <= 0; rd_ptr_g_s2 <= 0;
        end else begin
            rd_ptr_g_s1 <= rd_ptr_g; rd_ptr_g_s2 <= rd_ptr_g_s1;
            if (pix_valid && !fifo_full) begin
                fifo_mem[wr_ptr_bin[10:0]] <= pix_data;
                wr_ptr_bin <= wr_ptr_bin + 1;
                wr_ptr_g   <= wr_ptr_g_next;
            end
        end
    end
    // lecture @ clk
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            rd_ptr_bin <= 0; rd_ptr_g <= 0;
            wr_ptr_g_s1 <= 0; wr_ptr_g_s2 <= 0;
        end else begin
            wr_ptr_g_s1 <= wr_ptr_g; wr_ptr_g_s2 <= wr_ptr_g_s1;
            wr_ptr_bin_s1 <= wr_ptr_bin; wr_ptr_bin_s2 <= wr_ptr_bin_s1;
            if (fifo_flush) begin
                rd_ptr_bin <= wr_ptr_bin_s2;
                rd_ptr_g   <= wr_ptr_g_s2;
            end else if (fifo_rd) begin
                rd_ptr_bin <= rd_ptr_bin + 1;
                rd_ptr_g   <= rd_ptr_g_next;
            end
        end
    end

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            pix_sync1<=0; pix_sync2<=0;
            val_sync1<=0; val_sync2<=0; val_prev<=0;
            sw_trig_prev<=0;
            fsync1<=0; fsync2<=0; fsync_prev<=0;
            esync1<=0; esync2<=0; esync_prev<=0;
        end else begin
            pix_sync1 <= pix_data;  pix_sync2 <= pix_sync1;
            val_sync1 <= pix_valid; val_sync2 <= val_sync1; val_prev <= val_sync2;
            fsync1 <= frame_start;  fsync2 <= fsync1; fsync_prev <= fsync2;
            esync1 <= frame_end;    esync2 <= esync1; esync_prev <= esync2;
            sw_trig_prev <= sw_trigger;
        end
    end

    // ---- Trigger externe GPIO (front montant) ----
    reg ext_trig_prev;
    wire ext_trig_pulse = ext_trig & ~ext_trig_prev;
    always @(posedge clk or negedge rstn) begin
        if (!rstn) ext_trig_prev <= 0;
        else ext_trig_prev <= ext_trig;
    end

    // ---- Timer interne ----
    reg [31:0] timer_cnt;
    wire timer_pulse = enable_timer && (timer_cnt >= cam_timer_ms * 50000); // 50MHz × 1ms = 50000
    always @(posedge clk or negedge rstn) begin
        if (!rstn) timer_cnt <= 0;
        else if (timer_pulse || !enable_timer) timer_cnt <= 0;
        else timer_cnt <= timer_cnt + 1;
    end

    // ---- FSM de capture ----
    localparam S_IDLE = 3'd0, S_ARMED = 3'd1, S_CAPTURE = 3'd2, S_DONE = 3'd3, S_WAIT_FRAME = 3'd4;
    reg [2:0] state;
    reg [1:0] buf_idx;         // 0 ou 1 : buffer courant
    reg [31:0] wr_addr;        // adresse SDRAM courante
    reg [31:0] pix_cnt;        // compteur pixels dans la trame
    reg [15:0] pix_lo;          // pixel pair (stocké en attendant le 2e)
    reg [23:0] idle_cnt;       // timeout S_CAPTURE : plus de pixels depuis N cycles
    reg [31:0] img_size;       // taille image en mots 32 bits
    reg frame_done_sticky;     // latch done: set à S_DONE, clear au prochain trigger
    reg armed;                 // 1 quand start_capture a été vu (armé), clear après single-shot
    reg [31:0] dbg_pix_count;  // compteur debug pix_pulse

    assign buffer_status = buf_idx;
    assign frame_done_irq = frame_done_sticky;
    assign cam_sdram_busy = (state == S_WAIT_FRAME) || (state == S_CAPTURE) || (state == S_DONE);

    // Taille image = width × height mots 32 bits (1 pixel RGB565 par mot, upper 16 bits = 0)
    wire [31:0] img_size_w = cam_width * cam_height;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= S_IDLE;
            armed <= 0;
            buf_idx <= 0;
            wr_addr <= 0;
            pix_cnt <= 0;
            pix_lo <= 0;
            idle_cnt <= 0;
            fifo_flush <= 0;
            frame_cnt <= 0;
            dbg_pix_count <= 0;
            frame_done_sticky <= 0;
            sdram_req <= 0;
            sdram_addr <= 0;
            sdram_wdata <= 0;
            sdram_wstrb <= 0;
        end else begin
            fifo_rd <= 0;
            fifo_flush <= 0;
            case (state)
                S_IDLE: begin
                    sdram_req <= 0;
                    if (start_capture && !armed) begin
                        armed <= 1;
                        state <= S_ARMED;
                        buf_idx <= 0;
                    end
                end

                S_ARMED: begin
                    sdram_req <= 0;
                    // Attente d'un trigger (niveau sw_trigger accepté : pas de front requis,
                    // sinon on peut rater le pulse si CTRL est écrit avant d'entrer en S_ARMED).
                    // Aucun déclenchement tant que le DMA verrouille la SDRAM.
                    if (!sdram_dma_lock &&
                        (sw_trigger || (enable_gpio && ext_trig_pulse) || timer_pulse)) begin
                        frame_done_sticky <= 0;  // clear done au nouveau trigger
                        state <= S_WAIT_FRAME;   // attend le prochain début de trame
                    end
                end

                S_WAIT_FRAME: begin
                    sdram_req <= 0;
                    // Entrée en capture UNIQUEMENT sur frame_start (pulse 8 cycles, fiable).
                    // On ne flush que là : les pixels présents sont ceux de la nouvelle trame.
                    if (frame_start_pulse) begin
                        fifo_flush <= 1;
                        frame_done_sticky <= 0;  // clear done pendant la capture
                        wr_addr <= (buf_idx == 0) ? cam_buf0 : cam_buf1;
                        pix_cnt <= 0;
                        state <= S_CAPTURE;
                    end
                end

                S_CAPTURE: begin
                    fifo_rd <= 0;
                    // Drain FIFO : 2 pixels RGB565 par mot 32 bits (débit SDRAM doublé)
                    if (!fifo_empty && !sdram_req && pix_cnt < img_size_w) begin
                        if (pix_cnt[0] == 0) begin
                            // pixel pair bas : on le garde, pas d'écriture SDRAM
                            pix_lo      <= fifo_dout;
                            fifo_rd     <= 1;
                            pix_cnt     <= pix_cnt + 1;
                            dbg_pix_count <= dbg_pix_count + 1;
                        end else begin
                            // pixel pair haut : écrit {fifo_dout, pix_lo}
                            sdram_req   <= 1;
                            sdram_addr  <= wr_addr;
                            sdram_wdata <= {fifo_dout, pix_lo};
                            sdram_wstrb <= 4'hF;   // 2 pixels 16 bits
                            fifo_rd     <= 1;
                            pix_cnt     <= pix_cnt + 1;
                            dbg_pix_count <= dbg_pix_count + 1;
                            idle_cnt    <= 0;
                        end
                    end else if (fifo_empty) begin
                        idle_cnt <= idle_cnt + 1;   // aucun pixel en attente
                    end
                    if (sdram_req && sdram_ready) begin
                        sdram_req <= 0;
                        wr_addr   <= wr_addr + 4;
                    end
                    // fin de trame : frame_end, image complète, ou timeout (plus de pixels depuis 100k cycles)
                    if (frame_end_pulse || pix_cnt >= img_size_w || idle_cnt > 100000) begin
                        sdram_req <= 0;
                        state <= S_DONE;
                    end
                end

                S_DONE: begin
                    sdram_req <= 0;
                    frame_done_sticky <= 1;  // latch done (sticky pour polling CPU)
                    frame_cnt <= frame_cnt + 1;
                    buf_idx <= ~buf_idx[0];
                    if (single_shot) begin
                        armed <= 0;  // désarme: attend un nouveau start_capture (front)
                        state <= S_IDLE;
                    end else if (!start_capture) begin
                        state <= S_IDLE;
                    end else begin
                        // mode continu : capture la trame suivante directement
                        state <= S_WAIT_FRAME;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // ---- MMIO ----
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            cam_ctrl <= 0; cam_width <= 1280; cam_height <= 960;
            cam_buf0 <= 32'h1000_0000;
            cam_buf1 <= 32'h1000_0000 + (640*480*2);   // 2 octets/pixel (2 pixels RGB565 par mot 32 bits)
            cam_timer_ms <= 0;
            reg_rdata <= 0; reg_ready <= 0;
        end else begin
            reg_ready <= 0;
            if (reg_sel && reg_we) begin
                case (reg_off[5:2])
                    4'h8: cam_ctrl     <= reg_wdata;   // 0x20
                    4'h9: ;                            // 0x24 STATUS (RO)
                    4'hA: cam_width    <= reg_wdata;   // 0x28
                    4'hB: cam_height   <= reg_wdata;   // 0x2C
                    4'hC: cam_buf0     <= reg_wdata;   // 0x30
                    4'hD: cam_buf1     <= reg_wdata;   // 0x34
                    4'hE: cam_timer_ms <= reg_wdata;   // 0x38
                    4'hF: ;                            // 0x3C FRAME_CNT (RO)
                endcase
                reg_ready <= 1;
            end else if (reg_sel && !reg_we) begin
                case (reg_off[5:2])
                    4'h8: reg_rdata <= cam_ctrl;
                    4'h9: reg_rdata <= {frame_cnt[23:0], state[2:0], ext_trig, buf_idx[0], frame_done_irq, (state != S_IDLE && state != S_ARMED), (state == S_ARMED || state == S_CAPTURE)};
                    4'hA: reg_rdata <= cam_width;
                    4'hB: reg_rdata <= cam_height;
                    4'hC: reg_rdata <= cam_buf0;
                    4'hD: reg_rdata <= cam_buf1;
                    4'hE: reg_rdata <= dbg_pix_count; // 0x38 read → total pix_pulse
                    4'hF: reg_rdata <= pix_cnt; // nb de pixels écrits lors de la dernière capture
                    default: reg_rdata <= 0;
                endcase
                reg_ready <= 1;
            end
        end
    end

endmodule
`default_nettype wire
