/* ============================================================================
 *  de2115_hal.h — HAL (Hardware Abstraction Layer) pour DE2-115 + PicoRV32
 *
 *  Fonctions :
 *    - HMI : LEDs, 7-seg, boutons, switches
 *    - UART : système (460800) + app (115200)
 *    - I2C : master + slave
 *    - SPI : master + slave
 *    - DMA : SDRAM↔SD, SDRAM↔BRAM, SDRAM↔SDRAM, image VGA
 *    - IRQ : enable/disable/clear + timers
 *    - SD card : read sectors
 * ==========================================================================*/
#ifndef DE2115_HAL_H
#define DE2115_HAL_H

#include <stdint.h>
#include <stdbool.h>
#include "de2115_regs.h"

/* ===================== HMI ===================== */
void hmi_init(void);
void hex_write(uint32_t value);              /* affiche 32 bits en hex sur HEX0-7 */
uint32_t hex_read(void);
void ledr_write(uint32_t mask);             /* 18 LEDs rouges */
void ledg_write(uint32_t mask);             /* 9 LEDs vertes */
uint32_t key_read(void);                     /* 4 boutons, actif bas */
uint32_t sw_read(void);                      /* 18 switches */
uint32_t key_edge_read(void);                /* fronts descendants latchés */
void key_edge_clear(uint32_t mask);
void key_irq_enable(bool en);

/* ===================== UART ===================== */
/* UART système 460800 bauds */
void uart_sys_init(void);
void uart_sys_putc(char c);
void uart_sys_puts(const char *s);
void uart_sys_puthex(uint32_t v);
int  uart_sys_getc(void);                     /* bloquant, -1 si timeout optionnel */
bool uart_sys_rx_ready(void);

/* UART app 115200 bauds */
void uart_app_init(uint32_t baud);
void uart_app_putc(char c);
void uart_app_puts(const char *s);
bool uart_app_rx_ready(void);
uint8_t uart_app_getc(void);

/* ===================== I2C ===================== */
/* Master */
void i2c_master_init(void);
bool i2c_master_write(uint8_t slave_addr, uint8_t reg, uint8_t data);
uint8_t i2c_master_read(uint8_t slave_addr, uint8_t reg);
bool i2c_master_write_block(uint8_t slave_addr, const uint8_t *data, uint32_t len);

/* Slave (périphérique) */
void i2c_slave_init(uint8_t addr);
void i2c_slave_set_tx(uint8_t data);
uint8_t i2c_slave_get_rx(void);
bool i2c_slave_rx_valid(void);

/* ===================== SPI ===================== */
/* Master */
void spi_master_init(uint8_t clock_div);
uint8_t spi_master_transfer(uint8_t data);
void spi_master_write(const uint8_t *data, uint32_t len);
void spi_master_read(uint8_t *buf, uint32_t len);

/* Slave (périphérique) */
void spi_slave_set_tx(uint8_t data);
uint8_t spi_slave_get_rx(void);
bool spi_slave_rx_valid(void);

/* ===================== DMA ===================== */
/* Configurer et lancer un transfert simple */
void dma_transfer(uint32_t src, uint32_t dst, uint32_t len,
                  uint8_t src_type, uint8_t dst_type);

/* Chaîne de descripteurs */
void dma_chain(dma_desc_t *descs, uint32_t count);

/* Attendre fin DMA (polling) */
void dma_wait_done(void);
bool dma_is_busy(void);
uint32_t dma_progress(void);

/* Helpers spécialisés */
void dma_sdram_to_sdram(uint32_t src, uint32_t dst, uint32_t len);
void dma_sdram_to_sdcard(uint32_t sdram_addr, uint32_t sd_block, uint32_t len);
void dma_sdcard_to_sdram(uint32_t sd_block, uint32_t sdram_addr, uint32_t len);
void dma_sdram_to_bram(uint32_t sdram_addr, uint32_t bram_base, uint32_t len);
void dma_bram_to_sdram(uint32_t bram_base, uint32_t sdram_addr, uint32_t len);

/* Image VGA : SDRAM → SRAM (frame buffer) */
void dma_image_to_vga(uint32_t sdram_addr, uint32_t pixels);

/* ===================== IRQ ===================== */
void irq_init(void);
void irq_enable(uint32_t irq_num);           /* activer une ligne */
void irq_disable(uint32_t irq_num);
void irq_clear(uint32_t irq_num);
uint32_t irq_status(void);
void irq_enable_all(uint32_t mask);

/* ===================== Timers ===================== */
void timer_init(uint8_t n, uint32_t compare, bool auto_reload);
void timer_start(uint8_t n);
void timer_stop(uint8_t n);
uint32_t timer_value(uint8_t n);
void timer_set_compare(uint8_t n, uint32_t val);

/* ===================== USB Device (CY7C67200) ===================== */
/* Communication avec un PC via USB (mode device, pas host).
 * Le CY7C67200 est connecté au FPGA via l'interface HPI 16 bits.
 * Le PC voit la DE2-115 comme un périphérique USB (ex: port série CDC
 * ou périphérique custom selon le firmware chargé dans le CY7C67200).
 */
void usb_init(void);                          /* init CY7C67200 + firmware device */
bool usb_is_connected(void);                  /* PC connecté ? */
void usb_send(uint8_t byte);                  /* envoyer 1 octet au PC */
void usb_send_buf(const uint8_t *buf, uint32_t len);  /* envoyer un bloc */
bool usb_rx_ready(void);                      /* données reçues du PC ? */
uint8_t usb_recv(void);                       /* lire 1 octet du PC */
uint32_t usb_recv_buf(uint8_t *buf, uint32_t max_len); /* lire un bloc */
uint32_t usb_rx_count(void);                  /* nombre d'octets reçus */
void usb_putc(char c);
void usb_puts(const char *s);
void usb_puthex(uint32_t v);

/* ===================== LCD 16x2 (HD44780) ===================== */
/* LCD 2 lignes × 16 caractères sur DE2-115.
 * Ligne 0 : positions 0-15, Ligne 1 : positions 0x40-0x4F (ou 16-31 en logique).
 */
void lcd_init(void);                         /* init HD44780 : 8 bits, 2 lignes, display ON */
void lcd_clear(void);                        /* effacer l'écran */
void lcd_home(void);                         /* curseur en haut à gauche */
void lcd_set_cursor(uint8_t col, uint8_t row); /* position (col 0-15, row 0-1) */
void lcd_putc(char c);                        /* écrire 1 caractère à la position courante */
void lcd_puts(const char *s);                /* écrire une chaîne */
void lcd_puts_at(uint8_t col, uint8_t row, const char *s); /* chaîne à une position */
void lcd_puthex(uint32_t v);                  /* afficher un hex 8 digits */
void lcd_printf(const char *fmt, ...);       /* mini printf (optionnel) */

/* ===================== SD Card ===================== */
bool sd_init(void);
void sd_read_sectors(uint32_t sector, uint32_t count, uint32_t sdram_dst);
void sd_read_to_sdram(uint32_t sector, uint32_t count, void *dst);

/* ===================== Caméra D5M — capture SDRAM double buffer ===================== */
/* Initialise le moteur de capture (résolution par défaut 1280x960) */
void cam_init(uint16_t width, uint16_t height);

/* Demande une image dans le buffer 1 ou 2 (1=buf0, 2=buf1).
 * Déclenche la capture et bloque jusqu'à frame_done.
 * Retourne l'adresse SDRAM du buffer contenant l'image. */
uint32_t cam_request_image(uint8_t buffer_num);

/* Attend que la trame en cours soit terminée (polling status) */
void cam_wait_frame_done(void);

/* Convertit un pixel RGB565 en niveau de gris 8 bits (formule luminosité) */
uint8_t rgb565_to_gray8(uint16_t rgb565);

/* Compte les pixels dont le niveau de gris > threshold dans un buffer SDRAM.
 * buffer_num: 1 ou 2. threshold: défaut 128.
 * Retourne le nombre de pixels "bruyants". */
uint32_t cam_count_noise_pixels(uint8_t buffer_num, uint8_t threshold);

/* Affiche un compteur 16 bits sur HEX0-HEX3 (4 afficheurs, en hex) */
void hex_write4(uint16_t value);

/* ===================== Delay ===================== */
void delay_us(uint32_t us);                  /* ~50 MHz */
void delay_ms(uint32_t ms);

#endif /* DE2115_HAL_H */
