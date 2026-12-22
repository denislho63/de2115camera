/* ============================================================================
 *  bootloader.c — Bootloader RISC-V DE2-115 (écrit en C, remplace bootloader.S)
 *
 *  Séquence de boot (identique à l'ancienne version ASM) :
 *    1. "RiscV\n" sur UART sys 460800, tests mémoire, affichage VGA 8 bpp
 *    2. SD card (SW[0]=1) : 2 Mo SD → SDRAM, marqueur 32 octets
 *    3. sinon UART : "PROG?\n", si '#' → marqueur + 64 Ko → SDRAM (timeout 2 s)
 *    4. sinon flash : marqueur @ 0x6000_0000, 64 Ko → SDRAM
 *    5. saut vers 0x1000_0000
 *  Auto-test caméra (SW[2]=1 ou KEY[1]) et analyseur logique (SW[3]=1 ou KEY[2]).
 *  Frame buffer VGA 8 bpp @ 0x5000_0000 (voir VGA_CTRL 0x2000_0080 côté HW).
 * ==========================================================================*/
#include <stdint.h>
#include "autotest.h"

#define REG32(a)   (*(volatile uint32_t *)(a))

/* ---- Memory map ---- */
#define HEX_BASE     0x20000000u
#define REG_HEX      REG32(0x20000000u)
#define REG_KEY      REG32(0x2000000Cu)
#define REG_SW       REG32(0x20000010u)
#define UART_DATA    REG32(0x20000300u)
#define UART_STAT    REG32(0x20000304u)   /* bit0=rx_valid, bit1=tx_busy */
#define SD_CTRL      REG32(0x20000200u)
#define SD_STAT      REG32(0x20000204u)   /* bit0=busy, bit2=error */
#define SD_ADDR      REG32(0x20000208u)
#define SD_LEN       REG32(0x20000210u)
#define SD_DST       REG32(0x20000214u)
#define VGA_CTRL     REG32(0x20000080u)
#define SDRAM_BASE   0x10000000u
#define FLASH_BASE   0x60000000u
#define SRAM_BASE    0x50000000u
#define VGA_FB       0x50000000u

/* ---- Caméra D5M ---- */
#define CAM_I2C_CTRL   REG32(0x20000740u)
#define CAM_I2C_STAT   REG32(0x2000074Cu)
#define CAM_CTRL       REG32(0x20000700u)
#define CAM_WIDTH_R    REG32(0x20000708u)
#define CAM_HEIGHT_R   REG32(0x2000070Cu)
#define CAM_PIXCNT     REG32(0x20000720u)
#define CAM_PIX1ST     REG32(0x20000724u)
/* ---- Moteur capture caméra (cam_capture_engine) ---- */
#define CAM_ENG_CTRL    REG32(0x20000820u)
#define CAM_ENG_STATUS  REG32(0x20000824u)
#define CAM_ENG_WIDTH   REG32(0x20000828u)
#define CAM_ENG_HEIGHT  REG32(0x2000082Cu)
#define CAM_ENG_BUF0    REG32(0x20000830u)
#define CAM_ENG_BUF1    REG32(0x20000834u)
#define CAM_ENG_TIMER   REG32(0x20000838u)
#define CAM_ENG_FCNT    REG32(0x2000083Cu)

/* ---- Analyseur logique ---- */
#define LA_CTRL   REG32(0x20000900u)
#define LA_STAT   REG32(0x20000904u)   /* bit2=done */
#define LA_COUNT  REG32(0x20000908u)
#define LA_TRIG   REG32(0x2000090Cu)
#define LA_IDX    REG32(0x20000910u)
#define LA_DATA   REG32(0x20000914u)
#define LA_DEPTH  1024

#define LOAD_SIZE_SD   0x00200000u   /* 2 Mo depuis SD */
#define LOAD_SECTORS   4096
#define LOAD_SIZE_UART 0x00010000u   /* 64 Ko depuis UART */
#define MARKER_LEN     32

#define CAM_W 640
#define CAM_H 480
#define NOISE_THR 128

static const char marker[MARKER_LEN + 2] = "###RISCV_STARTUP_BOOT_ENTRY###=>";

/* memcpy/memset (gcc peut en émettre même en -nostdlib) */
void *memcpy(void *d, const void *s, unsigned int n) {
    uint8_t *dd = (uint8_t *)d; const uint8_t *ss = (const uint8_t *)s;
    while (n--) *dd++ = *ss++;
    return d;
}
void *memset(void *d, int c, unsigned int n) {
    uint8_t *dd = (uint8_t *)d;
    while (n--) *dd++ = (uint8_t)c;
    return d;
}

/* ============================================================================
 *  Divers
 * ==========================================================================*/
static void delay_1s(void) {
    /* ~4,17M itérations × 12 cycles ≈ 1 s à 50 MHz (bus_arbiter 4 cycles/instr) */
    for (volatile uint32_t i = 4166667u; i != 0; i--) { }
}

static void hex_show(uint32_t v) {   /* HEX0 = bits[7:0] de REG_HEX */
    REG_HEX = v;
}

/* ============================================================================
 *  UART système 460800
 * ==========================================================================*/
static void uart_putc(uint8_t c) {
    while (UART_STAT & 2u) { }        /* attendre !tx_busy */
    UART_DATA = c;
}
static void uart_puts(const char *s) {
    while (*s) uart_putc((uint8_t)*s++);
}
static void uart_puthex8(uint32_t v) {
    static const char h[] = "0123456789ABCDEF";
    for (int i = 28; i >= 0; i -= 4) uart_putc((uint8_t)h[(v >> (uint32_t)i) & 0xFu]);
}
static uint8_t uart_getc(void) {
    while (!(UART_STAT & 1u)) { }     /* attendre rx_valid */
    return (uint8_t)(UART_DATA & 0xFFu);
}
static uint8_t uart_getc_timeout(void) {   /* ~2 s */
    for (volatile uint32_t i = 8333334u; i != 0; i--) {
        if (UART_STAT & 1u) return (uint8_t)(UART_DATA & 0xFFu);
    }
    return 0;
}

/* ============================================================================
 *  VGA 8 bpp — frame buffer SRAM 640x480, 1 octet/pixel, 4 pixels/mot 32 bits
 * ==========================================================================*/
static volatile uint32_t *const FBW = (volatile uint32_t *)VGA_FB;

/* LUT masques 4 pixels : octet 0 (pixel x) = bit 3 du nibble, octet 3 (x+3) = bit 0 */
static const uint32_t mask4[16] = {
    0x00000000u, 0xFF000000u, 0x00FF0000u, 0xFFFF0000u,
    0x0000FF00u, 0xFF00FF00u, 0x00FFFF00u, 0xFFFFFF00u,
    0x000000FFu, 0xFF0000FFu, 0x00FF00FFu, 0xFFFF00FFu,
    0x0000FFFFu, 0xFF00FFFFu, 0x00FFFFFFu, 0xFFFFFFFFu
};

/* ---- Police 8x8 (identique à l'ancienne version ASM) ---- */
static const uint8_t font_0[8] = {0x3C,0x66,0x6E,0x76,0x66,0x66,0x3C,0x00};
static const uint8_t font_1[8] = {0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00};
static const uint8_t font_2[8] = {0x3C,0x66,0x06,0x0C,0x30,0x60,0x7E,0x00};
static const uint8_t font_3[8] = {0x3C,0x66,0x06,0x1C,0x06,0x66,0x3C,0x00};
static const uint8_t font_4[8] = {0x0C,0x1C,0x3C,0x6C,0x7E,0x0C,0x0C,0x00};
static const uint8_t font_5[8] = {0x7E,0x60,0x7C,0x06,0x06,0x66,0x3C,0x00};
static const uint8_t font_6[8] = {0x3C,0x66,0x60,0x7C,0x66,0x66,0x3C,0x00};
static const uint8_t font_7[8] = {0x7E,0x06,0x0C,0x18,0x30,0x30,0x30,0x00};
static const uint8_t font_8[8] = {0x3C,0x66,0x66,0x3C,0x66,0x66,0x3C,0x00};
static const uint8_t font_9[8] = {0x3C,0x66,0x66,0x3E,0x06,0x66,0x3C,0x00};
static const uint8_t font_A[8] = {0x3C,0x66,0x66,0x7E,0x66,0x66,0x66,0x00};
static const uint8_t font_B[8] = {0x7C,0x66,0x66,0x7C,0x66,0x66,0x7C,0x00};
static const uint8_t font_C[8] = {0x3C,0x66,0x60,0x60,0x60,0x66,0x3C,0x00};
static const uint8_t font_D[8] = {0x78,0x6C,0x66,0x66,0x66,0x6C,0x78,0x00};
static const uint8_t font_E[8] = {0x7E,0x60,0x60,0x78,0x60,0x60,0x7E,0x00};
static const uint8_t font_F[8] = {0x7E,0x60,0x60,0x78,0x60,0x60,0x60,0x00};
static const uint8_t font_sp[8] = {0,0,0,0,0,0,0,0};
static const uint8_t font_S[8] = {0x3C,0x66,0x60,0x3C,0x06,0x66,0x3C,0x00};
static const uint8_t font_t[8] = {0x18,0x3C,0x18,0x18,0x18,0x18,0x1C,0x00};
static const uint8_t font_a[8] = {0x00,0x3C,0x06,0x3E,0x66,0x66,0x3E,0x00};
static const uint8_t font_r[8] = {0x00,0x6C,0x76,0x60,0x60,0x60,0x60,0x00};
static const uint8_t font_i[8] = {0x18,0x00,0x38,0x18,0x18,0x18,0x3C,0x00};
static const uint8_t font_n[8] = {0x00,0x6C,0x76,0x66,0x66,0x66,0x00,0x00};
static const uint8_t font_g[8] = {0x00,0x3E,0x66,0x66,0x3E,0x06,0x3C,0x00};
static const uint8_t font_eq[8] = {0x00,0x00,0x00,0x7E,0x00,0x7E,0x00,0x00};
static const uint8_t font_T[8] = {0x7E,0x18,0x18,0x18,0x18,0x18,0x18,0x00};
static const uint8_t font_P[8] = {0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00};
static const uint8_t font_V[8] = {0x66,0x66,0x66,0x66,0x66,0x3C,0x18,0x00};
static const uint8_t font_K[8] = {0x66,0x6C,0x78,0x70,0x78,0x6C,0x66,0x00};
static const uint8_t font_L[8] = {0x60,0x60,0x60,0x60,0x60,0x60,0x7E,0x00};
static const uint8_t font_p[8] = {0x00,0x7C,0x66,0x66,0x7C,0x60,0x60,0x00};
/* indexation : 0-9 chiffres, 10-15 = A-F, 16 = espace, 17-23 = S,t,a,r,i,n,g,
   24 = '=', 25-30 = T,P,V,K,p,L */
static const uint8_t * const font_lut[31] = {
    font_0, font_1, font_2, font_3, font_4, font_5, font_6, font_7,
    font_8, font_9, font_A, font_B, font_C, font_D, font_E, font_F,
    font_sp,
    font_S, font_t, font_a, font_r, font_i, font_n, font_g,
    font_eq,
    font_T, font_P, font_V, font_K, font_p, font_L
};

static int ascii_to_font(char c) {
    if (c == '=') return 24;
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    switch (c) {
        case 'S': return 17; case 't': return 18; case 'a': return 19;
        case 'r': return 20; case 'i': return 21; case 'n': return 22;
        case 'g': return 23; case 'T': return 25; case 'P': return 26;
        case 'V': return 27; case 'K': return 28; case 'p': return 29;
        case 'L': return 30;
        default:  return 16;   /* espace */
    }
}

/* Pose 4 octets d'un coup, SANS read préalable (x multiple de 4).
 * Sert pour les polices (2 mots = 8 px) et les traits horizontaux alignés. */
static void vga_w4(volatile uint32_t *addr, uint32_t v) {
    *addr = v;
}

/* 1 pixel 8 bpp par RMW du mot 32 bits */
static void vga_plot(int x, int y, uint8_t color) {
    uint32_t off = (uint32_t)y * 640u + (uint32_t)x;
    volatile uint32_t *w = FBW + (off >> 2);
    uint32_t v = *w;
    int sh = (int)((off & 3u) * 8u);
    v = (v & ~(0xFFu << sh)) | ((uint32_t)color << sh);
    *w = v;
}

/* Caractère 8x8 RAPIDE : 2 écritures 32 bits par ligne, sans read.
 * col*8 est multiple de 8 donc aligné mot ; base = FBW + line*1280 + col*2. */
static void vga_putchar(int col, int line, char c, uint8_t fg) {
    const uint8_t *g = font_lut[ascii_to_font(c)];
    uint32_t fgw = fg;
    fgw |= fgw << 8;
    fgw |= fgw << 16;                       /* {fg,fg,fg,fg} */
    volatile uint32_t *p = FBW + (uint32_t)line * 1280u + (uint32_t)col * 2u;
    for (int r = 0; r < 8; r++) {
        uint8_t bits = g[r];
        vga_w4(p,     mask4[bits >> 4] & fgw);   /* pixels x..x+3 */
        vga_w4(p + 1, mask4[bits & 15] & fgw);   /* pixels x+4..x+7 */
        p += 160;                            /* ligne suivante : +640 octets */
    }
}

static void vga_puts(int col, int line, const char *s, uint8_t color) {
    while (*s) {
        vga_putchar(col++, line, *s++, color);
    }
}

static void vga_puthex8(int col, int line, uint32_t val, uint8_t color) {
    for (int i = 0; i < 8; i++) {
        uint32_t d = (val >> ((7 - i) * 4)) & 0xFu;
        vga_putchar(col + i, line, (char)(d < 10 ? '0' + d : 'A' + d - 10), color);
    }
}

static void vga_clear_screen(uint8_t color) {
    uint32_t w = color;
    w |= w << 8;
    w |= w << 16;                            /* {c,c,c,c} = 4 pixels */
    uart_puts("c");
    for (uint32_t i = 0; i < 76800u; i++) { /* 640*480/4 mots */
        vga_w4(FBW + i, w);
        if ((i & 0xFu) == 0xFu) REG_HEX = i;   /* heartbeat 7 segments seul (pas d'UART ici) */
    }
    uart_puts("C\n");
}

static void vga_clear_line(int line, uint8_t color) {
    for (int c = 0; c < 80; c++)
        vga_putchar(c, line, ' ', color);
}

/* "X=vvvvvvvv" à la colonne col, ligne line */
static void vga_tag_hex8c(int line, char tag, uint32_t val, int col) {
    char buf[11];
    buf[0] = tag;
    buf[1] = '=';
    for (int i = 0; i < 8; i++) {
        uint32_t d = (val >> ((7 - i) * 4)) & 0xFu;
        buf[2 + i] = (char)(d < 10 ? '0' + d : 'A' + d - 10);
    }
    buf[10] = 0;
    vga_puts(col, line, buf, 0xFF);         /* blanc */
}
static void vga_tag_hex8(int line, char tag, uint32_t val) {
    vga_tag_hex8c(line, tag, val, 0);
}

/* RGB565 → gris 8 bits (Y = 77R + 150G + 29B >> 8) */
static uint32_t rgb565_gray(uint32_t p565) {
    uint32_t r5 = (p565 >> 11) & 0x1F, g6 = (p565 >> 5) & 0x3F, b5 = p565 & 0x1F;
    uint32_t r8 = (r5 << 3) | (r5 >> 2);
    uint32_t g8 = (g6 << 2) | (g6 >> 4);
    uint32_t b8 = (b5 << 3) | (b5 >> 2);
    return (77u * r8 + 150u * g8 + 29u * b8) >> 8;
}

/* ============================================================================
 *  Tests mémoire
 * ==========================================================================*/
static int test_bram(void) {
    volatile uint32_t *p = (volatile uint32_t *)0x1000u;
    *p = 0xA5A5A5A5u;
    return (*p == 0xA5A5A5A5u) ? 0 : 1;
}
static int test_sram(void) {
    volatile uint32_t *p = (volatile uint32_t *)SRAM_BASE;
    *p = 0xA5A5A5A5u;
    for (volatile uint32_t i = 1000; i; i--) { }
    return ((*p & 0xFFFFu) == 0xA5A5u) ? 0 : 1;
}
static uint32_t test_sdram(void) {           /* retourne la valeur lue */
    volatile uint32_t *p = (volatile uint32_t *)SDRAM_BASE;
    *p = 0xA5A5A5A5u;
    for (volatile uint32_t i = 10000; i; i--) { }
    uint32_t v = *p;
    REG_HEX = v;                            /* debug HEX0-3 */
    return v;
}

/* ============================================================================
 *  SD card / flash / marqueur
 * ==========================================================================*/
static int sd_init(void) {
    SD_ADDR = 0;
    SD_CTRL = 1;
    for (volatile uint32_t i = 5000000u; i; i--) {
        if (!(SD_STAT & 1u)) {              /* !busy */
            if (SD_STAT & 4u) return 0;     /* error : pas de carte */
            return 1;
        }
    }
    return 0;
}
static void sd_read_sectors(uint32_t sect, uint32_t count, uint32_t dst) {
    for (uint32_t s = 0; s < count; s++) {
        SD_ADDR = sect + s;
        SD_LEN  = 512;
        SD_DST  = dst + s * 512u;
        SD_CTRL = 1;
        while (SD_STAT & 1u) { }
    }
}

/* cherche le marqueur (32 octets) entre start et end → adresse ou 0 */
static uint32_t find_marker(uint32_t start, uint32_t end, const char *mk) {
    for (uint32_t a = start; a <= end; a++) {
        const volatile uint8_t *p = (const volatile uint8_t *)a;
        int i;
        for (i = 0; i < MARKER_LEN; i++)
            if (p[i] != (uint8_t)mk[i]) break;
        if (i == MARKER_LEN) return a;
    }
    return 0;
}

static void memmove_fwd(uint32_t dst, uint32_t src, uint32_t len) {
    volatile uint32_t *d = (volatile uint32_t *)dst;
    const volatile uint32_t *s = (const volatile uint32_t *)src;
    for (uint32_t i = 0; i < len / 4u; i++) d[i] = s[i];
}

static void flash_to_sdram(uint32_t dst, uint32_t src_flash, uint32_t len) {
    memmove_fwd(dst, src_flash, len);
}

/* CRC32 (poly 0xEDB88320 réfléchi, init/xorout 0xFFFFFFFF) — identique à zlib.crc32 */
static uint32_t crc32_update(uint32_t crc, uint8_t b) {
    crc ^= b;
    for (int i = 0; i < 8; i++)
        crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
    return crc;
}

/* ============================================================================
 *  Saut vers l'application en SDRAM
 * ==========================================================================*/
static void find_and_jump(void) {
    uint32_t m = find_marker(SDRAM_BASE, SDRAM_BASE + LOAD_SIZE_SD - MARKER_LEN, marker);
    if (!m) for (;;) { }
    memmove_fwd(SDRAM_BASE, m + MARKER_LEN,
                LOAD_SIZE_SD - (m - SDRAM_BASE) - MARKER_LEN);
    uart_puts("Jump\n");
    hex_show(5);
    delay_1s();
    ((void (*)(void))SDRAM_BASE)();          /* SAUT ! */
    for (;;) { }
}

/* ============================================================================
 *  Auto-test caméra (SW[2]=1 ou KEY[1] au boot)
 * ==========================================================================*/
static void autotest_camera(void) {
    hex_show(0xC);
    uart_puts("CamTest\n");

    /* Init SCCB (config OV5640 via I2C) */
    CAM_I2C_CTRL = 1;
    for (volatile uint32_t i = 7000000u; i; i--) {
        if (CAM_I2C_STAT & 2u) break;       /* bit1 = done */
    }

    /* start_capture du d5m_controller + dimensions */
    CAM_CTRL = 1;
    CAM_WIDTH_R  = CAM_W;
    CAM_HEIGHT_R = CAM_H;

    /* Init moteur caméra */
    CAM_ENG_WIDTH  = CAM_W;
    CAM_ENG_HEIGHT = CAM_H;
    CAM_ENG_BUF0   = SDRAM_BASE;
    CAM_ENG_BUF1   = SDRAM_BASE + CAM_W * CAM_H * 2u;
    CAM_ENG_TIMER  = 0;
    CAM_ENG_CTRL   = 0x10;                  /* désarmé : pas de transfert caméra */

    delay_1s();
    vga_puts(0, 7, "CAM", 0xFF);
    hex_show(7);

    /* debug pix_count / first_pixel sur HEX */
    REG_HEX = (CAM_PIXCNT << 16) | (CAM_PIX1ST & 0xFFFFu);
    delay_1s();
    REG_HEX = (CAM_PIXCNT << 16) | (CAM_PIX1ST & 0xFFFFu);

    /* Pré-remplissage BUF0 (SDRAM, RGB565 16 bpp) UNE SEULE FOIS avec un motif connu */
    volatile uint32_t *fb = (volatile uint32_t *)SDRAM_BASE;
    for (uint32_t row = 0; row < CAM_H; row++) {
        for (uint32_t wcol = 0; wcol < CAM_W / 2u; wcol++) {
            uint32_t px;
            uint32_t d = (row + wcol) & 63u;
            if (d < 6)      px = 0x07E0;   /* diagonales vertes */
            else if ((row >= 80 && row < 93) || (row >= 200 && row < 231) ||
                     (row >= 400 && row < 445))
                             px = 0x001F;   /* bandes horizontales bleues */
            else if (((wcol >> 5) & 1u) == 0) px = 0xFFFF;  /* bandes verticales */
            else             px = 0xF800;   /* rouge */
            fb[row * (CAM_W / 2u) + wcol] = (px << 16) | px;
        }
    }

    for (;;) {
        /* sortie : SW[2]=0 ET KEY[1] relâchée */
        if ((REG_SW & 4u) && ((REG_KEY & 2u) == 0)) break;
        if (!(REG_SW & 4u) && (REG_KEY & 2u)) break;

        volatile uint32_t *s5 = (volatile uint32_t *)SDRAM_BASE;

        /* tags S= / F= tôt */
        vga_tag_hex8(1, 'S', CAM_ENG_STATUS);
        vga_tag_hex8(2, 'F', CAM_ENG_FCNT);
        hex_show(0xA);

        /* compte pixels gris > 128, sous-échantillonné 4x (120x160) */
        volatile uint32_t *t0 = s5;
        uint32_t count = 0;
        for (int cy = 0; cy < 120; cy++) {
            for (int cx = 0; cx < 160; cx++) {
                uint32_t mot = *t0;
                uint32_t gray = rgb565_gray(mot & 0xFFFFu);  /* pixel pair [15:0] */
                if (gray > NOISE_THR) count++;
                t0 += 4;                       /* 4 mots = 8 pixels */
            }
            t0 += 960;                         /* saute 3 lignes : 3*640 px = 3840 o = 960 mots */
        }
        hex_show(0xC);

        /* copie : motif direct en SRAM 8 bpp (pas de lecture SDRAM), lignes 72..479 */
        CAM_ENG_CTRL = 0x10;                   /* désarmé */
        hex_show(0xB);
        REG_HEX = SDRAM_BASE;
        volatile uint32_t *dst = FBW + 72u * 160u;   /* 72*640 octets = 72*160 mots */
        for (uint32_t ly = 0; ly < CAM_H - 72u; ly++) {
            uint32_t row = ly + 72u;
            for (uint32_t wcol = 0; wcol < 160u; wcol++) {
                uint32_t px;
                uint32_t d = (row + wcol) & 63u;
                if (d < 6)      px = 0x1C;    /* vert 8bpp */
                else if ((row >= 80 && row < 93) || (row >= 200 && row < 231) ||
                         (row >= 400 && row < 445))
                                 px = 0x03;    /* bleu */
                else if (((wcol >> 4) & 1u) == 0) px = 0xFF;  /* blanc */
                else             px = 0xE0;    /* rouge */
                uint32_t w = px;
                w |= w << 8; w |= w << 16;
                vga_w4(dst + wcol, w);
            }
            dst += 160u;
        }

        /* marqueur "St" ligne 7 + HEX = {fcnt[15:0], count[15:0]} */
        vga_puts(0, 7, "St", 0xE0);
        hex_show(8);
        REG_HEX = (CAM_ENG_FCNT << 16) | (count & 0xFFFFu);

        vga_tag_hex8(0, 'C', count);
        vga_tag_hex8(1, 'F', CAM_ENG_FCNT);

        /* colonne 12 : registres divers */
        vga_tag_hex8c(0, 'P', CAM_PIXCNT, 12);
        vga_tag_hex8c(1, 'p', CAM_PIX1ST, 12);
        vga_tag_hex8c(2, '1', *(volatile uint32_t *)(SDRAM_BASE + 4), 12);
        vga_tag_hex8c(3, '2', *(volatile uint32_t *)(SDRAM_BASE + 0x400), 12);
        vga_tag_hex8c(4, '3', *(volatile uint32_t *)(SDRAM_BASE + 0x8000), 12);
        vga_tag_hex8c(9, 'd', *(volatile uint32_t *)0x50016800u, 12);
        vga_tag_hex8c(10, 'e', *(volatile uint32_t *)0x50016C00u, 12);
        vga_tag_hex8c(11, 'f', *(volatile uint32_t *)0x10016800u, 12);
        vga_tag_hex8c(12, 'g', *(volatile uint32_t *)0x10016C00u, 12);
        vga_tag_hex8c(5, 'r', CAM_ENG_CTRL, 12);
        vga_tag_hex8c(6, 'i', CAM_I2C_STAT, 12);
        vga_tag_hex8c(7, 'E', CAM_I2C_CTRL, 12);
        /* colonne 24 */
        vga_tag_hex8c(0, '5', REG32(0x2000071Cu), 24);
        vga_tag_hex8c(1, '6', REG32(0x20000718u), 24);
        vga_tag_hex8c(2, '7', CAM_CTRL, 24);
        vga_tag_hex8c(3, '8', CAM_ENG_WIDTH, 24);
        vga_tag_hex8c(4, '9', CAM_ENG_BUF0, 24);
        vga_tag_hex8c(5, 'A', CAM_ENG_BUF1, 24);
        vga_tag_hex8c(6, 'B', REG32(0x20000734u), 24);
        vga_tag_hex8c(7, 'C', CAM_ENG_TIMER, 24);
        vga_tag_hex8c(8, 'b', REG32(0x20000744u), 24);
    }
    hex_show(0);
}

/* ============================================================================
 *  Analyseur logique 16 voies (SW[3]=1 ou KEY[2] au boot) — rendu VGA monocoup
 * ==========================================================================*/
static const uint32_t la_col[4] = { 0x03, 0xE0, 0x1C, 0x00 };  /* bleu, rouge, vert, noir */
static const char * const la_names[16] = {
    /* mode LA_UART_MODE : 0=TXD 1=RXD 2=rxd_sync2 3=tx_wr 4=rx_rd 5=tx_busy 6=rx_valid 7=rx_active 8..15=rx_shift */
    "Tx","Rx","S2","tW","rR","tB","rV","rA",
    "r0","r1","r2","r3","r4","r5","r6","r7"
};

/* numéro de voie 0-F en début/fin de bande, sans toucher au fond (RMW pixel) */
static void la_num_char(int x, int y, int idx, uint8_t color) {
    const uint8_t *g = font_lut[idx & 15];
    for (int dy = 0; dy < 8; dy++) {
        uint8_t bits = g[dy];
        for (int dx = 0; dx < 8; dx++) {
            if (bits & (0x80 >> dx))
                vga_plot(x + dx, y + dy, color);
        }
    }
}

static void la_demo(void) {
    hex_show(0xB);
    CAM_CTRL = 1;                 /* start_capture pour voir fb_valid */
    CAM_ENG_CTRL = 0x03;         /* mode continu pour voir sdram_req */

    for (;;) {                    /* la_loop */
        for (int l = 0; l < 3; l++) vga_clear_line(l, 0);

        /* zone chronogramme y=80..335 en blanc (8 bpp : 0x5000C800, 40960 mots) */
        volatile uint32_t *p = (volatile uint32_t *)0x5000C800u;
        for (uint32_t i = 0; i < 40960u; i++) vga_w4(p + i, 0xFFFFFFFFu);

        /* séparateurs noirs 1 px : y = 95,111,...,319 */
        for (uint32_t y = 95; y < 320; y += 16) {
            volatile uint32_t *l = FBW + y * 160u;
            for (uint32_t i = 0; i < 160u; i++) vga_w4(l + i, 0);
        }

        vga_puts(0, 0, "LA", 0x1C);
        for (int i = 0; i < 16; i++)
            vga_puts(i < 8 ? 54 : 66, i & 7, la_names[i], 0xFF);

        /* arme l'analyseur (trigger par défaut du hardware) */
        LA_TRIG = LA_TRIG;
        LA_CTRL = 1;
        /* octets de test émis sur l'UART sys : le trigger (tx_wr, bit3) démarre
         * la capture sur le premier ; la voie 0 (TXD pin) doit montrer 0x55 */
        uart_putc(0x55);
        uart_putc(0x55);
        uart_putc(0x55);
        hex_show(1);
        for (volatile uint32_t i = 5000000u; i; i--) {
            if (LA_STAT & 4u) break;
        }

        hex_show(2);
        uint32_t count = LA_COUNT;
        REG_HEX = count;
        vga_tag_hex8(1, 'N', count);
        vga_tag_hex8(2, 'S', LA_STAT);
        hex_show(3);

        /* bordure 1 px : x 0..639 à y=78 et y=336 ; y 78..336 à x=0 et x=639 */
        for (int x = 0; x < 640; x++) {
            vga_plot(x, 78, 0xFF);
            vga_plot(x, 336, 0xFF);
        }
        for (int y = 78; y < 337; y++) {
            vga_plot(0, y, 0xFF);
            vga_plot(639, y, 0xFF);
        }

        /* tracé par colonne : x = 8..631, i = (x-8)*1024/624 */
        uint32_t prev = 0;
        for (int x = 8; x < 632; x++) {
            uint32_t i = (uint32_t)((x - 8) * LA_DEPTH) / 624u;
            LA_IDX = i;
            uint32_t samp = LA_DATA & 0xFFFFu;
            for (int b = 0; b < 16; b++) {
                uint32_t color = la_col[b & 3];
                int bit = (samp >> b) & 1;
                int ybase = 80 + b * 16;
                vga_plot(x, ybase + (bit ? 2 : 10), (uint8_t)color);
                int pbit = (prev >> b) & 1;
                if (bit != pbit) {
                    for (int yy = ybase + 2; yy <= ybase + 10; yy++)
                        vga_plot(x, yy, (uint8_t)color);
                }
            }
            prev = samp;
        }
        hex_show(4);

        /* étiquettes de voies (numéro) en début et fin de chaque bande */
        for (int b = 0; b < 16; b++) {
            int y = 80 + b * 16 + 4;
            la_num_char(0, y, b, 0x00);
            la_num_char(632, y, b, 0x00);
        }

        /* monocoup : attendre relâchement puis nouvel appui sur KEY[2] */
        while ((REG_KEY & 4u) == 0) { }
        while (REG_KEY & 4u) { }

        /* boucle d'attente : KEY[2] = nouvelle acquisition, KEY[3] = capture cam */
        for (;;) {
            uint32_t k = REG_KEY;
            if ((k & 4u) == 0) break;         /* KEY[2] → nouvelle acquisition */
            if ((k & 8u) == 0) {                /* KEY[3] → single shot caméra */
                while ((REG_KEY & 8u) == 0) { }
                CAM_ENG_CTRL = 0x10;
                CAM_ENG_CTRL = 0x13;           /* start|single|sw_trig */
            }
        }
    }
}

/* ============================================================================
 *  Boot principal
 * ==========================================================================*/
void boot_main(void) {
    /* banner immédiat : tout reset doit produire ceci sur l'UART */
    uart_puts("BOOT\n");
    uart_puts("SW=");  uart_puthex8(REG_SW);  uart_puts(" KEY=");
    uart_puthex8(REG_KEY); uart_puts("\n");
    hex_show(1);                              /* RiscV démarré */
    uart_puts("B1\n");
    vga_clear_screen(0);                    /* fond noir */
    hex_show(2);
    uart_puts("B2\n");
    delay_1s();
    uart_puts("B3\n");
    REG_HEX = *(volatile uint32_t *)SRAM_BASE;   /* readback SRAM[0] sur HEX */
    uart_puts("B4\n");
    vga_clear_line(0, 0);
    vga_puts(0, 0, "Starting", 0x1C);         /* vert */
    uart_puts("B5\n");

    /* auto-test caméra prioritaire : SW[2]=1 OU KEY[1] enfoncée */
    if (REG_SW & 4u) autotest_camera();
    if ((REG_KEY & 2u) == 0) autotest_camera();
    /* analyseur logique : SW[3]=1 OU KEY[2] enfoncée */
    if (REG_SW & 8u) la_demo();
    if ((REG_KEY & 4u) == 0) la_demo();
    /* suite d'auto-tests matériels : SW[4]=1 OU KEY[3] enfoncée (retour par KEY[0]) */
    if (REG_SW & 0x10u) autotest_run();
    if ((REG_KEY & 8u) == 0) autotest_run();

    /* test affichage */
    vga_puts(0, 2, "T=12345678", 0xFF);
    vga_tag_hex8(3, 'T', 0x12345678u);
    hex_show(3);
    vga_putchar(0, 4, 'A', 0xFF);
    vga_putchar(1, 4, '=', 0xFF);
    hex_show(4);
    vga_puthex8(0, 5, 0x12345678u, 0x1C);
    hex_show(5);
    vga_clear_line(6, 0xE0);                  /* barre rouge */
    hex_show(6);
    delay_1s();
    uart_puts("RiscV\n");

    /* tests mémoire */
    if (test_bram()) { hex_show(0xE); delay_1s(); for (;;) { } }
    if (test_sram()) { hex_show(0xA); delay_1s(); for (;;) { } }
    {
        uint32_t v = test_sdram();
        if (v != 0xA5A5A5A5u) {
            REG_HEX = v;
            delay_1s();
            hex_show(0xD);
            delay_1s();
            /* SDRAM en erreur → on continue quand même */
        }
    }

    /* ---- SD card si SW[0]=1 ---- */
    if (REG_SW & 1u) {
        if (sd_init()) {
            hex_show(2);
            delay_1s();
            uart_puts("SDCard\n");
            sd_read_sectors(0, LOAD_SECTORS, SDRAM_BASE);
            uart_puts("SDRAM\n");
            find_and_jump();
        }
    }

    /* ---- Boucle de commandes UART "PROG?" ----
     *   '#' = charger l'application (protocole v2, voir uart_prog.py) :
     *         '#' + marqueur 32 o + len u32 LE + crc32 u32 LE  -> "READY\n"
     *         payload len octets -> "SDRAM\n" puis "CRC OK\n"/"CRC KO\n"
     *         si OK : "Jump\n" et saut vers 0x1000_0000
     *   'T' = lancer la suite d'autotests + séquence caméra (tools/autotest_check.py)
     *   'C' = séquence caméra seule (images bloc1/bloc2 + textes bloc3 + dumps)
     *   Timeout 2 s sur la PREMIERE commande seule -> fallback flash ;
     *   après une commande valide, attente indéfinie (pilotage auto).
     */
    hex_show(3);
    delay_1s();
    {
        int first = 1;
        for (;;) {
            uart_puts("PROG?\n");
            uint8_t c = first ? uart_getc_timeout() : uart_getc();
            if (c == '#') {
                volatile uint8_t *p = (volatile uint8_t *)SDRAM_BASE;
                *p++ = c;                      /* 1er octet du marqueur */
                for (int i = 1; i < MARKER_LEN; i++) *p++ = uart_getc();
                /* en-tête v2 : longueur payload + CRC32 (u32 LE) */
                uint32_t len = 0, crc_exp = 0;
                for (int i = 0; i < 4; i++) len     |= (uint32_t)uart_getc() << (8 * i);
                for (int i = 0; i < 4; i++) crc_exp |= (uint32_t)uart_getc() << (8 * i);
                if (len == 0 || len > LOAD_SIZE_UART) {
                    uart_puts("ERR LEN\n");
                    first = 0;
                    continue;
                }
                uart_puts("READY\n");
                uint32_t crc = 0xFFFFFFFFu;
                p = (volatile uint8_t *)(SDRAM_BASE + MARKER_LEN);
                for (uint32_t i = 0; i < len; i++) {
                    uint8_t b = uart_getc();
                    *p++ = b;
                    crc = crc32_update(crc, b);
                }
                crc ^= 0xFFFFFFFFu;
                uart_puts("SDRAM\n");
                if (crc != crc_exp) {
                    uart_puts("CRC KO\n");
                    first = 0;
                    continue;                 /* retour au prompt, pas de saut */
                }
                uart_puts("CRC OK\n");
                find_and_jump();
            } else if (c == 'T') {
                autotest_run_ex(0);            /* autotest complet, retour sans KEY[0] */
            } else if (c == 'C') {
                autotest_cam();                /* séquence caméra seule */
            } else if (c == 'L') {
                autotest_la_dump();            /* dump analyseur logique sur UART (acquisition libre) */
            } else if (c == 'U') {
                autotest_la_dump_trig();       /* dump LA avec trigger compilé (ex: UART, mode LA_UART_MODE) */
            } else if (c == 0 && first) {
                break;                         /* timeout 2 s -> flash */
            }
            first = 0;
            /* toute autre touche : on ré-affiche PROG? */
        }
    }

    /* ---- Flash : marqueur + 64 Ko ---- */
    hex_show(4);
    delay_1s();
    {
        uint32_t m = find_marker(FLASH_BASE, FLASH_BASE + 0x10000u - MARKER_LEN, marker);
        if (!m) { boot_main(); for (;;) { } }   /* reset logiciel */
        flash_to_sdram(SDRAM_BASE, m + MARKER_LEN, LOAD_SIZE_UART);
        uart_puts("Jump\n");
        hex_show(5);
        delay_1s();
        ((void (*)(void))SDRAM_BASE)();
        for (;;) { }
    }
}
