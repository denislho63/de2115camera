/* ============================================================================
 *  graphics.h — Fonctions graphiques de base pour le frame buffer VGA 8 bpp
 *
 *  Frame buffer en SRAM externe @ 0x5000_0000, 640x480, 8 bits/pixel.
 *  1 octet = 1 pixel : RGB8 RRRGGGBB (bloc1/bloc3) ou niveau de gris (bloc2).
 *  4 pixels par mot 32 bits CPU : pixel x%4=0 en [7:0], 1 en [15:8],
 *  2 en [23:16], 3 en [31:24] (little endian).
 *  Voir VGA_CTRL @ 0x2000_0080 (hw) pour les modes d'affichage (blocs/combos/lock).
 * ==========================================================================*/
#ifndef GRAPHICS_H
#define GRAPHICS_H

#include <stdint.h>
#include <stdbool.h>

/* ---- Dimensions écran ---- */
#define GFX_WIDTH   640
#define GFX_HEIGHT  480
#define GFX_BPP     8

/* ---- Couleurs 8 bpp RRRGGGBB ---- */
#define RGB8(r,g,b)  (uint8_t)((((r) & 0xE0)) | (((g) & 0xE0) >> 3) | ((b) >> 6))
#define COLOR_BLACK   0x00
#define COLOR_WHITE   0xFF
#define COLOR_RED     0xE0
#define COLOR_GREEN   0x1C
#define COLOR_BLUE    0x03
#define COLOR_YELLOW  0xFC
#define COLOR_CYAN    0x1F
#define COLOR_MAGENTA 0xE3
#define COLOR_GRAY    0x92
#define GFX_TRANSP    0xDB   /* octet transparent pour l'overlay (bloc3) */

/* ---- Frame buffer en SRAM (adresse mappée CPU) ---- */
#define FB_BASE       0x50000000u   /* bloc 1 */
#define FB_BLOC1      0x50000000u   /* image caméra RGB8   (640*480 octets) */
#define FB_BLOC2      0x5004B000u   /* image gris 8 bits  (640*480 octets) */
#define FB_BLOC3      0x50096000u   /* overlay utilisateur (640*480 octets) */
#define FB_BLOC_SIZE  0x0004B000u   /* 640*480 = 307200 octets */

/* ---- Fonctions de base ---- */

void gfx_init(void);

void gfx_clear(uint8_t color);

void gfx_putpixel(int x, int y, uint8_t color);
uint8_t gfx_getpixel(int x, int y);

/* Pose 4 octets d'un coup (mot 32 bits) SANS read préalable.
 * x doit être multiple de 4. w4 : pixel x en [7:0], x+1 en [15:8], x+2 en [23:16], x+3 en [31:24].
 * Sert pour les polices (2 mots = 8 px) et les traits horizontaux alignés. */
void gfx_poke32(int x, int y, uint32_t w4);

/* Trait horizontal rapide (par mots 32 bits si aligné 4 px, sinon putpixel) */
void gfx_hline(int x, int y, int len, uint8_t color);

void gfx_draw_line(int x0, int y0, int x1, int y1, uint8_t color);   /* Bresenham */

void gfx_draw_rect(int x, int y, int w, int h, uint8_t color);        /* contour */

void gfx_fill_rect(int x, int y, int w, int h, uint8_t color);        /* plein */

void gfx_draw_text(int x, int y, const char *str, uint8_t fg, uint8_t bg);

void gfx_draw_char(int x, int y, char c, uint8_t fg, uint8_t bg);

/* ---- Sprite ---- */
typedef struct {
    uint16_t width;
    uint16_t height;
    const uint8_t *pixels;   /* données 8 bpp, width*height */
} sprite_t;

void gfx_draw_sprite(int x, int y, const sprite_t *spr);

void gfx_draw_sprite_clip(int x, int y, const sprite_t *spr);  /* avec clipping écran */

/* ---- Image caméra → rectangle du frame buffer (blit depuis SDRAM) ---- */
/* src_sdram : image RGB565 en SDRAM (2 pixels/mot 32 bits), convertie en 8 bpp
 * dst_x, dst_y : coin supérieur gauche dans le frame buffer (bloc 1)
 * w, h : dimensions de l'image source */
void gfx_blit_camera_image(const uint16_t *src_sdram, int dst_x, int dst_y, int w, int h);

/* ---- Copie rapide de bloc dans le frame buffer ---- */
void gfx_copy_block(int src_x, int src_y, int dst_x, int dst_y, int w, int h);

/* ---- DMA : transférer une image SDRAM → SRAM (frame buffer) ---- */
void gfx_dma_image_to_fb(uint32_t sdram_addr, uint32_t pixels);

/* ---- Conversion RGB565 → RGB8 ---- */
uint8_t rgb565_to_rgb8(uint16_t p);

#endif /* GRAPHICS_H */
