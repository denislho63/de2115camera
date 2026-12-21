/* ============================================================================
 *  dma.c — HAL du DMA à transferts exclusifs (dma_xfer @ 0x2000_00C0)
 * ==========================================================================*/
#include "dma.h"

int dma2_start(uint8_t op, uint32_t src, uint32_t dst, uint32_t len) {
    if (op > DMA2_OP_SRAM_BRAM || len == 0) return -1;
    if ((op == DMA2_OP_SD_SD_RGB8 || op == DMA2_OP_SD_SD_GRAY) && (len & 7u)) return -1;
    if (REG_DMA2_STAT & DMA2_STAT_BUSY) return -1;
    REG_DMA2_SRC  = src;
    REG_DMA2_DST  = dst;
    REG_DMA2_LEN  = len;
    REG_DMA2_CTRL = DMA2_OP(op) | DMA2_CTRL_IRQ_EN | DMA2_CTRL_START;
    return 0;
}

void dma2_wait(void) {
    while (REG_DMA2_STAT & DMA2_STAT_BUSY) { }
}

int dma2_poll(uint32_t timeout_loops) {
    while (timeout_loops--) {
        uint32_t st = REG_DMA2_STAT;
        if (st & DMA2_STAT_ERROR) return 1;
        if ((st & DMA2_STAT_BUSY) == 0) return 0;   /* done */
    }
    return -1;
}

uint32_t dma2_locks(void) {
    return REG_DMA2_LOCKS;
}

void dma2_xfer(uint8_t op, uint32_t src, uint32_t dst, uint32_t len) {
    if (dma2_start(op, src, dst, len) == 0) dma2_wait();
}

/* ============================================================================
 *  Dump UART système (460800) — validation de blocs de données
 * ==========================================================================*/
static void du_putc(uint8_t c) {
    while (REG_UART_SYS_STAT & 2u) { }          /* attendre !tx_busy */
    REG_UART_SYS_DATA = c;
}
static void du_puts(const char *s) {
    while (*s) du_putc((uint8_t)*s++);
}
static void du_hex(uint32_t v, int ndigits) {
    for (int i = ndigits - 1; i >= 0; i--) {
        uint32_t d = (v >> (i * 4)) & 0xFu;
        du_putc((uint8_t)(d < 10 ? '0' + d : 'A' + d - 10));
    }
}

/* envoie n octets en hex (16 octets/ligne), retourne la somme des octets */
static uint32_t du_dump_bytes(const volatile uint8_t *p, uint32_t n) {
    uint32_t sum = 0;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t b = p[i];
        sum += b;
        du_hex(b, 2);
        if ((i & 15u) == 15u) du_putc('\n');
    }
    if (n & 15u) du_putc('\n');
    return sum;
}

int dump_uart_bram(uint32_t bram_addr, uint32_t size) {
    du_puts("DUMP BRAM ");
    du_hex(bram_addr, 8); du_putc(' '); du_hex(size, 8); du_putc('\n');
    uint32_t sum = du_dump_bytes((const volatile uint8_t *)bram_addr, size);
    du_puts("DUMP END SUM="); du_hex(sum, 8); du_putc('\n');
    return 0;
}

/* copie `size` octets de `src` vers les blocs BRAM (paquets de 8 Ko, op DMA),
 * dump chaque paquet sur l'UART. tag = "SDRAM" ou "SRAM". */
static int dump_via_dma(uint8_t op, uint32_t src, uint32_t size, const char *tag) {
    du_puts("DUMP "); du_puts(tag); du_putc(' ');
    du_hex(src, 8); du_putc(' '); du_hex(size, 8); du_putc('\n');
    uint32_t off = 0, sum = 0;
    while (off < size) {
        uint32_t n = size - off;
        if (n > BRAM_BLOCK_SIZE) n = BRAM_BLOCK_SIZE;
        uint32_t dst = BRAM0_BASE + ((off / BRAM_BLOCK_SIZE) & 3u) * BRAM_BLOCK_SIZE;
        if (dma2_start(op, src + off, dst, n) != 0) return -1;
        dma2_wait();
        if (REG_DMA2_STAT & DMA2_STAT_ERROR) return -1;
        sum += du_dump_bytes((const volatile uint8_t *)dst, n);
        off += n;
    }
    du_puts("DUMP END SUM="); du_hex(sum, 8); du_putc('\n');
    return 0;
}

int dump_uart_bram_sdram(uint32_t sdram_addr, uint32_t size) {
    return dump_via_dma(DMA2_OP_SD_BRAM, sdram_addr, size, "SDRAM");
}

int dump_uart_bram_sram(uint32_t sram_addr, uint32_t size) {
    return dump_via_dma(DMA2_OP_SRAM_BRAM, sram_addr, size, "SRAM");
}
