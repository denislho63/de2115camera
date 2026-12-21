# ============================================================================
#  HAL.md — Documentation de la HAL (Hardware Abstraction Layer) C
# ============================================================================

La HAL fournit une interface C de haut niveau pour tous les périphériques
du SoC DE2-115 avec PicoRV32. Elle se compose de 6 fichiers dans `hal/`.

---

## 1. Fichiers

| Fichier | Rôle |
|---|---|
| `de2115_regs.h` | Définitions memory-mapped (adresses, registres, IRQ#, types DMA) |
| `de2115_hal.h` | Prototypes de toutes les fonctions HAL |
| `de2115_hal.c` | Implémentation (~300 lignes) |
| `graphics.h` | API graphique (points, lignes, texte, sprites) |
| `graphics.c` | Implémentation graphique (~250 lignes) |
| `font8x8.h/.c` | Police ASCII 8×8 (256 caractères) |

---

## 2. HMI — Interface Homme-Machine

```c
#include "de2115_hal.h"

hmi_init();                        // init HMI
void hex_write(uint32_t v);        // affiche 32 bits hex sur HEX0-7
uint32_t hex_read(void);
void ledr_write(uint32_t mask);    // 18 LEDs rouges (bit n = LED n)
void ledg_write(uint32_t mask);    // 9 LEDs vertes
uint32_t key_read(void);           // 4 boutons KEY (actif bas, 0=pressé)
uint32_t sw_read(void);            // 18 switches SW
uint32_t key_edge_read(void);      // fronts descendants latchés
key_edge_clear(mask);               // acquitter fronts
void key_irq_enable(bool en);      // activer IRQ edge sur KEY
```

**Exemple :**
```c
hmi_init();
hex_write(0xDEADBEEF);
ledr_write(sw_read());             // LEDs = position des switches
ledg_write(~key_read() & 0xF);     // LED verte = bouton pressé
```

---

## 3. UART

### UART système (460800 bauds, logs boot)

```c
uart_sys_init();
uart_sys_putc('A');
uart_sys_puts("RiscV\n");
uart_sys_puthex(0x1234);          // affiche "0x00001234"
int c = uart_sys_getc();           // bloquant
bool ok = uart_sys_rx_ready();
```

### UART application (configurable)

```c
uart_app_init(115200);             // baud rate configurable
uart_app_puts("log\n");
uint8_t c = uart_app_getc();
```

---

## 4. I2C

### Master

```c
i2c_master_init();
bool ok = i2c_master_write(0x50, 0x10, 0x55);  // slave 0x50, reg 0x10, data
uint8_t v = i2c_master_read(0x50, 0x10);     // lire registre
i2c_master_write_block(0x50, buf, 16);       // bloc de données
```

### Slave (périphérique)

```c
i2c_slave_init(0x50);            // adresse esclave
i2c_slave_set_tx(0xAA);            // byte à envoyer au master
uint8_t r = i2c_slave_get_rx();     // dernier byte reçu
bool valid = i2c_slave_rx_valid();
```

---

## 5. SPI

### Master

```c
spi_master_init(2);               // diviseur clock (2 = 25 MHz)
uint8_t r = spi_master_transfer(0x55);  // full-duplex
spi_master_write(buf, 16);        // écrire bloc
spi_master_read(rbuf, 16);         // lire bloc
```

### Slave (périphérique)

```c
spi_slave_set_tx(0xAA);
uint8_t r = spi_slave_get_rx();
bool valid = spi_slave_rx_valid();
```

---

## 6. DMA — Transferts mémoire (DMA exclusif `dma_xfer` @ `0x2000_00C0`, seul DMA du SoC)

Pendant un transfert, source et cible sont **verrouillées** : tout accès CPU à une
ressource verrouillée est suspendu par le HW (voir `REG_DMA2_LOCKS`, `sw/hal/dma.h`).

```c
// Ops (bits [7:4] de CTRL) : 0 SD->SD · 1 SD->SD RGB565->RGB8 · 2 SD->SD RGB565->gris8
//   3 SD->SRAM · 4 SRAM->SD · 5 SD->BRAM · 6 BRAM->SD · 7 BRAM->SRAM · 8 SRAM->BRAM
int  dma2_start(uint8_t op, uint32_t src, uint32_t dst, uint32_t len); // 0 si lancé
void dma2_wait(void);                    // bloque jusqu'à done/erreur
int  dma2_poll(uint32_t timeout);       // 0 OK, 1 erreur, -1 timeout
void dma2_xfer(uint8_t op, uint32_t src, uint32_t dst, uint32_t len); // bloquant
uint32_t dma2_locks(void);             // REG_DMA2_LOCKS (bit0 sdram, 1 sram, 2 bram, 3 busy, 4 cam)

// Wrappers HAL (de2115_hal.h)
dma_sdram_to_sdram(src, dst, len);
dma_sdram_to_bram(sdram_addr, BRAM0_BASE, len);
dma_bram_to_sdram(BRAM0_BASE, sdram_addr, len);
dma_image_to_vga(sdram_addr, 640*480);   // = op SD->SRAM vers le frame buffer

// ---- Dump UART système 460800 : validation de blocs de données ----
// Protocole : "DUMP <SRC> <addr-hex8> <size-hex8>\n" + 16 octets/ligne en hex
//             + "DUMP END SUM=<somme-hex8>\n". Retour 0 OK, -1 erreur.
int dump_uart_bram(uint32_t bram_addr, uint32_t size);        // dump direct BRAM
int dump_uart_bram_sdram(uint32_t sdram_addr, uint32_t size); // DMA op5 SD->BRAM (paquets 8 Ko) + dump
int dump_uart_bram_sram(uint32_t sram_addr, uint32_t size);     // DMA op8 SRAM->BRAM + dump
```

---

## 7. Interruptions (IRQ) + Timers

```c
irq_init();
irq_enable(IRQ_VGA_VSYNC);         // activer ligne 12
irq_enable(IRQ_TIMER0);
irq_disable(IRQ_UART_SYS_RX);
irq_clear(IRQ_TIMER0);             // acquitter
uint32_t st = irq_status();       // pending
irq_enable_all(0x003FFFFF);        // toutes les IRQ 0-21

// Timers 32 bits (4 canaux)
timer_init(0, 50000000, true);    // timer 0, 1s @ 50MHz, auto-reload
timer_start(0);
timer_stop(0);
uint32_t v = timer_value(0);
timer_set_compare(0, 25000000);     // changer la période
```

### Numéros d'IRQ

| IRQ# | Constante | Source |
|---|---|---|
| 0-3 | IRQ_TIMER0-3 | Timers 32 bits |
| 4-7 | IRQ_GPIO_R0-3 | GPIO front montant |
| 8-11 | IRQ_GPIO_F0-3 | GPIO front descendant |
| 12 | IRQ_VGA_VSYNC | Fin frame VGA → DMA image |
| 13 | IRQ_UART_SYS_RX | RX UART 460800 |
| 14 | IRQ_DMA_DONE | DMA terminé |
| 15 | IRQ_SD | SD card |
| 16-17 | IRQ_I2C_M/S | I2C master/slave |
| 18-19 | IRQ_SPI_M/S | SPI master/slave |
| 20 | IRQ_UART_APP_RX | UART app RX |
| 21 | IRQ_IMAGE | Transfert image terminé |
| 22 | IRQ_USB_DEV | USB device CY7C67200 (RX/TX) |

---

## 7.5 USB Device (CY7C67200) — communication PC

La DE2-115 apparaît comme **périphérique USB** sur le PC (mode device).
Le CY7C67200 est piloté via son interface HPI 16 bits.

```c
usb_init();                        // init CY7C67200 + firmware device
bool ok = usb_is_connected();       // PC connecté ?

// Envoyer au PC
usb_putc('A');
usb_puts("Hello PC!\n");
usb_puthex(0x1234);
usb_send_buf(buf, 64);            // bloc brut

// Recevoir du PC
if (usb_rx_ready()) {
    uint8_t c = usb_recv();
    uint32_t n = usb_recv_buf(rbuf, 256);
}
uint32_t count = usb_rx_count();    // nombre d'octets reçus
```

**IRQ :** `IRQ_USB_DEV` (22) — levée sur réception ou fin d'envoi.

**Côté PC :** selon le firmware chargé dans le CY7C67200 (ex: CDC ACM = port série virtuel, ou custom). Le PC ouvre le port COM (Windows) ou `/dev/ttyACM0` (Linux).

---

## 7.6 LCD 16×2 (HD44780)

Afficheur LCD 2 lignes × 16 caractères. Ligne 0 = colonnes 0-15, ligne 1 = colonnes 0-15 (adressage interne 0x00-0x0F et 0x40-0x4F).

```c
lcd_init();                        // init + clear + display ON
lcd_clear();                       // effacer
lcd_home();                        // curseur (0,0)
lcd_set_cursor(0, 1);             // position (col, row)
lcd_putc('A');                    // 1 caractère
lcd_puts("Hello");                 // chaîne à la position courante
lcd_puts_at(0, 0, "RISC-V");      // chaîne à (col=0, row=0)
lcd_puts_at(0, 1, "READY");        // ligne 1
lcd_puthex(0xDEADBEEF);            // 8 chiffres hex
```

**Exemple typique :**
```c
lcd_init();
lcd_puts_at(0, 0, "DE2-115 RISC-V");
lcd_puts_at(0, 1, "IP: 192.168.1");
```

---

## 8. SD Card

```c
if (sd_init()) {                              // détection avec timeout
    sd_read_to_sdram(0, 4096, (void*)SDRAM_BASE);  // 2 Mo → SDRAM
    sd_read_sectors(100, 8, SDRAM_BASE + 0x1000); // secteurs spécifiques
}
```

---

## 9. Graphics (frame buffer VGA 640×480 RGB565)

```c
#include "graphics.h"

gfx_init();
gfx_clear(COLOR_BLACK);

// Points et lignes
gfx_putpixel(x, y, COLOR_RED);
gfx_draw_line(x0, y0, x1, y1, COLOR_GREEN);     // Bresenham
gfx_draw_rect(x, y, w, h, COLOR_BLUE);           // contour
gfx_fill_rect(x, y, w, h, COLOR_YELLOW);         // plein

// Texte 8×8
gfx_draw_text(10, 10, "Hello!", COLOR_WHITE, COLOR_BLACK);
gfx_draw_char(x, y, 'A', COLOR_CYAN, COLOR_BLACK);

// Sprites
sprite_t spr = { 16, 16, data };
gfx_draw_sprite(x, y, &spr);
gfx_draw_sprite_clip(x, y, &spr);                // avec clipping

// Image caméra → rectangle écran (depuis SDRAM)
gfx_blit_camera_image(cam_img_sdram, dst_x, dst_y, w, h);

// Copie rapide bloc interne FB
gfx_copy_block(sx, sy, dx, dy, w, h);

// DMA image SDRAM → SRAM (sur vsync)
gfx_dma_image_to_fb(SDRAM_BASE + offset, 640*480);
```

### Couleurs prédéfinies

```c
COLOR_BLACK  COLOR_WHITE  COLOR_RED    COLOR_GREEN
COLOR_BLUE   COLOR_YELLOW COLOR_CYAN   COLOR_MAGENTA
RGB565(r,g,b)   // macro custom (r,g,b sur 8 bits)
```

---

## 10. Caméra D5M (OV5640)

```c
#include "de2115_regs.h"

// Initialise la caméra (SCCB config 640×480 RAW)
void cam_init(void) {
    REG_CAM_CTRL = 0x02;            // soft reset
    for (volatile int i = 0; i < 100000; i++);
    REG_CAM_CTRL = 0x00;
    REG_CAM_WIDTH  = 640;
    REG_CAM_HEIGHT = 480;
    REG_CAM_FRAME_ADDR = SDRAM_BASE + 0x100000;  // frame buffer en SDRAM
    // Lance l'init SCCB (bit0 de REG_CAM_I2C_CTRL)
    REG_CAM_I2C_CTRL = 0x01;
    while (!(REG_CAM_STATUS & 0x04)); // attendre init_done
}

// Démarre la capture (free-running)
void cam_start(void) {
    REG_CAM_CTRL = 0x01;            // bit0 = start_capture
}

// Capture un snapshot (1 trame)
uint32_t cam_snapshot(void) {
    REG_CAM_CTRL = 0x04;            // bit2 = snapshot
    while (!(REG_CAM_STATUS & 0x02)); // attendre frame_done
    return REG_CAM_FRAME_CNT;
}

uint32_t cam_frame_count(void) { return REG_CAM_FRAME_CNT; }
uint32_t cam_line_count(void)  { return REG_CAM_LINE_CNT; }
```

---

## 11. Exemple complet

```c
#include "de2115_hal.h"
#include "graphics.h"

int main(void) {
    hmi_init();
    uart_sys_init();
    irq_init();
    gfx_init();

    uart_sys_puts("Boot OK\n");
    hex_write(0xC0FFEE);

    // Dessiner
    gfx_fill_rect(0, 0, 640, 480, COLOR_BLUE);
    gfx_draw_text(100, 100, "DE2-115 RISC-V", COLOR_WHITE, COLOR_BLUE);
    gfx_draw_rect(50, 50, 200, 100, COLOR_RED);

    // Charger image SD
    if (sd_init()) {
        sd_read_to_sdram(0, 4096, (void*)SDRAM_BASE);
        gfx_blit_camera_image((uint16_t*)SDRAM_BASE, 160, 120, 320, 240);
    }

    // Activer IRQ vsync pour double buffering
    irq_enable(IRQ_VGA_VSYNC);
    while (1) __asm__ volatile("wfi");
}
```

---

## 11. Compilation de la HAL

```bash
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -O2 -g -nostdlib \
    -T linker.ld startup.S main.c \
    hal/de2115_hal.c hal/graphics.c hal/font8x8.c \
    -o firmware.elf
```
