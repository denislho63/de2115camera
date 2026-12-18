/* ============================================================================
 *  graphics.c — Implémentation des fonctions graphiques de base
 *  Frame buffer : SRAM externe 640×480×16 bits (RGB565)
 *
 *  L'accès au frame buffer se fait via le bus SRAM (memory-mapped ou pointeur).
 *  Ici on utilise un pointeur volatile vers la SRAM frame buffer.
 * ==========================================================================*/
#include "graphics.h"
#include "font8x8.h"
#include "de2115_hal.h"

/* Pointeur vers le frame buffer en SRAM (via memory-mapped ou bus direct) */
/* En pratique, la SRAM est mappée à une adresse spécifique ; on utilise
 * un pointeur volatile. Sur DE2-115, la SRAM n'est pas memory-mapped dans
 * l'espace CPU standard, donc on passe par le contrôleur SRAM ou on mappe
 * la SRAM dans l'espace d'adressage (ex: 0x5000_0000). */
#define FB_BASE  0x50000000u   /* adresse mappée de la SRAM frame buffer */
static volatile uint16_t *fb = (volatile uint16_t *)FB_BASE;

/* ============================================================================
 *  Initialisation
 * ==========================================================================*/
void gfx_init(void) {
    gfx_clear(COLOR_BLACK);
}

/* ============================================================================
 *  Effacer l'écran
 * ==========================================================================*/
void gfx_clear(uint16_t color) {
    for (uint32_t i = 0; i < GFX_WIDTH * GFX_HEIGHT; i++) {
        fb[i] = color;
    }
}

/* ============================================================================
 *  Pixel
 * ==========================================================================*/
void gfx_putpixel(int x, int y, uint16_t color) {
    if (x < 0 || x >= GFX_WIDTH || y < 0 || y >= GFX_HEIGHT) return;
    fb[y * GFX_WIDTH + x] = color;
}

uint16_t gfx_getpixel(int x, int y) {
    if (x < 0 || x >= GFX_WIDTH || y < 0 || y >= GFX_HEIGHT) return 0;
    return fb[y * GFX_WIDTH + x];
}

/* ============================================================================
 *  Ligne (algorithme de Bresenham)
 * ==========================================================================*/
void gfx_draw_line(int x0, int y0, int x1, int y1, uint16_t color) {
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
void gfx_draw_rect(int x, int y, int w, int h, uint16_t color) {
    gfx_draw_line(x, y, x + w - 1, y, color);             /* haut */
    gfx_draw_line(x, y + h - 1, x + w - 1, y + h - 1, color); /* bas */
    gfx_draw_line(x, y, x, y + h - 1, color);             /* gauche */
    gfx_draw_line(x + w - 1, y, x + w - 1, y + h - 1, color); /* droite */
}

/* ============================================================================
 *  Rectangle plein (optimisé : écriture par lignes horizontales)
 * ==========================================================================*/
void gfx_fill_rect(int x, int y, int w, int h, uint16_t color) {
    /* Clipping */
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > GFX_WIDTH)  w = GFX_WIDTH  - x;
    if (y + h > GFX_HEIGHT) h = GFX_HEIGHT - y;
    if (w <= 0 || h <= 0) return;

    for (int j = 0; j < h; j++) {
        volatile uint16_t *row = &fb[(y + j) * GFX_WIDTH + x];
        for (int i = 0; i < w; i++) {
            row[i] = color;
        }
    }
}

/* ============================================================================
 *  Texte avec police 8x8
 * ==========================================================================*/
void gfx_draw_char(int x, int y, char c, uint16_t fg, uint16_t bg) {
    uint8_t idx = (uint8_t)c;
    if (idx >= 96) idx -= 32;   /* utiliser font8x8_ascii si caractères > 127 */
    const uint8_t *glyph = font8x8_ascii[idx];

    for (int row = 0; row < 8; row++) {
        uint8_t bits = glyph[row];
        for (int col = 0; col < 8; col++) {
            uint16_t color = (bits & (0x80 >> col)) ? fg : bg;
            gfx_putpixel(x + col, y + row, color);
        }
    }
}

void gfx_draw_text(int x, int y, const char *str, uint16_t fg, uint16_t bg) {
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
 *  Sprite (image avec transparence optionnelle via couleur clé)
 * ==========================================================================*/
void gfx_draw_sprite(int x, int y, const sprite_t *spr) {
    for (int j = 0; j < spr->height; j++) {
        for (int i = 0; i < spr->width; i++) {
            gfx_putpixel(x + i, y + j, spr->pixels[j * spr->width + i]);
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
            fb[py * GFX_WIDTH + px] = spr->pixels[j * spr->width + i];
        }
    }
}

/* ============================================================================
 *  Image caméra → rectangle du frame buffer (blit depuis SDRAM)
 *  L'image caméra est en SDRAM (RGB565), on la copie pixel par pixel
 *  vers le rectangle (dst_x, dst_y, w, h) du frame buffer.
 * ==========================================================================*/
void gfx_blit_camera_image(const uint16_t *src_sdram, int dst_x, int dst_y, int w, int h) {
    /* Clipping */
    int sx = 0, sy = 0;
    if (dst_x < 0) { sx = -dst_x; dst_x = 0; w -= sx; }
    if (dst_y < 0) { sy = -dst_y; dst_y = 0; h -= sy; }
    if (dst_x + w > GFX_WIDTH)  w = GFX_WIDTH  - dst_x;
    if (dst_y + h > GFX_HEIGHT) h = GFX_HEIGHT - dst_y;
    if (w <= 0 || h <= 0) return;

    for (int j = 0; j < h; j++) {
        const uint16_t *src_row = &src_sdram[(sy + j) * (sx + w) + sx];
        volatile uint16_t *dst_row = &fb[(dst_y + j) * GFX_WIDTH + dst_x];
        for (int i = 0; i < w; i++) {
            dst_row[i] = src_row[i];
        }
    }
}

/* ============================================================================
 *  Copie rapide de bloc dans le frame buffer (memcpy optimisé ligne par ligne)
 * ==========================================================================*/
void gfx_copy_block(int src_x, int src_y, int dst_x, int dst_y, int w, int h) {
    if (src_x == dst_x && src_y == dst_y) return;
    /* Copie par lignes pour éviter l'overlap (copie vers le haut/gauche) */
    if (dst_y < src_y || (dst_y == src_y && dst_x < src_x)) {
        /* avant → arrière */
        for (int j = 0; j < h; j++) {
            for (int i = 0; i < w; i++) {
                fb[(dst_y+j)*GFX_WIDTH + dst_x+i] = fb[(src_y+j)*GFX_WIDTH + src_x+i];
            }
        }
    } else {
        /* arrière → avant */
        for (int j = h-1; j >= 0; j--) {
            for (int i = w-1; i >= 0; i--) {
                fb[(dst_y+j)*GFX_WIDTH + dst_x+i] = fb[(src_y+j)*GFX_WIDTH + src_x+i];
            }
        }
    }
}

/* ============================================================================
 *  DMA : transférer une image de la SDRAM vers le frame buffer SRAM (VGA)
 *  Utilise le contrôleur DMA hardware (SDRAM → SRAM).
 *  C'est le moment idéal : appelé sur IRQ VGA vsync.
 * ==========================================================================*/
void gfx_dma_image_to_fb(uint32_t sdram_addr, uint32_t pixels) {
    /* Utilise la HAL DMA pour copier SDRAM → SRAM frame buffer */
    dma_image_to_vga(sdram_addr, pixels);
}
