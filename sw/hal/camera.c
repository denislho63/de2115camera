/* ============================================================================
 *  camera.c — Implémentation du driver caméra D5M (OV5640)
 *
 *  Capture SDRAM double buffer, conversion grayscale, comptage de bruit.
 * ==========================================================================*/

#include "camera.h"

/* ---- Helpers internes ---- */

static uint32_t cam_buf_size(void) {
    uint32_t w = REG_CAM_ENG_WIDTH;
    uint32_t h = REG_CAM_ENG_HEIGHT;
    return w * h * 2u;   /* octets (RGB565 = 2 octets/pixel) */
}

/* ---- API publique ---- */

void cam_init(uint16_t width, uint16_t height) {
    if (width == 0)  width  = CAM_DEFAULT_WIDTH;
    if (height == 0) height = CAM_DEFAULT_HEIGHT;

    REG_CAM_ENG_WIDTH  = width;
    REG_CAM_ENG_HEIGHT = height;
    REG_CAM_ENG_BUF0   = SDRAM_BASE;
    REG_CAM_ENG_BUF1   = SDRAM_BASE + (uint32_t)width * height * 2u;
    REG_CAM_ENG_TIMER  = 0;
    /* Mode single-shot, armé, pas de trigger auto */
    REG_CAM_ENG_CTRL   = CAM_CTRL_START | CAM_CTRL_SINGLE;
}

void cam_set_resolution(uint16_t width, uint16_t height) {
    REG_CAM_ENG_WIDTH  = width;
    REG_CAM_ENG_HEIGHT = height;
    REG_CAM_ENG_BUF1   = SDRAM_BASE + (uint32_t)width * height * 2u;
}

uint32_t cam_buffer_addr(uint8_t buffer_num) {
    return (buffer_num == CAM_BUF_2) ? REG_CAM_ENG_BUF1 : REG_CAM_ENG_BUF0;
}

void cam_trigger_capture(uint8_t buffer_num) {
    /* Pour forcer le buffer 2, on inverse temporairement BUF0/BUF1
     * car le moteur en single-shot écrit toujours dans BUF0. */
    if (buffer_num == CAM_BUF_2) {
        uint32_t tmp = REG_CAM_ENG_BUF0;
        REG_CAM_ENG_BUF0 = REG_CAM_ENG_BUF1;
        REG_CAM_ENG_BUF1 = tmp;
    }
    /* Arme + trigger SW */
    REG_CAM_ENG_CTRL = CAM_CTRL_START | CAM_CTRL_SINGLE | CAM_CTRL_SW_TRIG;
}

uint32_t cam_request_image(uint8_t buffer_num) {
    uint32_t addr = cam_buffer_addr(buffer_num);

    cam_trigger_capture(buffer_num);
    cam_wait_frame_done();

    /* Restaure BUF0/BUF1 si inversé */
    if (buffer_num == CAM_BUF_2) {
        uint32_t tmp = REG_CAM_ENG_BUF0;
        REG_CAM_ENG_BUF0 = REG_CAM_ENG_BUF1;
        REG_CAM_ENG_BUF1 = tmp;
    }

    /* Réarme pour la prochaine capture */
    REG_CAM_ENG_CTRL = CAM_CTRL_START | CAM_CTRL_SINGLE;

    return addr;
}

bool cam_wait_frame_done(void) {
    uint32_t timeout = 100000000u;  /* ~2s à 50 MHz */
    while (timeout--) {
        uint32_t st = REG_CAM_ENG_STATUS;
        if ((st & CAM_STAT_DONE) && !(st & CAM_STAT_BUSY))
            return true;
    }
    return false;
}

uint32_t cam_get_status(void) {
    return REG_CAM_ENG_STATUS;
}

bool cam_is_busy(void) {
    return (REG_CAM_ENG_STATUS & CAM_STAT_BUSY) != 0;
}

uint8_t cam_last_buffer(void) {
    return (REG_CAM_ENG_STATUS & CAM_STAT_BUF_IDX) ? 1 : 0;
}

uint32_t cam_frame_count(void) {
    return REG_CAM_ENG_FRAME_CNT;
}

void cam_enable_gpio_trigger(bool enable) {
    uint32_t ctrl = REG_CAM_ENG_CTRL;
    if (enable) ctrl |= CAM_CTRL_GPIO_EN;
    else        ctrl &= ~CAM_CTRL_GPIO_EN;
    REG_CAM_ENG_CTRL = ctrl;
}

void cam_enable_timer_trigger(bool enable, uint32_t period_ms) {
    REG_CAM_ENG_TIMER = enable ? period_ms : 0;
    uint32_t ctrl = REG_CAM_ENG_CTRL;
    if (enable) ctrl |= CAM_CTRL_TIMER_EN;
    else        ctrl &= ~CAM_CTRL_TIMER_EN;
    REG_CAM_ENG_CTRL = ctrl;
}

uint8_t rgb565_to_gray8(uint16_t rgb565) {
    uint8_t r5 = (rgb565 >> 11) & 0x1F;
    uint8_t g6 = (rgb565 >> 5)  & 0x3F;
    uint8_t b5 =  rgb565        & 0x1F;
    /* Expansion 5/6 bits → 8 bits */
    uint8_t r8 = (uint8_t)((r5 << 3) | (r5 >> 2));
    uint8_t g8 = (uint8_t)((g6 << 2) | (g6 >> 4));
    uint8_t b8 = (uint8_t)((b5 << 3) | (b5 >> 2));
    /* Luminosité Rec.601 : Y = (77*R + 150*G + 29*B) >> 8 */
    return (uint8_t)((77u * r8 + 150u * g8 + 29u * b8) >> 8);
}

uint32_t cam_count_noise_pixels(uint8_t buffer_num, uint8_t threshold) {
    uint32_t buf_addr = cam_buffer_addr(buffer_num);
    uint32_t w = REG_CAM_ENG_WIDTH;
    uint32_t h = REG_CAM_ENG_HEIGHT;
    uint32_t total_pixels = w * h;
    uint32_t count = 0;

    /* 2 pixels RGB565 par mot 32 bits: [15:0]=pair, [31:16]=impair */
    volatile uint32_t *sdram = (volatile uint32_t *)buf_addr;
    uint32_t n_words = total_pixels / 2;

    for (uint32_t i = 0; i < n_words; i++) {
        uint32_t word = sdram[i];
        if (rgb565_to_gray8((uint16_t)(word & 0xFFFF)) > threshold) count++;
        if (rgb565_to_gray8((uint16_t)(word >> 16))  > threshold) count++;
    }

    /* Pixel restant si total impair */
    if (total_pixels & 1u) {
        if (rgb565_to_gray8((uint16_t)(sdram[n_words] & 0xFFFF)) > threshold)
            count++;
    }

    return count;
}

uint32_t cam_count_noise_default(uint8_t buffer_num) {
    return cam_count_noise_pixels(buffer_num, CAM_DEFAULT_THRESHOLD);
}

uint32_t cam_convert_to_gray8(uint8_t buffer_num) {
    uint32_t buf_addr = cam_buffer_addr(buffer_num);
    uint32_t w = REG_CAM_ENG_WIDTH;
    uint32_t h = REG_CAM_ENG_HEIGHT;
    uint32_t total = w * h;

    /* Conversion in-place: lit RGB565, réécrit en gris 8 bits.
     * 2 pixels RGB565 (4 octets) → 2 pixels gris (2 octets).
     * On lit mot par mot et on réécrit les octets bas. */
    volatile uint32_t *sdram = (volatile uint32_t *)buf_addr;
    uint32_t n_words = total / 2;

    for (uint32_t i = 0; i < n_words; i++) {
        uint32_t word = sdram[i];
        uint8_t g0 = rgb565_to_gray8((uint16_t)(word & 0xFFFF));
        uint8_t g1 = rgb565_to_gray8((uint16_t)(word >> 16));
        /* Réécrit: 2 octets gris dans les 16 bits bas, 0 dans les hauts */
        sdram[i] = (uint32_t)g1 << 8 | g0;
    }

    return total;
}
