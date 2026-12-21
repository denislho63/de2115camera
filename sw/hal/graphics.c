/* ============================================================================
 *  graphics.c — Implémentation des fonctions graphiques de base (8 bpp)
 *  Frame buffer : SRAM externe 0x5000_0000, 640×480, 8 bits/pixel.
 *  1 octet = 1 pixel ; 4 pixels par mot 32 bits (little endian).
 *  L'écriture d'un pixel isolé passe par un RMW du mot 32 bits (le pont
 *  SRAM écrit toujours des mots 16 bits : pas de byte-enable granulaire).
 * ==========================================================================*/
#include "graphics.h"

#include "font8x8.h"

#include "de2115_hal.h"

#define FB_BASE  0x50000000u   /* adresse mappée de la SRAM frame buffer */
static volatile uint32_t *fbw = (volatile uint32_t *)FB_BASE;   /* accès mots 32 bits */

/* ============================================================================
 *  Conversion
 * ==========================================================================*/
uint8_t rgb565_to_rgb8(uint16_t p) {
    uint8_t r5 = (p >> 11) & 0x1F;
    uint8_t g6 = (p >> 5)  & 0x3F;
    uint8_t b5 =  p        & 0x1F;
    /* RRR = r5[4:2], GGG = g6[5:3], BB = b5[4:3] */
    return (uint8_t)(((r5 >> 2) << 5) | ((g6 >> 3) << 2) | (b5 >> 3));
}

/* ============================================================================
 *  Initialisation
 * ==========================================================================*/
void gfx_init(void) {
    gfx_clear(COLOR_BLACK);
}

/* ============================================================================
 *  Effacer l'écran (par mots 32 bits : 76800 mots pour 640*480 octets)
 * ==========================================================================*/
void gfx_clear(uint8_t color) {
    uint32_t w = color;
    w |= w << 8;
    w |= w << 16;                       /* {c,c,c,c} = 4 pixels */
    for (uint32_t i = 0; i < (GFX_WIDTH * GFX_HEIGHT) / 4; i++) {
        fbw[i] = w;
    }
}

/* ============================================================================
 *  Pixel (RMW sur le mot 32 bits contenant le pixel)
 * ==========================================================================*/
void gfx_putpixel(int x, int y, uint8_t color) {
    if (x < 0 || x >= GFX_WIDTH || y < 0 || y >= GFX_HEIGHT) return;
    uint32_t off = (uint32_t)y * GFX_WIDTH + (uint32_t)x;   /* offset octet */
    uint32_t w = fbw[off >> 2];
    int sh = (off & 3) * 8;
    w = (w & ~(0xFFu << sh)) | ((uint32_t)color << sh);
    fbw[off >> 2] = w;
}

uint8_t gfx_getpixel(int x, int y) {
    if (x < 0 || x >= GFX_WIDTH || y < 0 || y >= GFX_HEIGHT) return 0;
    uint32_t off = (uint32_t)y * GFX_WIDTH + (uint32_t)x;
    return (uint8_t)(fbw[off >> 2] >> ((off & 3) * 8));
}

/* Pose 4 octets d'un coup, sans read (x multiple de 4) */
void gfx_poke32(int x, int y, uint32_t w4) {
    if (y < 0 || y >= GFX_HEIGHT) return;
    fbw[((uint32_t)y * GFX_WIDTH + (uint32_t)x) >> 2] = w4;
}

/* Trait horizontal rapide */
void gfx_hline(int x, int y, int len, uint8_t color) {
    if (y < 0 || y >= GFX_HEIGHT) return;
    if (x < 0) { len += x; x = 0; }
    if (x + len > GFX_WIDTH) len = GFX_WIDTH - x;
    if (len <= 0) return;
    if ((x & 3) == 0 && (len & 3) == 0) {
        uint32_t w = color; w |= w << 8; w |= w << 16;
        for (int i = 0; i < len / 4; i++) gfx_poke32(x + 4 * i, y, w);
    } else {
        for (int i = 0; i < len; i++) gfx_putpixel(x + i, y, color);
    }
}

/* LUT masques 4 pixels : octet 0 (pixel x) = bit 3 du nibble, octet 3 (x+3) = bit 0 */
static const uint32_t mask4[16] = {
    0x00000000, 0xFF000000, 0x00FF0000, 0xFFFF0000,
    0x0000FF00, 0xFF00FF00, 0x00FFFF00, 0xFFFFFF00,
    0x000000FF, 0xFF0000FF, 0x00FF00FF, 0xFFFF00FF,
    0x0000FFFF, 0xFF00FFFF, 0x00FFFFFF, 0xFFFFFFFF
};

/* ============================================================================
 *  Ligne (algorithme de Bresenham)
 * ==========================================================================*/
void gfx_draw_line(int x0, int y0, int x1, int y1, uint8_t color) {
    int dx = (x1 > x0) ? (x1 - x0) : (x0 - x1);
    int dy = (y1 > y0) ? (y1 - y0) : (y0 - y1);
    int sx = (x0 < x1) ? 1 : -1;
    int sy = (y0 < y1) ? 1 : -1;
    int err = dx - dy;

    while (1) {
        gfx_putpixel(x0, y0, color);
        if (x0 == x1 && y0 == y1) break;
        int e2 = 2 * err;
        if (e2 > -dy) { err -= dy; x0 += sx; }
        if (e2 <  dx) { err += dx; y0 += sy; }
    }
}

/* ============================================================================
 *  Rectangle contour
 * ==========================================================================*/
void gfx_draw_rect(int x, int y, int w, int h, uint8_t color) {
    gfx_draw_line(x, y, x + w - 1, y, color);             /* haut */
    gfx_draw_line(x, y + h - 1, x + w - 1, y + h - 1, color); /* bas */
    gfx_draw_line(x, y, x, y + h - 1, color);             /* gauche */
    gfx_draw_line(x + w - 1, y, x + w - 1, y + h - 1, color); /* droite */
}

/* ============================================================================
 *  Rectangle plein (par mots 32 bits quand la ligne est alignée 4 px)
 * ==========================================================================*/
void gfx_fill_rect(int x, int y, int w, int h, uint8_t color) {
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > GFX_WIDTH)  w = GFX_WIDTH  - x;
    if (y + h > GFX_HEIGHT) h = GFX_HEIGHT - y;
    if (w <= 0 || h <= 0) return;

    uint32_t word = color;
    word |= word << 8;
    word |= word << 16;                 /* {c,c,c,c} */

    for (int j = 0; j < h; j++) {
        uint32_t base = (uint32_t)(y + j) * GFX_WIDTH + (uint32_t)x;
        if ((x & 3) == 0 && (w & 3) == 0) {
            /* ligne alignée : écriture mot par mot */
            volatile uint32_t *row = &fbw[base >> 2];
            for (int i = 0; i < w / 4; i++) row[i] = word;
        } else {
            for (int i = 0; i < w; i++) gfx_putpixel(x + i, y + j, color);
        }
    }
}

/* ============================================================================
 *  Texte avec police 8x8
 * ==========================================================================*/
void gfx_draw_char(int x, int y, char c, uint8_t fg, uint8_t bg) {
    uint8_t idx = (uint8_t)c;
    if (idx >= 96) idx -= 32;
    const uint8_t *glyph = font8x8_ascii[idx];

    if ((x & 3) == 0) {
        /* Rapide : 8 px = 2 mots 32 bits par ligne, sans read (x multiple de 4) */
        uint32_t fgw = fg; fgw |= fgw << 8; fgw |= fgw << 16;
        uint32_t bgw = bg; bgw |= bgw << 8; bgw |= bgw << 16;
        volatile uint32_t *rowp = &fbw[((uint32_t)y * GFX_WIDTH + (uint32_t)x) >> 2];
        for (int r = 0; r < 8; r++) {
            uint8_t bits = glyph[r];
            uint32_t m0 = mask4[bits >> 4], m1 = mask4[bits & 15];
            rowp[0] = (m0 & fgw) | (~m0 & bgw);   /* pixels x..x+3 */
            rowp[1] = (m1 & fgw) | (~m1 & bgw);   /* pixels x+4..x+7 */
            rowp += GFX_WIDTH / 4;               /* ligne suivante : +160 mots */
        }
    } else {
        for (int row = 0; row < 8; row++) {
            uint8_t bits = glyph[row];
            for (int col = 0; col < 8; col++) {
                uint8_t color = (bits & (0x80 >> col)) ? fg : bg;
                gfx_putpixel(x + col, y + row, color);
            }
        }
    }
}

void gfx_draw_text(int x, int y, const char *str, uint8_t fg, uint8_t bg) {
    int cx = x;
    while (*str) {
        if (*str == '\n') {
            cx = x;
            y += 8;
        } else {
            gfx_draw_char(cx, y, *str, fg, bg);
            cx += 8;
            if (cx + 8 > GFX_WIDTH) { cx = x; y += 8; }
        }
        str++;
    }
}

/* ============================================================================
 *  Sprite (8 bpp, couleur clé = GFX_TRANSP 0xDB transparente)
 * ==========================================================================*/
void gfx_draw_sprite(int x, int y, const sprite_t *spr) {
    for (int j = 0; j < spr->height; j++) {
        for (int i = 0; i < spr->width; i++) {
            uint8_t p = spr->pixels[j * spr->width + i];
            if (p != GFX_TRANSP) gfx_putpixel(x + i, y + j, p);
        }
    }
}

void gfx_draw_sprite_clip(int x, int y, const sprite_t *spr) {
    for (int j = 0; j < spr->height; j++) {
        int py = y + j;
        if (py < 0 || py >= GFX_HEIGHT) continue;
        for (int i = 0; i < spr->width; i++) {
            int px = x + i;
            if (px < 0 || px >= GFX_WIDTH) continue;
            uint8_t p = spr->pixels[j * spr->width + i];
            if (p != GFX_TRANSP) gfx_putpixel(px, py, p);
        }
    }
}

/* ============================================================================
 *  Image caméra → rectangle du frame buffer (blit depuis SDRAM, RGB565→8 bpp)
 * ==========================================================================*/
void gfx_blit_camera_image(const uint16_t *src_sdram, int dst_x, int dst_y, int w, int h) {
    int sx = 0, sy = 0;
    if (dst_x < 0) { sx = -dst_x; dst_x = 0; w -= sx; }
    if (dst_y < 0) { sy = -dst_y; dst_y = 0; h -= sy; }
    if (dst_x + w > GFX_WIDTH)  w = GFX_WIDTH  - dst_x;
    if (dst_y + h > GFX_HEIGHT) h = GFX_HEIGHT - dst_y;
    if (w <= 0 || h <= 0) return;

    for (int j = 0; j < h; j++) {
        /* src : 2 pixels RGB565 par mot 32 bits en SDRAM */
        const volatile uint32_t *src_row =
            (const volatile uint32_t *)src_sdram + (((uint32_t)(sy + j) * (sx + w) + sx) >> 1);
        for (int i = 0; i < w; i++) {
            uint32_t word = src_row[i >> 1];
            uint16_t p = (i & 1) ? (uint16_t)(word >> 16) : (uint16_t)word;
            gfx_putpixel(dst_x + i, dst_y + j, rgb565_to_rgb8(p));
        }
    }
}

/* ============================================================================
 *  Copie rapide de bloc dans le frame buffer (octet par octet via RMW)
 * ==========================================================================*/
void gfx_copy_block(int src_x, int src_y, int dst_x, int dst_y, int w, int h) {
    if (src_x == dst_x && src_y == dst_y) return;
    if (dst_y < src_y || (dst_y == src_y && dst_x < src_x)) {
        for (int j = 0; j < h; j++)
            for (int i = 0; i < w; i++)
                gfx_putpixel(dst_x + i, dst_y + j, gfx_getpixel(src_x + i, src_y + j));
    } else {
        for (int j = h - 1; j >= 0; j--)
            for (int i = w - 1; i >= 0; i--)
                gfx_putpixel(dst_x + i, dst_y + j, gfx_getpixel(src_x + i, src_y + j));
    }
}

/* ============================================================================
 *  DMA : transférer une image SDRAM → frame buffer SRAM (copie brute octets)
 * ==========================================================================*/
void gfx_dma_image_to_fb(uint32_t sdram_addr, uint32_t pixels) {
    dma_image_to_vga(sdram_addr, pixels);
}
