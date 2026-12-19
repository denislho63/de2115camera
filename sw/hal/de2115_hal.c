/* ============================================================================
 *  de2115_hal.c — Implémentation de la HAL DE2-115 pour PicoRV32
 * ==========================================================================*/
#include "de2115_hal.h"

/* ===================== HMI ===================== */
void hmi_init(void) {
    REG_HEX = 0;
    REG_LEDR = 0;
    REG_LEDG = 0;
    REG_HMI_CTRL = 0x1;   /* enable KEY edge IRQ */
}

void hex_write(uint32_t value) { REG_HEX = value; }
uint32_t hex_read(void)         { return REG_HEX; }
void ledr_write(uint32_t mask)  { REG_LEDR = mask & 0x3FFFF; }
void ledg_write(uint32_t mask)  { REG_LEDG = mask & 0x1FF; }
uint32_t key_read(void)          { return REG_KEY & 0xF; }
uint32_t sw_read(void)           { return REG_SW & 0x3FFFF; }
uint32_t key_edge_read(void)    { return REG_KEY_EDGE & 0xF; }
void key_edge_clear(uint32_t m) { *(volatile uint32_t *)(HMI_BASE + 0x1C) = m; }
void key_irq_enable(bool en)    { REG_HMI_CTRL = en ? 0x1 : 0x0; }

/* ===================== UART système (460800) ===================== */
void uart_sys_init(void) {
    REG_UART_SYS_CTRL = 0;   /* diviseur par défaut = 460800 */
}

void uart_sys_putc(char c) {
    while (REG_UART_SYS_STAT & 0x2) { }   /* attendre !tx_busy */
    REG_UART_SYS_DATA = (uint8_t)c;
}

void uart_sys_puts(const char *s) {
    while (*s) uart_sys_putc(*s++);
}

void uart_sys_puthex(uint32_t v) {
    const char *h = "0123456789abcdef";
    uart_sys_puts("0x");
    for (int i = 28; i >= 0; i -= 4) uart_sys_putc(h[(v >> i) & 0xF]);
}

bool uart_sys_rx_ready(void) {
    return (REG_UART_SYS_STAT & 0x1) != 0;
}

int uart_sys_getc(void) {
    while (!uart_sys_rx_ready()) { }
    return (int)(REG_UART_SYS_DATA & 0xFF);
}

/* ===================== UART app (115200) ===================== */
void uart_app_init(uint32_t baud) {
    REG_UART_CTRL = (50000000u / baud) & 0xFFFF;
}

void uart_app_putc(char c) {
    while (REG_UART_STAT & 0x2) { }
    REG_UART_DATA = (uint8_t)c;
}

void uart_app_puts(const char *s) {
    while (*s) uart_app_putc(*s++);
}

bool uart_app_rx_ready(void) { return (REG_UART_STAT & 0x1) != 0; }
uint8_t uart_app_getc(void)  { return (uint8_t)(REG_UART_DATA & 0xFF); }

/* ===================== I2C Master ===================== */
void i2c_master_init(void) { REG_I2CM_CTRL = 0; }

bool i2c_master_write(uint8_t slave_addr, uint8_t reg, uint8_t data) {
    REG_I2CM_ADDR = ((uint32_t)slave_addr << 1) | 0;  /* write */
    REG_I2CM_DATA = ((uint32_t)reg << 8) | data;
    REG_I2CM_CTRL = 0x1;                                /* start */
    while (REG_I2CM_STAT & 0x1) { }                  /* busy */
    return !(REG_I2CM_STAT & 0x4);                    /* !ack_error */
}

uint8_t i2c_master_read(uint8_t slave_addr, uint8_t reg) {
    REG_I2CM_ADDR = ((uint32_t)slave_addr << 1) | 0;
    REG_I2CM_DATA = ((uint32_t)reg << 8);
    REG_I2CM_CTRL = 0x3;                              /* start + read */
    while (REG_I2CM_STAT & 0x1) { }
    return (uint8_t)(REG_I2CM_DATA & 0xFF);
}

bool i2c_master_write_block(uint8_t slave_addr, const uint8_t *data, uint32_t len) {
    for (uint32_t i = 0; i < len; i++) {
        if (!i2c_master_write(slave_addr, (uint8_t)i, data[i])) return false;
    }
    return true;
}

/* ===================== I2C Slave ===================== */
void i2c_slave_init(uint8_t addr)   { REG_I2CS_ADDR = addr & 0x7F; }
void i2c_slave_set_tx(uint8_t data)  { REG_I2CS_TX = data; }
uint8_t i2c_slave_get_rx(void)      { return (uint8_t)(REG_I2CS_RX & 0xFF); }
bool i2c_slave_rx_valid(void)       { return (REG_I2CS_STAT & 0x2) != 0; }

/* ===================== SPI Master ===================== */
void spi_master_init(uint8_t clock_div) {
    REG_SPIM_CTRL = ((uint32_t)clock_div << 8) | 0x0;
}

uint8_t spi_master_transfer(uint8_t data) {
    REG_SPIM_DATA = data;
    REG_SPIM_CTRL |= 0x1;              /* start */
    while (REG_SPIM_STAT & 0x1) { }   /* busy */
    return (uint8_t)(REG_SPIM_DATA & 0xFF);
}

void spi_master_write(const uint8_t *data, uint32_t len) {
    for (uint32_t i = 0; i < len; i++) spi_master_transfer(data[i]);
}

void spi_master_read(uint8_t *buf, uint32_t len) {
    for (uint32_t i = 0; i < len; i++) buf[i] = spi_master_transfer(0xFF);
}

/* ===================== SPI Slave ===================== */
void spi_slave_set_tx(uint8_t data)  { REG_SPIS_TX = data; }
uint8_t spi_slave_get_rx(void)       { return (uint8_t)(REG_SPIS_RX & 0xFF); }
bool spi_slave_rx_valid(void)       { return (REG_SPIS_STAT & 0x1) != 0; }

/* ===================== DMA ===================== */
void dma_transfer(uint32_t src, uint32_t dst, uint32_t len,
                  uint8_t src_type, uint8_t dst_type) {
    /* Préparer un descripteur temporaire en BRAM */
    volatile dma_desc_t *d = (volatile dma_desc_t *)BRAM0_BASE;
    d->src_addr = src;
    d->dst_addr = dst;
    d->length   = len;
    d->ctrl     = ((uint32_t)dst_type << 8) | ((uint32_t)src_type << 4);
    d->next     = 0;

    REG_DMA_DESC = BRAM0_BASE;
    REG_DMA_CTRL = 0x3;   /* start + irq_en */
    while (REG_DMA_STAT & 0x1) { }   /* attendre fin */
}

void dma_chain(dma_desc_t *descs, uint32_t count) {
    /* Chaîner les descripteurs */
    for (uint32_t i = 0; i < count - 1; i++) {
        descs[i].next = (uint32_t)&descs[i + 1];
    }
    descs[count - 1].next = 0;

    REG_DMA_DESC = (uint32_t)descs;
    REG_DMA_CTRL = 0x3;
    while (REG_DMA_STAT & 0x1) { }
}

void dma_wait_done(void)     { while (REG_DMA_STAT & 0x1) { } }
bool dma_is_busy(void)       { return (REG_DMA_STAT & 0x1) != 0; }
uint32_t dma_progress(void)  { return REG_DMA_PROG; }

/* ---- Helpers spécialisés ---- */
void dma_sdram_to_sdram(uint32_t src, uint32_t dst, uint32_t len) {
    dma_transfer(src, dst, len, DMA_T_SDRAM, DMA_T_SDRAM);
}

void dma_sdram_to_sdcard(uint32_t sdram_addr, uint32_t sd_block, uint32_t len) {
    dma_transfer(sdram_addr, sd_block, len, DMA_T_SDRAM, DMA_T_SDCARD);
}

void dma_sdcard_to_sdram(uint32_t sd_block, uint32_t sdram_addr, uint32_t len) {
    dma_transfer(sd_block, sdram_addr, len, DMA_T_SDCARD, DMA_T_SDRAM);
}

void dma_sdram_to_bram(uint32_t sdram_addr, uint32_t bram_base, uint32_t len) {
    uint8_t blk = (bram_base >> 13) & 0x3;  /* 0..3 */
    dma_transfer(sdram_addr, bram_base, len, DMA_T_SDRAM, DMA_T_BRAM0 + blk);
}

void dma_bram_to_sdram(uint32_t bram_base, uint32_t sdram_addr, uint32_t len) {
    uint8_t blk = (bram_base >> 13) & 0x3;
    dma_transfer(bram_base, sdram_addr, len, DMA_T_BRAM0 + blk, DMA_T_SDRAM);
}

/* ---- Image VGA : SDRAM → SRAM (frame buffer) ---- */
void dma_image_to_vga(uint32_t sdram_addr, uint32_t pixels) {
    REG_VGA_DMA_SRC  = sdram_addr;
    REG_VGA_DMA_DST  = 0;           /* SRAM adresse 0 */
    REG_VGA_DMA_LEN  = pixels;      /* ex: 640*480 */
    REG_VGA_DMA_CTRL = 0x1;         /* start */
    while (REG_VGA_DMA_STAT & 0x1) { }
}

/* ===================== IRQ ===================== */
void irq_init(void) {
    REG_IRQ_ENABLE = 0;
    REG_IRQ_CLEAR  = 0xFFFFFFFF;
}

void irq_enable(uint32_t irq_num) {
    REG_IRQ_ENABLE |= (1u << irq_num);
}

void irq_disable(uint32_t irq_num) {
    REG_IRQ_ENABLE &= ~(1u << irq_num);
}

void irq_clear(uint32_t irq_num) {
    REG_IRQ_CLEAR = (1u << irq_num);
}

uint32_t irq_status(void) { return REG_IRQ_STATUS; }

void irq_enable_all(uint32_t mask) { REG_IRQ_ENABLE = mask; }

/* ===================== Timers ===================== */
void timer_init(uint8_t n, uint32_t compare, bool auto_reload) {
    REG_TIMER_COMPARE(n) = compare;
    REG_TIMER_CTRL(n)    = (auto_reload ? 0x2 : 0x0);
}

void timer_start(uint8_t n) { REG_TIMER_CTRL(n) |= 0x1; }
void timer_stop(uint8_t n)  { REG_TIMER_CTRL(n) &= ~0x1u; }
uint32_t timer_value(uint8_t n)    { return REG_TIMER_VALUE(n); }
void timer_set_compare(uint8_t n, uint32_t v) { REG_TIMER_COMPARE(n) = v; }

/* ===================== USB Device (CY7C67200) ===================== */
void usb_init(void) {
    REG_USB_CTRL = 0x1;   /* init : charger firmware device dans CY7C67200 */
    while (REG_USB_STAT & 0x1) { }   /* attendre fin init */
}

bool usb_is_connected(void) {
    return (REG_USB_STAT & 0x8) != 0;   /* bit3 = connected */
}

void usb_send(uint8_t byte) {
    REG_USB_TX_DATA = byte;
    REG_USB_TX_LEN  = 1;
    REG_USB_CTRL    = 0x2;   /* bit1 = tx_start */
    while (REG_USB_STAT & 0x1) { }   /* attendre !busy */
}

void usb_send_buf(const uint8_t *buf, uint32_t len) {
    for (uint32_t i = 0; i < len; i++) usb_send(buf[i]);
}

bool usb_rx_ready(void) {
    return (REG_USB_STAT & 0x2) != 0;   /* bit1 = rx_valid */
}

uint8_t usb_recv(void) {
    while (!usb_rx_ready()) { }
    return (uint8_t)(REG_USB_RX_DATA & 0xFF);
}

uint32_t usb_recv_buf(uint8_t *buf, uint32_t max_len) {
    uint32_t n = 0;
    while (n < max_len && usb_rx_ready()) {
        buf[n++] = (uint8_t)(REG_USB_RX_DATA & 0xFF);
    }
    return n;
}

uint32_t usb_rx_count(void) {
    return REG_USB_RX_LEN;
}

void usb_putc(char c) { usb_send((uint8_t)c); }

void usb_puts(const char *s) {
    while (*s) usb_putc(*s++);
}

void usb_puthex(uint32_t v) {
    const char *h = "0123456789abcdef";
    usb_puts("0x");
    for (int i = 28; i >= 0; i -= 4) usb_putc(h[(v >> i) & 0xF]);
}

/* ===================== LCD 16x2 HD44780 ===================== */
static void lcd_wait(void) {
    while (REG_LCD_STAT & 0x1) { }   /* attendre !busy */
}

void lcd_init(void) {
    delay_ms(50);                     /* attendre alim LCD */
    REG_LCD_CTRL = 0x0;              /* function set 8 bits, 2 lignes */
    lcd_wait();
    REG_LCD_CTRL = 0x1;              /* display ON, cursor OFF */
    lcd_wait();
    lcd_clear();
    REG_LCD_CTRL = 0x2;              /* entry mode : increment */
    lcd_wait();
}

void lcd_clear(void) {
    REG_LCD_CTRL = 0x2;   /* clear (bit1=1 dans le champ 2'b10) → en fait CMD_CLEAR */
    /* Le hardware mappe : CTRL[1:0]=2'b10 → CMD_CLEAR */
    lcd_wait();
    delay_ms(2);           /* clear display prend ~1.52 ms */
}

void lcd_home(void) {
    REG_LCD_CTRL = 0x3;   /* 2'b11 → CMD_HOME */
    lcd_wait();
    delay_us(1600);
}

void lcd_set_cursor(uint8_t col, uint8_t row) {
    uint8_t addr = (row == 0) ? (0x80 + col) : (0xC0 + col);
    REG_LCD_POS = addr & 0x7F;   /* set DDRAM address */
    lcd_wait();
}

void lcd_putc(char c) {
    REG_LCD_DATA = (uint8_t)c;
    lcd_wait();
}

void lcd_puts(const char *s) {
    while (*s) lcd_putc(*s++);
}

void lcd_puts_at(uint8_t col, uint8_t row, const char *s) {
    lcd_set_cursor(col, row);
    lcd_puts(s);
}

void lcd_puthex(uint32_t v) {
    const char *h = "0123456789ABCDEF";
    for (int i = 28; i >= 0; i -= 4) lcd_putc(h[(v >> i) & 0xF]);
}

/* ===================== SD Card ===================== */
bool sd_init(void) {
    REG_SD_ADDR = 0;
    REG_SD_CTRL = 1;   /* start init */
    /* timeout ~100ms */
    for (volatile uint32_t i = 0; i < 5000000; i++) {
        if (!(REG_SD_STAT & 0x1)) return !(REG_SD_STAT & 0x4); /* !error */
    }
    return false;
}

void sd_read_sectors(uint32_t sector, uint32_t count, uint32_t sdram_dst) {
    for (uint32_t i = 0; i < count; i++) {
        REG_SD_ADDR = sector + i;
        REG_SD_LEN  = 512;
        REG_SD_DST  = sdram_dst + i * 512;
        REG_SD_CTRL = 1;
        while (REG_SD_STAT & 0x1) { }
    }
}

void sd_read_to_sdram(uint32_t sector, uint32_t count, void *dst) {
    sd_read_sectors(sector, count, (uint32_t)dst);
}

/* ===================== Delay ===================== */
void delay_us(uint32_t us) {
    /* ~50 MHz → 1 us = 50 cycles */
    volatile uint32_t n = us * 50;
    while (n--) __asm__ volatile ("nop");
}

void delay_ms(uint32_t ms) {
    while (ms--) delay_us(1000);
}

/* ===================== Caméra D5M — capture SDRAM double buffer ===================== */

void cam_init(uint16_t width, uint16_t height) {
    REG_CAM_ENG_WIDTH  = width;
    REG_CAM_ENG_HEIGHT = height;
    REG_CAM_ENG_BUF0   = SDRAM_BASE;                          /* 0x1000_0000 */
    REG_CAM_ENG_BUF1   = SDRAM_BASE + ((uint32_t)width * height * 2u);
    REG_CAM_ENG_TIMER  = 0;                                    /* pas de timer auto */
    REG_CAM_ENG_CTRL   = CAM_CTRL_START | CAM_CTRL_SINGLE;     /* mode single-shot, start armé */
}

uint32_t cam_request_image(uint8_t buffer_num) {
    /* buffer_num: 1 → buf0, 2 → buf1. On force l'adresse du buffer choisi
     * et on déclenche un SW trigger. */
    uint32_t buf_addr;
    if (buffer_num == 2) {
        buf_addr = REG_CAM_ENG_BUF1;
    } else {
        buf_addr = REG_CAM_ENG_BUF0;
        buffer_num = 1;
    }

    /* Sélectionne le buffer cible en écrivant BUF0 (le moteur alterne,
     * mais en single-shot on resette buf_idx à 0 → on écrit dans BUF0).
     * Pour forcer le buffer 2, on inverse temporairement BUF0/BUF1. */
    if (buffer_num == 2) {
        uint32_t tmp = REG_CAM_ENG_BUF0;
        REG_CAM_ENG_BUF0 = REG_CAM_ENG_BUF1;
        REG_CAM_ENG_BUF1 = tmp;
    }

    /* Arme + trigger SW */
    REG_CAM_ENG_CTRL = CAM_CTRL_START | CAM_CTRL_SINGLE | CAM_CTRL_SW_TRIG;

    /* Attend la fin de trame */
    cam_wait_frame_done();

    /* Restaure BUF0/BUF1 si on avait inversé */
    if (buffer_num == 2) {
        uint32_t tmp = REG_CAM_ENG_BUF0;
        REG_CAM_ENG_BUF0 = REG_CAM_ENG_BUF1;
        REG_CAM_ENG_BUF1 = tmp;
    }

    /* Réarme pour la prochaine capture */
    REG_CAM_ENG_CTRL = CAM_CTRL_START | CAM_CTRL_SINGLE;

    return buf_addr;
}

void cam_wait_frame_done(void) {
    /* Polling: attend que busy retombe et que done soit actif */
    uint32_t timeout = 100000000u;  /* ~2s à 50MHz */
    while (timeout--) {
        uint32_t st = REG_CAM_ENG_STATUS;
        if ((st & CAM_STAT_DONE) && !(st & CAM_STAT_BUSY))
            return;
    }
}

uint8_t rgb565_to_gray8(uint16_t rgb565) {
    /* Extraction canaux: R[15:11], G[10:5], B[4:0] */
    uint8_t r5 = (rgb565 >> 11) & 0x1F;
    uint8_t g6 = (rgb565 >> 5)  & 0x3F;
    uint8_t b5 =  rgb565        & 0x1F;
    /* Expansion en 8 bits */
    uint8_t r8 = (r5 << 3) | (r5 >> 2);
    uint8_t g8 = (g6 << 2) | (g6 >> 4);
    uint8_t b8 = (b5 << 3) | (b5 >> 2);
    /* Luminosité: Y = (77*R + 150*G + 29*B) >> 8 */
    return (uint8_t)((77u * r8 + 150u * g8 + 29u * b8) >> 8);
}

uint32_t cam_count_noise_pixels(uint8_t buffer_num, uint8_t threshold) {
    uint32_t buf_addr = (buffer_num == 2) ? REG_CAM_ENG_BUF1 : REG_CAM_ENG_BUF0;
    uint32_t w = REG_CAM_ENG_WIDTH;
    uint32_t h = REG_CAM_ENG_HEIGHT;
    uint32_t total_pixels = w * h;
    uint32_t count = 0;

    /* Les pixels RGB565 sont stockés 2 par mot 32 bits en SDRAM:
     * mot[15:0] = pixel pair, mot[31:16] = pixel impair */
    volatile uint32_t *sdram = (volatile uint32_t *)buf_addr;
    uint32_t n_words = total_pixels / 2;

    for (uint32_t i = 0; i < n_words; i++) {
        uint32_t word = sdram[i];
        uint16_t pix_even = (uint16_t)(word & 0xFFFF);
        uint16_t pix_odd  = (uint16_t)(word >> 16);

        if (rgb565_to_gray8(pix_even) > threshold) count++;
        if (rgb565_to_gray8(pix_odd)  > threshold) count++;
    }

    /* Pixel restant si nombre impair */
    if (total_pixels & 1) {
        uint16_t last = (uint16_t)(sdram[n_words] & 0xFFFF);
        if (rgb565_to_gray8(last) > threshold) count++;
    }

    return count;
}

void hex_write4(uint16_t value) {
    /* Affiche value (16 bits) sur HEX0-HEX3, HEX4-7 à 0 */
    REG_HEX = (uint32_t)value;
}
