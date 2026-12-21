/* ============================================================================
 *  autotest.c — Suite d'auto-tests matériels du SoC DE2-115 (PicoRV32)
 *
 *  Déclenchement au boot : SW[4]=1 ou KEY[3] enfoncée (voir bootloader.c).
 *  Fin : appui sur KEY[0] -> retour au boot normal.
 *
 *  8 tests :
 *    0 BRAM interne 32 Ko      4 DMA exclusif : les 9 ops + locks + progress
 *    1 SRAM 1 Mo (4 blocs)     5 VGA 8 bpp : 3 blocs, 5 vmodes, lock
 *    2 SDRAM 1 Mo              6 Analyseur logique : acqui + rendu VGA + pixels
 *    3 Blocs BRAM 4x8 Ko       7 HMI (HEX/LEDR/LEDG) + timers + PS/2 idle
 *
 *  Signaux de test :
 *    - HEX0 = n° du test en cours, HEX1 = statut (0=OK, E=KO), HEX2-3 = détail
 *    - LEDR bit i : allumée pendant le test i, reste allumée si KO (masque final)
 *    - LEDG bit i : test i passé (LEDG[8] = clignotant 1 Hz HW, non utilisé)
 *    - LEDR en chenillard pendant l'attente des transferts DMA (activité)
 *    - VGA : rapport texte en haut (lignes 0-9, bloc 1), le test 6 laisse le
 *      chronogramme LA visible en dessous (y>=80). Fin : HEX0=F,
 *      HEX1=masque pass, HEX2-3=masque fail.
 * ==========================================================================*/
#include <stdint.h>
#include "autotest.h"
#include "hal/de2115_regs.h"
#include "hal/font8x8.h"
#include "hal/dma.h"

/* ---- Registres locaux (non dans de2115_regs.h) ---- */
#define LA_CTRL   (*(volatile uint32_t *)0x20000900u)
#define LA_STAT   (*(volatile uint32_t *)0x20000904u)   /* bit2 = done */
#define LA_COUNT  (*(volatile uint32_t *)0x20000908u)
#define LA_TRIG   (*(volatile uint32_t *)0x2000090Cu)
#define LA_IDX    (*(volatile uint32_t *)0x20000910u)
#define LA_DATA   (*(volatile uint32_t *)0x20000914u)
#define LA_DEPTH  1024u

/* ---- Frame buffer 8 bpp (blocs SRAM) ---- */
#define FB1 0x50000000u
#define FB2 0x5004B000u
#define FB3 0x50096000u
#define FB4 0x500E1000u   /* bloc 4 libre : zone DMA SRAM des tests */
#define IMG 0x4B000u      /* 640*480 */

/* ---- Couleurs 8 bpp RRRGGGBB ---- */
#define C_BLACK 0x00u
#define C_WHITE 0xFFu
#define C_RED   0xE0u
#define C_GREEN 0x1Cu
#define C_BLUE  0x03u
#define C_YEL   0xFCu
#define C_CYAN  0x1Fu
#define C_GRY   0x92u
#define TRANSP  0xDBu

/* ---- Zones SDRAM de test (loin des buffers caméra 0x1000_0000) ---- */
#define SD_A 0x10800000u
#define SD_B 0x10810000u
#define SD_C 0x10820000u
#define SD_D 0x10830000u
#define SD_E 0x10840000u
#define SD_F 0x10850000u
#define SD_G 0x10860000u
#define TEST_LEN 4096u

/* ============================================================================
 *  Petites primitives locales (le bootloader garde les siennes en static)
 * ==========================================================================*/
static volatile uint32_t *const FBW = (volatile uint32_t *)FB1;

static void at_delay_ms(uint32_t ms) {
    for (volatile uint32_t i = 4167u * ms; i != 0; i--) { }
}

static void at_poke32(volatile uint32_t *a, uint32_t v) { *a = v; }

/* primitives sur une base d'image quelconque (FB1/FB2/FB3) */
static void at_plot_b(uint32_t base, int x, int y, uint8_t c) {   /* RMW octet */
    uint32_t off = (uint32_t)y * 640u + (uint32_t)x;
    volatile uint32_t *w = (volatile uint32_t *)base + (off >> 2);
    uint32_t v = *w;
    int sh = (int)((off & 3u) * 8u);
    *w = (v & ~(0xFFu << sh)) | ((uint32_t)c << sh);
}

static uint8_t at_get_b(uint32_t base, int x, int y) {
    uint32_t off = (uint32_t)y * 640u + (uint32_t)x;
    return (uint8_t)(((const volatile uint32_t *)base)[off >> 2] >> ((off & 3u) * 8u));
}

static void at_text_b(uint32_t base, int px, int py, const char *s, uint8_t col) {
    while (*s) {
        const uint8_t *g = font8x8[(uint8_t)*s];
        for (int r = 0; r < 8; r++) {
            uint8_t b = g[r];
            for (int dx = 0; dx < 8; dx++)
                if (b & (0x80u >> dx)) at_plot_b(base, px + dx, py + r, col);
        }
        px += 8; s++;
    }
}

static void at_plot(int x, int y, uint8_t c) { at_plot_b(FB1, x, y, c); }
static uint8_t at_getpixel(int x, int y) { return at_get_b(FB1, x, y); }
static void at_text(int px, int py, const char *s, uint8_t col) {
    at_text_b(FB1, px, py, s, col);
}

static void at_clear(uint32_t base, uint8_t c) {
    uint32_t w = c; w |= w << 8; w |= w << 16;
    volatile uint32_t *p = (volatile uint32_t *)base;
    for (uint32_t i = 0; i < 76800u; i++) at_poke32(p + i, w);
}

static char *at_puthex8(char *p, uint32_t v) {
    for (int i = 0; i < 8; i++) {
        uint32_t d = (v >> ((7 - i) * 4)) & 0xFu;
        *p++ = (char)(d < 10 ? '0' + d : 'A' + d - 10);
    }
    return p;
}

static char *at_putdec(char *p, uint32_t v) {
    char tmp[10]; int n = 0;
    do { tmp[n++] = (char)('0' + v % 10u); v /= 10u; } while (v);
    while (n) *p++ = tmp[--n];
    return p;
}

static void at_line(int line, const char *s, uint8_t col) {
    at_text(0, line * 8, s, col);
}

/* UART système 460800 — protocole de contrôle automatique (voir HANDOFF §20) :
 *   AT START
 *   AT <i> RUN <nom>                     début du test i
 *   AT <i> OK|FAIL <detail-hex8>         résultat du test i
 *   AT <i> STAT HEX=........ LEDR=..... LEDG=.....   état du panneau
 *   AT 4 OP=<op> SRC=........ DST=........ LEN=<n>  lancement transfert DMA
 *   AT 4 DONE ST=........ LOCKS=........ PROG=........  fin transfert DMA
 *   AT END PASS=<n> FAIL=<n> PASSMASK=........ FAILMASK=........
 */
static void at_uart_putc(uint8_t c) {
    while (REG_UART_SYS_STAT & 2u) { }
    REG_UART_SYS_DATA = c;
}
static void at_uart_puts(const char *s) {
    while (*s) at_uart_putc((uint8_t)*s++);
}
static void at_uart_hex8(uint32_t v) {
    for (int i = 0; i < 8; i++) {
        uint32_t d = (v >> ((7 - i) * 4)) & 0xFu;
        at_uart_putc((uint8_t)(d < 10 ? '0' + d : 'A' + d - 10));
    }
}
static void at_uart_dec(uint32_t v) {
    char tmp[10]; int n = 0;
    do { tmp[n++] = (char)('0' + v % 10u); v /= 10u; } while (v);
    while (n) at_uart_putc((uint8_t)tmp[--n]);
}

/* LCG déterministe pour les motifs de test */
static uint32_t at_lcg_state;
static uint32_t at_lcg(void) {
    at_lcg_state = at_lcg_state * 1664525u + 1013904223u;
    return at_lcg_state;
}

/* ============================================================================
 *  Framework de test
 * ==========================================================================*/
#define AT_NTESTS 8
static const char *const at_names[AT_NTESTS] = {
    "BRAM 32K", "SRAM 1M", "SDRAM 1M", "BRAM blocks",
    "DMA 9 ops", "VGA 8bpp", "LOGIC ANALYZER", "HMI+TIMER+PS2"
};
static uint32_t at_detail[AT_NTESTS];
static uint32_t at_ok[AT_NTESTS];
static uint32_t at_pass, at_fail;

static void at_draw_report(void) {
    char buf[80];
    for (int l = 0; l < 10; l++) {   /* efface lignes 0..9 (y 0..79) */
        volatile uint32_t *p = FBW + (uint32_t)l * 160u;
        for (int i = 0; i < 160; i++) at_poke32(p + i, 0);
    }
    at_line(0, "AUTOTEST DE2-115", C_WHITE);
    for (int i = 0; i < AT_NTESTS; i++) {
        char *p = buf;
        *p++ = (char)('0' + i); *p++ = ' ';
        const char *n = at_names[i];
        while (*n) *p++ = *n++;
        while (p < buf + 22) *p++ = ' ';
        if (at_ok[i]) { *p++ = 'O'; *p++ = 'K'; }
        else          { *p++ = 'K'; *p++ = 'O'; }
        *p++ = ' ';
        p = at_puthex8(p, at_detail[i]);
        *p = 0;
        at_line(i + 1, buf, at_ok[i] ? C_GREEN : C_RED);
    }
    /* ligne 9 : résumé */
    {
        char *p = buf;
        const char *s = "END pass=";
        while (*s) *p++ = *s++;
        p = at_putdec(p, at_pass);
        s = " fail=";
        while (*s) *p++ = *s++;
        p = at_putdec(p, at_fail);
        const char *e = (at_fail == 0) ? " ALL OK  KEY0=boot" : "  KEY0=boot";
        while (*e) *p++ = *e++;
        *p = 0;
        at_line(9, buf, at_fail ? C_RED : C_GREEN);
    }
}

static void at_uart_stat(int i) {
    at_uart_puts("AT "); at_uart_dec((uint32_t)i); at_uart_puts(" STAT HEX=");
    at_uart_hex8(REG_HEX);
    at_uart_puts(" LEDR="); at_uart_hex8(REG_LEDR);
    at_uart_puts(" LEDG="); at_uart_hex8(REG_LEDG & 0x1FFu);
    at_uart_puts("\n");
}

static void at_begin(int i) {
    REG_HEX = (uint32_t)i;                 /* HEX0 = n° test */
    REG_LEDR = 1u << i;                     /* LEDR bit i = test en cours */
    at_draw_report();
    at_uart_puts("AT "); at_uart_dec((uint32_t)i); at_uart_puts(" RUN ");
    at_uart_puts(at_names[i]); at_uart_puts("\n");
}

static void at_end(int i, uint32_t err) {
    at_detail[i] = err;
    if (err == 0) {
        at_ok[i] = 1; at_pass |= 1u << i;
        REG_HEX = ((uint32_t)i);            /* HEX1=0 OK */
    } else {
        at_ok[i] = 0; at_fail |= 1u << i;
        REG_HEX = (err << 16) | (0xEu << 8) | (uint32_t)i;  /* HEX1=E, HEX2-3=détail */
    }
    REG_LEDR = at_fail;                     /* bit i reste si KO */
    REG_LEDG = (uint8_t)at_pass;            /* bit i allumé si OK */
    at_draw_report();
    at_uart_puts("AT "); at_uart_dec((uint32_t)i);
    at_uart_puts(err ? " FAIL " : " OK ");
    at_uart_hex8(err); at_uart_puts("\n");
    at_uart_stat(i);
}

/* ============================================================================
 *  T0 : BRAM interne 32 Ko
 * ==========================================================================*/
static uint32_t test_bram32k(void) {
    volatile uint32_t *m = (volatile uint32_t *)0x0u;
    m[0x400] = 0xA5A5A5A5u;
    if (m[0x400] != 0xA5A5A5A5u) return 0x1000u;
    /* walking-1 / walking-0 sur 32 bits */
    for (int i = 0; i < 32; i++) m[0x800 + i] = 1u << i;
    for (int i = 0; i < 32; i++)
        if (m[0x800 + i] != (1u << i)) return 0x2000u + (uint32_t)i;
    for (int i = 0; i < 32; i++) m[0x800 + i] = ~(1u << i);
    for (int i = 0; i < 32; i++)
        if (m[0x800 + i] != ~(1u << i)) return 0x3000u + (uint32_t)i;
    /* test d'adresse complet : 8192 mots */
    for (uint32_t i = 0; i < 8192u; i++) m[i] = i ^ 0xA5A5A5A5u;
    for (uint32_t i = 0; i < 8192u; i++)
        if (m[i] != (i ^ 0xA5A5A5A5u)) return i * 4u;
    return 0;
}

/* ============================================================================
 *  T1 : SRAM 1 Mo (les 4 blocs) — VGA verrouillé (noir) pendant le test
 * ==========================================================================*/
static uint32_t test_sram1m(void) {
    volatile uint32_t *m = (volatile uint32_t *)SRAM_BASE;
    /* walking-1 en début de chaque bloc de 256 Ko */
    for (int b = 0; b < 4; b++) {
        volatile uint32_t *q = m + (uint32_t)b * 65536u;
        for (int i = 0; i < 32; i++) q[i] = 1u << i;
        for (int i = 0; i < 32; i++)
            if (q[i] != (1u << i)) return (uint32_t)b * 0x40000u + (uint32_t)i * 4u;
    }
    /* motif LCG sur les 256 Ko mots (1 Mo) + relecture */
    at_lcg_state = 0x12345678u;
    for (uint32_t i = 0; i < 262144u; i++) m[i] = at_lcg();
    at_lcg_state = 0x12345678u;
    for (uint32_t i = 0; i < 262144u; i++)
        if (m[i] != at_lcg()) return 0x50000000u + i * 4u;
    return 0;
}

/* ============================================================================
 *  T2 : SDRAM — 1 Mo à 0x1080_0000 (hors buffers caméra)
 * ==========================================================================*/
static uint32_t test_sdram1m(void) {
    volatile uint32_t *m = (volatile uint32_t *)SD_A;
    for (int i = 0; i < 32; i++) m[i] = 1u << i;
    for (int i = 0; i < 32; i++)
        if (m[i] != (1u << i)) return SD_A + (uint32_t)i * 4u;
    at_lcg_state = 0xCAFEBABEu;
    for (uint32_t i = 0; i < 262144u; i++) m[i] = at_lcg();
    at_lcg_state = 0xCAFEBABEu;
    for (uint32_t i = 0; i < 262144u; i++)
        if (m[i] != at_lcg()) return SD_A + i * 4u;
    return 0;
}

/* ============================================================================
 *  T3 : blocs BRAM 4 x 8 Ko @ 0x4000_0000
 * ==========================================================================*/
static uint32_t test_bram_blocks(void) {
    volatile uint32_t *m = (volatile uint32_t *)BRAM0_BASE;
    at_lcg_state = 0x0BADF00Du;
    for (uint32_t i = 0; i < 8192u; i++) m[i] = at_lcg();
    at_lcg_state = 0x0BADF00Du;
    for (uint32_t i = 0; i < 8192u; i++)
        if (m[i] != at_lcg()) return BRAM0_BASE + i * 4u;
    return 0;
}

/* ============================================================================
 *  T4 : DMA exclusif — les 9 ops, locks, done, progress, conversions
 * ==========================================================================*/
static uint8_t sw_rgb565_to_rgb8(uint16_t p) {
    uint32_t r5 = (p >> 11) & 0x1Fu, g6 = (p >> 5) & 0x3Fu, b5 = p & 0x1Fu;
    return (uint8_t)(((r5 >> 2) << 5) | ((g6 >> 3) << 2) | (b5 >> 3));
}
static uint8_t sw_rgb565_to_gray(uint16_t p) {
    uint32_t r5 = (p >> 11) & 0x1Fu, g6 = (p >> 5) & 0x3Fu, b5 = p & 0x1Fu;
    uint32_t r8 = (r5 << 3) | (r5 >> 2);
    uint32_t g8 = (g6 << 2) | (g6 >> 4);
    uint32_t b8 = (b5 << 3) | (b5 >> 2);
    return (uint8_t)((77u * r8 + 150u * g8 + 29u * b8) >> 8);
}

/* Lance un transfert, anime LEDR en chenillard, retourne STATUS final.
 * locks_seen = OU des REG_DMA2_LOCKS vus pendant le transfert. */
static uint32_t dma_run(uint8_t op, uint32_t src, uint32_t dst, uint32_t len,
                       uint32_t *locks_seen) {
    REG_DMA2_SRC = src;
    REG_DMA2_DST = dst;
    REG_DMA2_LEN = len;
    REG_DMA2_CTRL = DMA2_OP(op) | DMA2_CTRL_START;
    uint32_t seen = 0, k = 0, st = 0;
    for (;;) {
        st = REG_DMA2_STAT;
        seen |= REG_DMA2_LOCKS;
        if (!(st & DMA2_STAT_BUSY)) break;
        REG_LEDR = 1u << (k % 18u);         /* activité rapide */
        if (++k > 50000000u) { st = 0xFFu; break; }   /* timeout ~1 s */
    }
    *locks_seen = seen;
    return st;
}

/* dma_run + trace UART pour contrôle automatique */
static uint32_t dma_run_log(uint8_t op, uint32_t src, uint32_t dst, uint32_t len,
                            uint32_t *locks_seen) {
    at_uart_puts("AT 4 OP="); at_uart_dec(op);
    at_uart_puts(" SRC="); at_uart_hex8(src);
    at_uart_puts(" DST="); at_uart_hex8(dst);
    at_uart_puts(" LEN="); at_uart_dec(len);
    at_uart_puts("\n");
    uint32_t st = dma_run_log(op, src, dst, len, locks_seen);
    at_uart_puts("AT 4 DONE ST="); at_uart_hex8(st);
    at_uart_puts(" LOCKS="); at_uart_hex8(*locks_seen);
    at_uart_puts(" PROG="); at_uart_hex8(REG_DMA2_PROG);
    at_uart_puts("\n");
    return st;
}

static uint32_t cmp_words(uint32_t a, uint32_t b, uint32_t nwords) {
    const volatile uint32_t *pa = (const volatile uint32_t *)a;
    const volatile uint32_t *pb = (const volatile uint32_t *)b;
    for (uint32_t i = 0; i < nwords; i++)
        if (pa[i] != pb[i]) return a + i * 4u;
    return 0;
}

static uint32_t test_dma9(void) {
    uint32_t locks, st;
    uint32_t r = 0;
    volatile uint32_t *sd = (volatile uint32_t *)SD_A;

    while (REG_DMA2_STAT & DMA2_STAT_BUSY) { }   /* sécurité */

    /* motif LCG en SDRAM source (4096 octets = 1024 mots) */
    at_lcg_state = 0xDEADBEEFu;
    for (uint32_t i = 0; i < 1024u; i++) sd[i] = at_lcg();

    /* op 0 : SD -> SD */
    st = dma_run_log(DMA2_OP_SD_SD, SD_A, SD_B, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x00000000u | 1u;
    if ((locks & (DMA2_LOCK_SDRAM | DMA2_LOCK_DMA_BUSY)) !=
        (DMA2_LOCK_SDRAM | DMA2_LOCK_DMA_BUSY)) return 0x10000000u | (locks & 0xFFFFu);
    if (REG_DMA2_PROG != TEST_LEN) return 0x20000000u | REG_DMA2_PROG;
    r = cmp_words(SD_A, SD_B, 1024u); if (r) return 0x30000000u | (r & 0xFFFFFFu);
    dump_uart_bram_sdram(SD_B, 64u);          /* valide la chaîne SD->SD->BRAM->UART */

    /* op 1 : SD -> SD RGB565 -> RGB8 (src = 2048 px RGB565, len 4096 o) */
    at_lcg_state = 0x11111111u;
    for (uint32_t i = 0; i < 2048u; i++)
        ((volatile uint16_t *)SD_C)[i] = (uint16_t)at_lcg();
    st = dma_run_log(DMA2_OP_SD_SD_RGB8, SD_C, SD_D, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x40000000u | 1u;
    {
        const volatile uint16_t *src = (const volatile uint16_t *)SD_C;
        const volatile uint8_t *dst = (const volatile uint8_t *)SD_D;
        for (uint32_t i = 0; i < 2048u; i++)
            if (dst[i] != sw_rgb565_to_rgb8(src[i]))
                return 0x50000000u | i;
    }

    /* op 2 : SD -> SD RGB565 -> gris8 */
    st = dma_run_log(DMA2_OP_SD_SD_GRAY, SD_C, SD_E, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x60000000u | 1u;
    {
        const volatile uint16_t *src = (const volatile uint16_t *)SD_C;
        const volatile uint8_t *dst = (const volatile uint8_t *)SD_E;
        for (uint32_t i = 0; i < 2048u; i++)
            if (dst[i] != sw_rgb565_to_gray(src[i]))
                return 0x70000000u | i;
    }

    /* op 3 : SD -> SRAM (bloc 4) — locks SDRAM+SRAM attendus */
    st = dma_run_log(DMA2_OP_SD_SRAM, SD_A, FB4, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x80000000u | 1u;
    if ((locks & (DMA2_LOCK_SDRAM | DMA2_LOCK_SRAM | DMA2_LOCK_DMA_BUSY)) !=
        (DMA2_LOCK_SDRAM | DMA2_LOCK_SRAM | DMA2_LOCK_DMA_BUSY))
        return 0x90000000u | (locks & 0xFFFFu);
    r = cmp_words(SD_A, FB4, 1024u); if (r) return 0xA0000000u | (r & 0xFFFFFFu);

    /* op 4 : SRAM -> SD */
    st = dma_run_log(DMA2_OP_SRAM_SD, FB4, SD_F, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0xB0000000u | 1u;
    r = cmp_words(FB4, SD_F, 1024u); if (r) return 0xC0000000u | (r & 0xFFFFFFu);

    /* op 5 : SD -> BRAM0 */
    st = dma_run_log(DMA2_OP_SD_BRAM, SD_A, BRAM0_BASE, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0xD0000000u | 1u;
    if ((locks & (DMA2_LOCK_SDRAM | DMA2_LOCK_BRAM | DMA2_LOCK_DMA_BUSY)) !=
        (DMA2_LOCK_SDRAM | DMA2_LOCK_BRAM | DMA2_LOCK_DMA_BUSY))
        return 0xE0000000u | (locks & 0xFFFFu);
    r = cmp_words(SD_A, BRAM0_BASE, 1024u); if (r) return 0xF0000000u | (r & 0xFFFFFFu);

    /* op 6 : BRAM0 -> SD */
    st = dma_run_log(DMA2_OP_BRAM_SD, BRAM0_BASE, SD_G, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x01000000u | 2u;
    r = cmp_words(BRAM0_BASE, SD_G, 1024u); if (r) return 0x02000000u | (r & 0xFFFFFFu);
    dump_uart_bram(BRAM0_BASE, 64u);            /* dump direct BRAM sur UART */

    /* op 7 : BRAM0 -> SRAM (bloc 4, 2e zone) */
    st = dma_run_log(DMA2_OP_BRAM_SRAM, BRAM0_BASE, FB4 + 0x1000u, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x03000000u | 2u;
    r = cmp_words(BRAM0_BASE, FB4 + 0x1000u, 1024u);
    if (r) return 0x04000000u | (r & 0xFFFFFFu);

    /* op 8 : SRAM -> BRAM1 */
    st = dma_run_log(DMA2_OP_SRAM_BRAM, FB4 + 0x1000u, BRAM1_BASE, TEST_LEN, &locks);
    if (!(st & DMA2_STAT_DONE) || (st & DMA2_STAT_ERROR)) return 0x05000000u | 2u;
    if ((locks & (DMA2_LOCK_SRAM | DMA2_LOCK_BRAM | DMA2_LOCK_DMA_BUSY)) !=
        (DMA2_LOCK_SRAM | DMA2_LOCK_BRAM | DMA2_LOCK_DMA_BUSY))
        return 0x06000000u | (locks & 0xFFFFu);
    r = cmp_words(FB4 + 0x1000u, BRAM1_BASE, 1024u);
    if (r) return 0x07000000u | (r & 0xFFFFFFu);

    return 0;
}

/* ============================================================================
 *  T5 : VGA 8 bpp — motifs dans les 3 blocs, 5 vmodes, lock SRAM
 * ==========================================================================*/
static uint32_t test_vga8bpp(void) {
    /* 1) écriture des motifs (VGA lock -> écran noir pendant l'écriture) */
    REG_VGA_CTRL = 0x100u;

    /* bloc 1 : bandes verticales 160 px : rouge | vert | bleu | blanc */
    {
        volatile uint32_t *p = (volatile uint32_t *)FB1;
        static const uint32_t band[4] = { C_RED, C_GREEN, C_BLUE, C_WHITE };
        for (int y = 0; y < 480; y++)
            for (int wc = 0; wc < 160; wc++) {
                uint32_t c = band[wc / 40];
                at_poke32(p + (uint32_t)y * 160u + (uint32_t)wc,
                          c | (c << 8) | (c << 16) | (c << 24));
            }
    }
    /* bloc 2 : dégradé de gris horizontal (gris = y*255/479) */
    {
        volatile uint32_t *p = (volatile uint32_t *)FB2;
        for (int y = 0; y < 480; y++) {
            uint32_t g = (uint32_t)y * 255u / 479u;
            uint32_t w = g | (g << 8) | (g << 16) | (g << 24);
            for (int wc = 0; wc < 160; wc++)
                at_poke32(p + (uint32_t)y * 160u + (uint32_t)wc, w);
        }
    }
    /* bloc 3 : transparent (0xDB) sauf rectangle jaune x100..299 y100..199 */
    {
        volatile uint32_t *p = (volatile uint32_t *)FB3;
        for (uint32_t i = 0; i < 76800u; i++) at_poke32(p + i, 0xDBDBDBDBu);
        for (int y = 100; y < 200; y++)
            for (int wc = 25; wc < 75; wc++)
                at_poke32(p + (uint32_t)y * 160u + (uint32_t)wc, 0xFCFCFCFCu);
    }

    /* 2) vérification par relecture SRAM */
    {
        volatile uint32_t *b1 = (volatile uint32_t *)FB1;
        volatile uint32_t *b2 = (volatile uint32_t *)FB2;
        volatile uint32_t *b3 = (volatile uint32_t *)FB3;
        if (b1[0]        != 0xE0E0E0E0u) return 0xB10000u;   /* x=0   rouge   */
        if (b1[40]       != 0x1C1C1C1Cu) return 0xB10001u;   /* x=160 vert    */
        if (b1[80]       != 0x03030303u) return 0xB10002u;   /* x=320 bleu    */
        if (b1[120]      != 0xFFFFFFFFu) return 0xB10003u;   /* x=480 blanc   */
        if (b2[0]        != 0x00000000u) return 0xB20000u;   /* y=0   noir    */
        if (b2[479u*160u] != 0xFFFFFFFFu) return 0xB20001u;/* y=479 blanc   */
        if (b3[0]        != 0xDBDBDBDBu) return 0xB30000u;   /* transparent   */
        if (b3[150u*160u+30u] != 0xFCFCFCFCu) return 0xB30001u; /* rectangle */
        if (b3[150u*160u+10u] != 0xDBDBDBDBu) return 0xB30002u;
    }

    /* 3) lock VGA -> LOCKS bit1 vu par le DMA (sram verrouillée) */
    if ((REG_DMA2_LOCKS & DMA2_LOCK_SRAM) == 0) return 0xC0000001u;
    at_delay_ms(300);                        /* écran noir visible */
    REG_VGA_CTRL = 0x000u;
    if (REG_DMA2_LOCKS & DMA2_LOCK_SRAM) return 0xC0000002u;

    /* 4) les 5 vmodes, 400 ms chacun (vérification visuelle) */
    {
        static const uint8_t modes[5] = { 1, 2, 4, 5, 6 };
        for (int m = 0; m < 5; m++) {
            REG_VGA_CTRL = modes[m];
            if (REG_VGA_CTRL != modes[m]) return 0xD0000000u | (uint32_t)modes[m];
            at_delay_ms(400);
        }
    }
    /* 5) lock -> noir, puis retour bloc 1 */
    REG_VGA_CTRL = 0x101u;
    at_delay_ms(500);
    REG_VGA_CTRL = 0x001u;
    at_delay_ms(200);
    return 0;
}

/* ============================================================================
 *  T6 : Analyseur logique — acquisition + rendu VGA 8 bpp + vérification pixels
 * ==========================================================================*/
static const uint32_t la_col[4] = { C_BLUE, C_RED, C_GREEN, C_BLACK };

static uint32_t test_la(void) {
    /* signaux caméra vivants (compteur PIXLCLK...) mais moteur SDRAM désarmé */
    REG_CAM_ENG_CTRL = 0x10u;
    REG_CAM_CTRL = 1u;

    /* acquisition libre (trigger 31) */
    LA_TRIG = 31u;
    LA_CTRL = 1u;
    {
        uint32_t i;
        for (i = 0; i < 8000000u; i++)
            if (LA_STAT & 4u) break;
        if (!(LA_STAT & 4u)) return 0xE0000001u;      /* pas de done */
    }
    uint32_t count = LA_COUNT;
    if (count != LA_DEPTH) return 0xE0000000u | count;

    /* stabilité de la lecture */
    LA_IDX = 100u;
    uint32_t d1 = LA_DATA & 0xFFFFu;
    uint32_t d2 = LA_DATA & 0xFFFFu;
    if (d1 != d2) return 0xE1000000u | d1;

    /* diversité : les signaux doivent bouger (caméra démarrée) */
    {
        uint32_t first = 0xFFFFFFFFu, diff = 0;
        for (uint32_t i = 0; i < 256u; i++) {
            LA_IDX = i;
            uint32_t s = LA_DATA & 0xFFFFu;
            if (first == 0xFFFFFFFFu) first = s;
            else if (s != first) diff = 1;
        }
        if (!diff) return 0xE2000000u | first;
    }

    /* ---- rendu dans le bloc 1 (vmode 1), comme la_demo ---- */
    REG_VGA_CTRL = 1u;
    for (int l = 0; l < 3; l++) {
        volatile uint32_t *p = FBW + (uint32_t)l * 160u;
        for (int i = 0; i < 160; i++) at_poke32(p + i, 0);
    }
    /* zone chronogramme y=80..335 en blanc */
    {
        volatile uint32_t *p = (volatile uint32_t *)(FB1 + 0xC800u); /* y=80 */
        for (uint32_t i = 0; i < 40960u; i++) at_poke32(p + i, 0xFFFFFFFFu);
    }
    /* séparateurs noirs y = 95,111,...,319 */
    for (uint32_t y = 95; y < 320; y += 16) {
        volatile uint32_t *l = FBW + y * 160u;
        for (uint32_t i = 0; i < 160u; i++) at_poke32(l + i, 0);
    }
    at_line(0, "LA", C_GREEN);
    {
        char buf[24]; char *p = buf;
        const char *s = "N=";
        while (*s) *p++ = *s++;
        p = at_puthex8(p, count); *p = 0;
        at_line(1, buf, C_WHITE);
        s = "S="; p = buf;
        while (*s) *p++ = *s++;
        p = at_puthex8(p, LA_STAT); *p = 0;
        at_line(2, buf, C_WHITE);
    }
    /* bordure */
    for (int x = 0; x < 640; x++) {
        at_plot(x, 78, C_WHITE); at_plot(x, 336, C_WHITE);
    }
    for (int y = 78; y < 337; y++) {
        at_plot(0, y, C_WHITE); at_plot(639, y, C_WHITE);
    }
    /* trace : x = 8..631 -> i = (x-8)*1024/624 */
    {
        uint32_t prev = 0;
        for (int x = 8; x < 632; x++) {
            uint32_t i = (uint32_t)((x - 8) * LA_DEPTH) / 624u;
            LA_IDX = i;
            uint32_t samp = LA_DATA & 0xFFFFu;
            for (int b = 0; b < 16; b++) {
                uint32_t color = la_col[b & 3];
                int bit = (samp >> b) & 1;
                int ybase = 80 + b * 16;
                at_plot(x, ybase + (bit ? 2 : 10), (uint8_t)color);
                if (bit != ((int)(prev >> b) & 1))
                    for (int yy = ybase + 2; yy <= ybase + 10; yy++)
                        at_plot(x, yy, (uint8_t)color);
            }
            prev = samp;
        }
    }
    /* étiquettes de voies 0-F en début/fin de bande */
    {
        char c[2] = { 0, 0 };
        for (int b = 0; b < 16; b++) {
            c[0] = (char)(b < 10 ? '0' + b : 'A' + b - 10);
            int y = 80 + b * 16 + 4;
            at_text(0, y, c, C_BLACK);
            at_text(632, y, c, C_BLACK);
        }
    }

    /* ---- vérification du rendu par relecture SRAM ---- */
    if (at_getpixel(0, 78)   != C_WHITE) return 0xF0000001u;  /* bordure haut */
    if (at_getpixel(639, 78) != C_WHITE) return 0xF0000002u;
    if (at_getpixel(0, 336)  != C_WHITE) return 0xF0000003u;  /* bordure bas  */
    if (at_getpixel(320, 336)!= C_WHITE) return 0xF0000004u;
    if (at_getpixel(320, 95) != C_BLACK) return 0xF0000005u;  /* séparateur  */
    if (at_getpixel(320, 111)!= C_BLACK) return 0xF0000006u;
    if (at_getpixel(320, 88) != C_WHITE) return 0xF0000007u;  /* fond bande 0 */
    if (at_getpixel(320, 108)!= C_WHITE) return 0xF0000008u;  /* fond bande 1 */
    {   /* glyphe "LA" en (0,0) : au moins un pixel vert dans les 8x16 px */
        int found = 0;
        for (int y = 0; y < 8 && !found; y++)
            for (int x = 0; x < 16 && !found; x++)
                if (at_getpixel(x, y) == C_GREEN) found = 1;
        if (!found) return 0xF0000009u;
    }
    {   /* au moins un pixel coloré (trace) dans la zone chronogramme */
        int found = 0;
        for (int y = 80; y < 336 && !found; y++)
            for (int x = 8; x < 632 && !found; x++) {
                uint8_t px = at_getpixel(x, y);
                if (px != C_WHITE && px != C_BLACK) found = 1;
            }
        if (!found) return 0xF000000Au;
    }
    return 0;
}

/* ============================================================================
 *  T7 : HMI (HEX/LEDR/LEDG readback), timers, PS/2 idle, KEY/SW
 * ==========================================================================*/
static uint32_t test_hmi(void) {
    REG_LEDR = 0x3FFFFu;
    if ((REG_LEDR & 0x3FFFFu) != 0x3FFFFu) return 0xA0000001u;
    REG_LEDG = 0x0FFu;
    if ((REG_LEDG & 0x1FFu) != 0x0FFu) return 0xA0000002u;
    REG_HEX = 0x12345678u;
    if (REG_HEX != 0x12345678u) return 0xA0000003u;
    REG_HEX = 7u;

    /* timers : free-run, la valeur doit avancer */
    {
        uint32_t t0 = REG_TIMER_VALUE(0);
        at_delay_ms(2);
        uint32_t t1 = REG_TIMER_VALUE(0);
        if (t1 == t0) return 0xA0000004u;
    }
    /* PS/2 : au repos, CLK et DAT sont à 1 (pull-up, open-drain) sur les 2 canaux */
    if (((REG_PS2_STATUS(PS2_CH_KB) >> 4) & 3u) != 3u) return 0xA0000005u;
    if (((REG_PS2_STATUS(PS2_CH_MS) >> 4) & 3u) != 3u) return 0xA0000006u;
    /* KEY / SW / IRQ raw lisibles */
    (void)REG_KEY; (void)REG_SW; (void)REG_IRQ_RAW;
    return 0;
}

/* ============================================================================
 *  Séquence caméra post-autotest :
 *   1. capture image -> DMA op1 (RGB565->RGB8) -> DMA op3 -> bloc 1 SRAM, VGA vmode 1
 *   2. attend 2 s, nouvelle capture -> op2 (gris8) -> op3 -> bloc 2, VGA vmode 2
 *   3. textes dans le bloc 3 (fond 0xDB), VGA vmode 6 (blocs 2+3)
 * ==========================================================================*/
#define CAM_D5M_CTRL  (*(volatile uint32_t *)0x20000700u)
#define CAM_I2C_CTRL  (*(volatile uint32_t *)0x20000740u)
#define CAM_I2C_STAT  (*(volatile uint32_t *)0x2000074Cu)
#define ENG_CTRL      (*(volatile uint32_t *)0x20000820u)
#define ENG_STAT      (*(volatile uint32_t *)0x20000824u)
#define ENG_W         (*(volatile uint32_t *)0x20000828u)
#define ENG_H         (*(volatile uint32_t *)0x2000082Cu)
#define ENG_BUF0      (*(volatile uint32_t *)0x20000830u)
#define ENG_BUF1      (*(volatile uint32_t *)0x20000834u)
#define ENG_PIXCNT    (*(volatile uint32_t *)0x2000083Cu)

#define CAM_BUF   0x10000000u   /* buffer capture RGB565 en SDRAM */
#define SCRATCH   0x10900000u   /* zone SDRAM image convertie 8 bpp */
#define IMG_565   614400u       /* 640*480*2 octets source */
#define IMG_BYTES 307200u       /* 640*480 octets 8 bpp */

/* une capture single-shot ; retourne le nb de pixels écrits, 0 si timeout */
static uint32_t cam_capture_once(void) {
    ENG_CTRL = 0x10u;                          /* start|single, sans trig */
    ENG_CTRL = 0x13u;                          /* + sw_trig -> capture */
    for (volatile uint32_t i = 250000000u; i; i--) {
        if (ENG_STAT & 4u) {                   /* bit2 = done */
            ENG_CTRL = 0x10u;                   /* desarme le trig (evite re-capture) */
            while (ENG_STAT & 2u) { }           /* attendre fin busy */
            return ENG_PIXCNT;
        }
    }
    ENG_CTRL = 0x10u;
    return 0;
}

static void at_camera_demo(void) {
    uint32_t locks;
    at_uart_puts("AT CAM START\n");

    /* init SCCB (OV5640) + demarrage d5m_controller */
    CAM_I2C_CTRL = 1u;
    for (volatile uint32_t i = 7000000u; i; i--)
        if (CAM_I2C_STAT & 2u) break;
    CAM_D5M_CTRL = 1u;

    /* moteur capture : 640x480, double buffer SDRAM */
    ENG_W    = 640u;
    ENG_H    = 480u;
    ENG_BUF0 = CAM_BUF;
    ENG_BUF1 = CAM_BUF + IMG_565;
    ENG_CTRL = 0x10u;
    at_delay_ms(100);

    /* --- image 1 -> bloc 1 (couleur RGB8) --- */
    uint32_t pix = cam_capture_once();
    at_uart_puts("AT CAM CAP1 PIX="); at_uart_dec(pix); at_uart_puts("\n");
    dma_run(DMA2_OP_SD_SD_RGB8, CAM_BUF, SCRATCH, IMG_565, &locks);  /* RGB565->RGB8 */
    dma_run(DMA2_OP_SD_SRAM, SCRATCH, FB1, IMG_BYTES, &locks);       /* -> bloc 1 */
    REG_VGA_CTRL = 1u;                          /* vmode 1 = bloc 1 seul */
    at_uart_puts("AT CAM SHOW BLK1\n");
    at_delay_ms(2000);
    /* dump de l'image couleur (SRAM bloc 1 -> BRAM par DMA op8 -> UART) */
    at_uart_puts("AT CAM DUMP BLK1\n");
    dump_uart_bram_sram(FB1, IMG_BYTES);

    /* --- image 2 -> bloc 2 (gris 8 bits) --- */
    pix = cam_capture_once();
    at_uart_puts("AT CAM CAP2 PIX="); at_uart_dec(pix); at_uart_puts("\n");
    dma_run(DMA2_OP_SD_SD_GRAY, CAM_BUF, SCRATCH, IMG_565, &locks);   /* RGB565->gris8 */
    dma_run(DMA2_OP_SD_SRAM, SCRATCH, FB2, IMG_BYTES, &locks);       /* -> bloc 2 */
    REG_VGA_CTRL = 2u;                          /* vmode 2 = bloc 2 seul (gris) */
    at_uart_puts("AT CAM SHOW BLK2\n");
    at_delay_ms(2000);
    /* dump de l'image grise (SRAM bloc 2 -> BRAM par DMA op8 -> UART) */
    at_uart_puts("AT CAM DUMP BLK2\n");
    dump_uart_bram_sram(FB2, IMG_BYTES);

    /* --- textes dans le bloc 3 (overlay), puis affichage blocs 2+3 --- */
    at_clear(FB3, TRANSP);                      /* 0xDB = clé de transparence */
    at_text_b(FB3, 8, 8,  "DE2-115 CAMERA", C_WHITE);
    at_text_b(FB3, 8, 24, "640x480 GRAY 8BPP", C_YEL);
    at_text_b(FB3, 8, 40, "BLOC2 + BLOC3", C_CYAN);
    at_text_b(FB3, 8, 56, "AUTOTEST DONE", C_GREEN);
    REG_VGA_CTRL = 6u;                          /* vmode 6 = bloc 2 + bloc 3 */
    at_uart_puts("AT CAM SHOW BLK2+3\n");
    at_uart_puts("AT CAM END\n");
}

/* ============================================================================
 *  Suite complète
 * ==========================================================================*/
typedef uint32_t (*at_fn_t)(void);
static const at_fn_t at_fns[AT_NTESTS] = {
    test_bram32k, test_sram1m, test_sdram1m, test_bram_blocks,
    test_dma9, test_vga8bpp, test_la, test_hmi
};

void autotest_run_ex(int wait_key) {
    at_pass = 0; at_fail = 0;
    for (int i = 0; i < AT_NTESTS; i++) { at_ok[i] = 0; at_detail[i] = 0; }

    REG_LEDG = 0;
    REG_LEDR = 0;
    REG_VGA_CTRL = 0x100u;          /* lock SRAM -> VGA noir pendant les tests mémoire */
    REG_CAM_ENG_CTRL = 0x10u;       /* moteur caméra désarmé */
    at_clear(FB1, C_BLACK);

    at_uart_puts("AT START\n");

    for (int i = 0; i < AT_NTESTS; i++) {
        at_begin(i);
        uint32_t err = at_fns[i]();
        at_end(i, err);
        if (i == 3) REG_VGA_CTRL = 0x001u;   /* déverrouille pour les tests VGA/LA */
    }

    /* résumé final : HEX0=F, HEX1=pass, HEX2-3=fail ; rapport redessiné (bloc 1) */
    REG_HEX = (at_fail << 16) | (at_pass << 8) | 0xFu;
    REG_LEDR = at_fail;
    REG_LEDG = (uint8_t)at_pass;
    REG_VGA_CTRL = 0x001u;           /* bloc 1 : rapport (haut) + chronogramme LA (bas) */
    at_draw_report();

    at_uart_puts("AT END PASS="); at_uart_dec(at_pass);
    at_uart_puts(" FAIL="); at_uart_dec(at_fail);
    at_uart_puts(" PASSMASK="); at_uart_hex8(at_pass);
    at_uart_puts(" FAILMASK="); at_uart_hex8(at_fail);
    at_uart_puts("\n");
    at_uart_puts("AT STAT HEX="); at_uart_hex8(REG_HEX);
    at_uart_puts(" LEDR="); at_uart_hex8(REG_LEDR);
    at_uart_puts(" LEDG="); at_uart_hex8(REG_LEDG & 0x1FFu);
    at_uart_puts("\n");

    /* séquence caméra : image couleur bloc 1, image grise bloc 2, textes bloc 3 */
    at_camera_demo();

    /* attend KEY[0] pour rendre la main au boot normal (sauf si piloté par UART) */
    if (wait_key) {
        while (REG_KEY & 1u) { }
        while ((REG_KEY & 1u) == 0) { }
    }
}

void autotest_run(void) {
    autotest_run_ex(1);
}

void autotest_cam(void) {
    at_camera_demo();
}

/* ============================================================================
 *  Dump de l'analyseur logique sur l'UART (commande 'L' au prompt PROG?)
 *  Protocole : "DUMP LA <count-hex8> <size-hex8>\n" + lignes hex (16 o/ligne,
 *  échantillons 16 bits en little endian) + "DUMP END SUM=<hex8>\n"
 * ==========================================================================*/
static void la_dump(int free_run) {
    if (free_run) LA_TRIG = 31u;      /* acquisition libre ; sinon trigger compilé (LA_TRIG_BIT) */
    LA_CTRL = 1u;
    for (volatile uint32_t i = 8000000u; i; i--)
        if (LA_STAT & 4u) break;
    uint32_t count = LA_COUNT;
    if (!(LA_STAT & 4u)) count = 0;

    at_uart_puts("AT LA DONE COUNT=");
    at_uart_hex8(count);
    at_uart_puts("\n");

    /* dump des échantillons : 4 chiffres hex par échantillon (16 bits),
     * 8 échantillons/ligne = 32 car. = 16 octets/ligne comme les autres DUMP */
    at_uart_puts("DUMP LA ");
    at_uart_hex8(count);
    at_uart_putc(' ');
    at_uart_hex8(LA_DEPTH * 2u);
    at_uart_putc('\n');
    uint32_t sum = 0;
    for (uint32_t i = 0; i < LA_DEPTH; i++) {
        LA_IDX = i;
        uint32_t s = LA_DATA & 0xFFFFu;
        sum += (uint8_t)(s & 0xFFu) + (uint8_t)(s >> 8);
        for (int k = 3; k >= 0; k--) {
            uint32_t d = (s >> (k * 4)) & 0xFu;
            at_uart_putc((uint8_t)(d < 10 ? '0' + d : 'A' + d - 10));
        }
        if ((i & 7u) == 7u) at_uart_putc('\n');
    }
    if ((LA_DEPTH & 7u) != 0u) at_uart_putc('\n');
    at_uart_puts("DUMP END SUM=");
    at_uart_hex8(sum);
    at_uart_puts("\n");
}

void autotest_la_dump(void) {
    la_dump(1);                        /* acquisition libre */
}

void autotest_la_dump_trig(void) {
    la_dump(0);                        /* trigger compilé LA_TRIG_BIT (ex: start bit RX en mode UART) */
}
