/* ============================================================================
 *  cam_demo.c — Démo caméra D5M : capture image, compte pixels bruyants, affiche
 *
 *  Séquence :
 *    1. Initialise le moteur caméra (1280x960)
 *    2. Boucle infinie :
 *       a. Demande une image dans le buffer 1 (SW trigger)
 *       b. Compte les pixels avec niveau de gris > 128
 *       c. Affiche le compte sur HEX0-HEX3
 *       d. Demande une image dans le buffer 2
 *       e. Compte les pixels > 128
 *       f. Affiche sur HEX0-HEX3
 * ==========================================================================*/

#include "hal/de2115_hal.h"
#include "hal/camera.h"

int main(void) {
    uart_sys_init();
    uart_sys_puts("CamDemo\n");

    /* Init HMI */
    hmi_init();
    hex_write(0);

    /* Init caméra capture engine */
    cam_init(CAM_DEFAULT_WIDTH, CAM_DEFAULT_HEIGHT);
    uart_sys_puts("CamInit\n");

    uint8_t buf = CAM_BUF_1;

    while (1) {
        /* Capture dans le buffer courant (1 ou 2) */
        uint32_t addr = cam_request_image(buf);
        uart_sys_puts("Captured buf=");
        uart_sys_puthex(buf);
        uart_sys_puts(" addr=");
        uart_sys_puthex(addr);
        uart_sys_putc('\n');

        /* Compte pixels bruyants (gris > 128) */
        uint32_t noise = cam_count_noise_pixels(buf, CAM_DEFAULT_THRESHOLD);

        /* Affiche sur HEX0-HEX3 (4 afficheurs, hex) */
        hex_write4((uint16_t)(noise & 0xFFFF));

        uart_sys_puts("Noise=");
        uart_sys_puthex(noise);
        uart_sys_putc('\n');

        /* Alterne buffer 1 ↔ 2 */
        buf = (buf == CAM_BUF_1) ? CAM_BUF_2 : CAM_BUF_1;

        /* Petit délai entre deux captures */
        delay_ms(100);
    }

    return 0;
}
