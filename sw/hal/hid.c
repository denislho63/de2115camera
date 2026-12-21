/* ============================================================================
 *  hid.c — Gestionnaire simple clavier (buffer) + souris (position absolue)
 * ==========================================================================*/
#include "hid.h"

/* ===================== Clavier ===================== */

static kbd_event_t kbd_buf[KBD_BUF_SIZE];
static volatile uint8_t kbd_head, kbd_tail;   /* head=écrit, tail=lu */

static void kbd_push(uint8_t code, uint8_t pressed) {
    uint8_t h = kbd_head;
    uint8_t n = (uint8_t)((h + 1) & (KBD_BUF_SIZE - 1));
    if (n == kbd_tail) return;          /* plein : on jette le plus ancien */
    kbd_buf[h].code    = code;
    kbd_buf[h].pressed = pressed;
    kbd_head = n;
}

int kbd_poll(void) {
    int added = 0, b;
    uint8_t ext = 0, brk = 0;           /* préfixes 0xE0 / 0xF0 */
    while ((b = ps2_read(PS2_CH_KB)) >= 0) {
        if (b == 0xE0) { ext = 1; continue; }
        if (b == 0xF0) { brk = 1; continue; }
        kbd_push(ext ? (uint8_t)(b | 0x80) : (uint8_t)b, brk ? 0 : 1);
        added++;
        ext = 0; brk = 0;
    }
    return added;
}

int kbd_get(kbd_event_t *ev) {
    if (kbd_tail == kbd_head) return -1;
    ev->code    = kbd_buf[kbd_tail].code;
    ev->pressed = kbd_buf[kbd_tail].pressed;
    kbd_tail = (uint8_t)((kbd_tail + 1) & (KBD_BUF_SIZE - 1));
    return 0;
}

/* Scancode set 2 (make) -> ASCII, touches simples */
static char sc2_to_ascii(uint8_t code) {
    switch (code) {
        case 0x1C: return 'a'; case 0x32: return 'b'; case 0x21: return 'c';
        case 0x23: return 'd'; case 0x24: return 'e'; case 0x2B: return 'f';
        case 0x34: return 'g'; case 0x33: return 'h'; case 0x43: return 'i';
        case 0x3B: return 'j'; case 0x42: return 'k'; case 0x4B: return 'l';
        case 0x3A: return 'm'; case 0x31: return 'n'; case 0x44: return 'o';
        case 0x4D: return 'p'; case 0x15: return 'q'; case 0x2D: return 'r';
        case 0x1B: return 's'; case 0x2C: return 't'; case 0x3C: return 'u';
        case 0x2A: return 'v'; case 0x1D: return 'w'; case 0x22: return 'x';
        case 0x35: return 'y'; case 0x1A: return 'z';
        case 0x45: return '0';
        case 0x16: return '1'; case 0x1E: return '2'; case 0x26: return '3';
        case 0x25: return '4'; case 0x2E: return '5'; case 0x36: return '6';
        case 0x3D: return '7'; case 0x3E: return '8'; case 0x46: return '9';
        case 0x29: return ' ';  case 0x5A: return '\n';
        case 0x66: return '\b'; case 0x76: return 27;   /* esc */
        default:   return 0;
    }
}

int kbd_getchar(void) {
    kbd_event_t ev;
    if (kbd_get(&ev) != 0) return -1;
    if (!ev.pressed) return -2;              /* on ne garde que les appuis */
    if (ev.code & 0x80) {                       /* touche étendue 0xE0 */
        switch (ev.code & 0x7F) {
            case 0x75: return KBD_ARROW_UP;
            case 0x72: return KBD_ARROW_DOWN;
            case 0x6B: return KBD_ARROW_LEFT;
            case 0x74: return KBD_ARROW_RIGHT;
            default:   return -2;
        }
    }
    char c = sc2_to_ascii(ev.code);
    return c ? (int)(uint8_t)c : -2;
}

/* ===================== Souris ===================== */

static int16_t  mouse_x, mouse_y;
static uint8_t  mouse_btn;

void mouse_poll(void) {
    /* assemble les paquets 3 octets, synchro sur bit3 du 1er octet */
    for (;;) {
        if (ps2_rx_count(PS2_CH_MS) == 0) return;
        int v0 = ps2_read(PS2_CH_MS);
        if (v0 < 0) return;
        if ((v0 & 0x08) == 0) continue;          /* pas un début de paquet : on jette */
        if (ps2_rx_count(PS2_CH_MS) < 2) return; /* paquet incomplet : attendre */
        int v1 = ps2_read(PS2_CH_MS);
        int v2 = ps2_read(PS2_CH_MS);
        mouse_btn  = (uint8_t)(v0 & 0x07);
        mouse_x   += (int8_t)v1;
        mouse_y   -= (int8_t)v2;                  /* y écran vers le bas */
        if (mouse_x < 0) mouse_x = 0;
        if (mouse_x > 639) mouse_x = 639;
        if (mouse_y < 0) mouse_y = 0;
        if (mouse_y > 479) mouse_y = 479;
    }
}

void mouse_get(int16_t *x, int16_t *y, uint8_t *buttons) {
    mouse_poll();
    *x = mouse_x; *y = mouse_y; *buttons = mouse_btn;
}

/* ===================== Init ===================== */

void hid_init(void) {
    kbd_head = kbd_tail = 0;
    mouse_x = 320; mouse_y = 240; mouse_btn = 0;
    ps2_init();          /* RX + IRQ sur clavier et souris */
    ps2_mouse_init();  /* 0xFF reset + 0xF4 enable reporting */
}
