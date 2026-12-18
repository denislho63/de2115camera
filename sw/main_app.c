/* ============================================================================
 *  main.c — Application bootée depuis SD Card
 *  Envoie aussi des logs sur l'UART système 460800 bauds.
 *  "Image" sera envoyé lors du transfert d'image (VGA).
 * ==========================================================================*/

#include <stdint.h>

#define GPIO_OUT    (*(volatile uint32_t *)0x20000000)
#define SEG7        (*(volatile uint32_t *)0x20000008)
#define UART_SYS    (*(volatile uint32_t *)0x20000300)  /* 460800 bauds */
#define UART_STAT   (*(volatile uint32_t *)0x20000304)

static void sys_putc(char c) {
    while (UART_STAT & 0x2) { }  /* attendre !tx_busy */
    UART_SYS = (uint8_t)c;
}
static void sys_puts(const char *s) { while (*s) sys_putc(*s++); }

static void delay(volatile uint32_t n) { while (n--) __asm__ volatile("nop"); }

int main(void) {
    sys_puts("App\n");   /* l'application démarre */

    uint32_t i = 0;
    while (1) {
        GPIO_OUT = (1u << (i % 9));
        SEG7 = i;
        if ((i & 0xFFFFF) == 0) {
            sys_puts("tick\n");
        }
        i++;
        delay(1000000);
    }
    return 0;
}
