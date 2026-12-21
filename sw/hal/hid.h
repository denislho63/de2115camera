/* ============================================================================
 *  hid.h — Gestionnaire simple clavier + souris (au-dessus de ps2.h)
 *
 *  Clavier : buffer circulaire de KBD_BUF_SIZE événements (scancode set 2,
 *  make/break, flag extended 0xE0). kbd_getchar() fait la traduction ASCII
 *  des touches simples (lettres, chiffres, espace, enter, backspace, esc,
 *  flèches -> KBD_ARROW_*).
 *
 *  Souris : position ABSOLUE 0..639 x 0..479 (accumulation dx/dy, y inversé),
 *  boutons bit0=G bit1=D bit2=M. Paquets 3 octets, synchro sur bit3 du 1er.
 * ==========================================================================*/
#ifndef DE2115_HID_H
#define DE2115_HID_H

#include <stdint.h>
#include "ps2.h"

#define KBD_BUF_SIZE  16

/* Événement clavier : code = scancode set 2 (0x80|code si touche étendue 0xE0) */
typedef struct {
    uint8_t code;
    uint8_t pressed;   /* 1 = make (appui), 0 = break (relâchement) */
} kbd_event_t;

/* Codes flèches (touches étendues) rendus par kbd_getchar() */
#define KBD_ARROW_UP    0x81
#define KBD_ARROW_DOWN  0x82
#define KBD_ARROW_LEFT  0x83
#define KBD_ARROW_RIGHT 0x84

/* Init PS/2 (RX+IRQ sur les 2 canaux) + reset souris + reporting on. */
void hid_init(void);

/* ---- Clavier ---- */
/* Lit toute la FIFO PS/2 clavier et pousse les événements dans le buffer.
 * Retourne le nombre d'événements ajoutés. */
int  kbd_poll(void);

/* Pop un événement : 0 si OK, -1 si buffer vide. */
int  kbd_get(kbd_event_t *ev);

/* Pop un caractère ASCII (ou KBD_ARROW_*) : -1 si rien, -2 si touche non mappée. */
int  kbd_getchar(void);

/* ---- Souris ---- */
/* Lit les paquets souris disponibles et met à jour la position absolue. */
void mouse_poll(void);

/* Position absolue + boutons (bit0=G, bit1=D, bit2=M). */
void mouse_get(int16_t *x, int16_t *y, uint8_t *buttons);

#endif /* DE2115_HID_H */
