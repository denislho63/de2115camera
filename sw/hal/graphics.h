/* ============================================================================
 *  graphics.h — Fonctions graphiques de base pour le frame buffer VGA
 *
 *  Le frame buffer est en SRAM (512K×16), 640×480, 16 bits/pixel (5R-6G-5B).
 *  Toutes les fonctions écrivent directement dans le frame buffer SRAM.
 *
 *  Couleurs : RGB565 (uint16_t)
 * ==========================================================================*/
#ifndef GRAPHICS_H
#define GRAPHICS_H

#include <stdint.h>
#include <stdbool.h>

/* ---- Dimensions écran ---- */
#define GFX_WIDTH   640
#define GFX_HEIGHT  480
#define GFX_BPP     16

/* ---- Couleurs prédéfinies (RGB565) ---- */
#define RGB565(r,g,b)  ((((r)&0xF8)<<8) | (((g)&0xFC)<<3) | ((b)>>3))
#define COLOR_BLACK   0x0000
#define COLOR_WHITE   0xFFFF
#define COLOR_RED     0xF800
#define COLOR_GREEN   0x07E0
#define COLOR_BLUE    0x001F
#define COLOR_YELLOW  0xFFE0
#define COLOR_CYAN    0x07FF
#define COLOR_MAGENTA 0xF81F
#define COLOR_GRAY    0x8410

/* ---- Frame buffer en SRAM (adresse physique) ---- */
#define FB_SRAM_BASE  0x00000000   /* adresse dans la SRAM externe */

/* ---- Fonctions de base ---- */
void gfx_init(void);
void gfx_clear(uint16_t color);
void gfx_putpixel(int x, int y, uint16_t color);
uint16_t gfx_getpixel(int x, int y);

void gfx_draw_line(int x0, int y0, int x1, int y1, uint16_t color);   /* Bresenham */
void gfx_draw_rect(int x, int y, int w, int h, uint16_t color);        /* contour */
void gfx_fill_rect(int x, int y, int w, int h, uint16_t color);        /* plein */
void gfx_draw_text(int x, int y, const char *str, uint16_t fg, uint16_t bg);
void gfx_draw_char(int x, int y, char c, uint16_t fg, uint16_t bg);

/* ---- Sprite ---- */
typedef struct {
    uint16_t width;
    uint16_t height;
    const uint16_t *pixels;   /* données RGB565, width*height */
} sprite_t;

void gfx_draw_sprite(int x, int y, const sprite_t *spr);
void gfx_draw_sprite_clip(int x, int y, const sprite_t *spr);  /* avec clipping écran */

/* ---- Image caméra → rectangle ---- */
/* Copie une image reçue de la caméra (en SDRAM) vers un rectangle du frame buffer.
 * src_sdrram : adresse SDRAM de l'image (pixels RGB565)
 * dst_x, dst_y : coin supérieur gauche dans le frame buffer
 * w, h : dimensions de l'image source (doit tenir dans le rectangle) */
void gfx_blit_camera_image(const uint16_t *src_sdram, int dst_x, int dst_y, int w, int h);

/* ---- Copie rapide de bloc (memcpy optimisé pour frame buffer) ---- */
void gfx_copy_block(int src_x, int src_y, int dst_x, int dst_y, int w, int h);

/* ---- DMA : transférer une image SDRAM → SRAM (frame buffer) ---- */
/* Utilise le DMA hardware pour copier une image complète de la SDRAM vers la SRAM */
void gfx_dma_image_to_fb(uint32_t sdram_addr, uint32_t pixels);

#endif /* GRAPHICS_H */
