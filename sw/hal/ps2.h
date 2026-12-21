/* ============================================================================
 *  ps2.h — HAL hôte PS/2 dual DE2-115 (clavier PS2_CLK/DAT, souris PS2_CLK2/DAT2)
 *
 *  RX : chaque trame 11 bits reçue (front descendant de CLK) est validée
 *  (start/stop/parité) puis poussée dans une FIFO 16 octets par canal.
 *  TX : envoi d'un octet de commande (init souris 0xFF/0xF4, LEDs clavier...).
 *  IRQ 24 (IRQ_PS2) levée quand un octet entre dans une FIFO (si irq_en).
 * ==========================================================================*/
#ifndef DE2115_PS2_H
#define DE2115_PS2_H

#include <stdint.h>
#include "de2115_regs.h"

#define PS2_CH_KEYBOARD  PS2_CH_KB
#define PS2_CH_MOUSE     PS2_CH_MS

/* Active RX (+IRQ) sur les deux canaux. */
void ps2_init(void);

/* Active RX sur un canal (sans IRQ). */
void ps2_rx_enable(uint8_t ch);

/* Lit un octet reçu : -1 si FIFO vide, sinon 0..255. */
int  ps2_read(uint8_t ch);

/* Nombre d'octets dans la FIFO RX. */
uint32_t ps2_rx_count(uint8_t ch);

/* Envoie un octet de commande au périphérique (bloquant jusqu'à tx_busy=0).
 * Retourne 0 si envoyé, -1 si busy. */
int  ps2_send(uint8_t ch, uint8_t byte);

/* Souris : reset (0xFF) puis autorise le reporting (0xF4). */
void ps2_mouse_init(void);

/* Lit un paquet souris 3 octets (stream mode) : -1 si incomplet.
 * b[0]=boutons, b[1]=dx, b[2]=dy (signés). */
int  ps2_mouse_packet(int8_t b[3]);

#endif /* DE2115_PS2_H */
