/* ============================================================================
 *  ps2.c — HAL hôte PS/2 dual (hw/periph/ps2_host.v @ 0x2000_00E0)
 * ==========================================================================*/
#include "ps2.h"

void ps2_rx_enable(uint8_t ch) {
    REG_PS2_CTRL(ch) = PS2_CTRL_RX_EN | PS2_CTRL_IRQ_EN;
}

void ps2_init(void) {
    ps2_rx_enable(PS2_CH_KB);
    ps2_rx_enable(PS2_CH_MS);
}

int ps2_read(uint8_t ch) {
    uint32_t v = REG_PS2_RX(ch);
    return (v == 0xFFFFFFFFu) ? -1 : (int)(v & 0xFFu);
}

uint32_t ps2_rx_count(uint8_t ch) {
    return (REG_PS2_STATUS(ch) & PS2_STAT_RX_COUNT) >> 8;
}

int ps2_send(uint8_t ch, uint8_t byte) {
    if (REG_PS2_STATUS(ch) & PS2_STAT_TX_BUSY) return -1;
    REG_PS2_TX(ch)   = byte;
    REG_PS2_CTRL(ch) = PS2_CTRL_RX_EN | PS2_CTRL_IRQ_EN | PS2_CTRL_TX_GO;
    while (REG_PS2_STATUS(ch) & PS2_STAT_TX_BUSY) { }
    return 0;
}

void ps2_mouse_init(void) {
    ps2_send(PS2_CH_MS, 0xFF);   /* reset */
    ps2_send(PS2_CH_MS, 0xF4);   /* enable data reporting (stream mode) */
}

int ps2_mouse_packet(int8_t b[3]) {
    if (ps2_rx_count(PS2_CH_MS) < 3) return -1;
    uint32_t s = REG_PS2_STATUS(PS2_CH_MS);
    (void)s;
    /* paquet 3 octets aligné sur bit 7 du 1er octet (bit0=1 en stream mode) */
    int v0 = ps2_read(PS2_CH_MS);
    if (v0 < 0 || (v0 & 0x08) == 0) {   /* bit3 toujours à 1 dans un paquet souris */
        /* octet perdu : on resynchronise en le jetant */
        return -1;
    }
    int v1 = ps2_read(PS2_CH_MS);
    int v2 = ps2_read(PS2_CH_MS);
    if (v1 < 0 || v2 < 0) return -1;
    b[0] = (int8_t)v0;
    b[1] = (int8_t)v1;
    b[2] = (int8_t)v2;
    return 0;
}
