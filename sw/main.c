/* ============================================================================
 *  main_hal.c — Demo de la HAL DE2-115 (tous les périphériques)
 * ==========================================================================*/
#include "de2115_hal.h"

int main(void) {
    /* Init HAL */
    hmi_init();
    uart_sys_init();
    uart_app_init(115200);
    irq_init();
    i2c_master_init();
    spi_master_init(2);

    uart_sys_puts("DE2-115 HAL Demo\n");

    /* HMI : afficher un compteur sur les 7 segments */
    uint32_t counter = 0;

    /* Timer 0 : 1 seconde */
    timer_init(0, 50000000, true);
    timer_start(0);
    irq_enable(IRQ_TIMER0);
    irq_enable(IRQ_VGA_VSYNC);
    irq_enable(IRQ_UART_SYS_RX);

    while (1) {
        /* Lire switches → LEDs rouges */
        ledr_write(sw_read());

        /* Lire boutons → LEDs vertes */
        ledg_write(~key_read() & 0xF);

        /* Afficher compteur en hex */
        hex_write(counter);

        /* Log sur UART sys */
        if ((counter & 0xFFFFF) == 0) {
            uart_sys_puts("tick ");
            uart_sys_puthex(counter);
            uart_sys_puts("\n");
        }

        counter++;
        delay_ms(10);
    }
    return 0;
}

/* ---- IRQ handler ---- */
void __attribute__((interrupt)) irq_handler(void) {
    uint32_t pending = irq_status();
    for (int i = 0; i < 32; i++) {
        if (pending & (1u << i)) {
            irq_clear(i);
            switch (i) {
                case IRQ_TIMER0:     uart_sys_puts("T0\n"); break;
                case IRQ_VGA_VSYNC:  uart_sys_puts("VGA\n");
                                      /* DMA image suivante ici */
                                      break;
                case IRQ_UART_SYS_RX: uart_sys_puts("RX\n"); break;
                case IRQ_DMA_DONE:    uart_sys_puts("DMA\n"); break;
                case IRQ_IMAGE:       uart_sys_puts("Image\n"); break;
                default: break;
            }
        }
    }
}
