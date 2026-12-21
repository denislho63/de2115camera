# ============================================================================
#  SOFTWARE.md — Documentation Software du projet DE2-115 RISC-V
# ============================================================================

## 1. Architecture logicielle

```
┌─────────────────────────────────────────┐
│           Application (main.c)         │
│    utilise la HAL (de2115_hal.h)        │
│    + graphics (graphics.h)              │
├─────────────────────────────────────────┤
│              HAL (hal/*.c)              │
│  HMI | UART | I2C | SPI | DMA | IRQ     │
├─────────────────────────────────────────┤
│         Bootloader (bootloader.S)       │
│  SD card raw OU UART fallback (PROG?)   │
├─────────────────────────────────────────┤
│      PicoRV32 (picorv32.v) — hardware    │
└─────────────────────────────────────────┘
```

---

## 2. Bootloader (sw/boot/bootloader.S)

### Séquence de démarrage

```
Reset → ROM @ 0x0
  │
  ├─ 0. Modes test prioritaires (bypass SD/UART/Flash) :
  │    ├─ SW[2]=1 ou KEY[1] maintenu  → auto-test caméra (boucle infinie)
  │    └─ SW[3]=1 ou KEY[2] maintenu (≥3 s) → analyseur logique (KEY[2] = nouvelle acquisition)
  │
  ├─ 1. "RiscV\n"  (UART sys 460800)
  │
  ├─ 2. Tente SD card (timeout 100ms)
  │    ├─ OK  → "SDCard\n" → lit 2 Mo (4096 secteurs) → SDRAM
  │    │        → "SDRAM\n" → cherche marqueur → memmove → "Jump\n" → jr 0x1000_0000
  │    └─ KO  → "PROG?\n" → boucle de commandes UART (timeout 2 s sur la 1ère,
  │         puis attente indéfinie ; timeout initial seul → fallback flash)
  │         ├─ '#' → protocole v2 de chargement appli (voir ci-dessous)
  │         ├─ 'T' → autotest complet + séquence caméra (tools/autotest_check.py)
  │         └─ 'C' → séquence caméra seule
```

### Protocole v2 de chargement UART (commande '#', 460800 bauds)

```
PC → carte : '#' + marqueur 32 o + len u32 LE + crc32(payload) u32 LE
carte → PC : "READY\n"            (ou "ERR LEN\n" si len==0 ou > 64 Ko)
PC → carte : payload (len octets, ≤ 64 Ko) → SDRAM @ 0x1000_0020
carte → PC : "SDRAM\n" puis "CRC OK\n" + "Jump\n" → jr 0x1000_0000
             (si CRC faux : "CRC KO\n", retour au prompt PROG?)
```
CRC32 = zlib.crc32 (poly 0xEDB88320 réfléchi), identique au `crc32_update()` du bootloader.

### Marqueur (32 octets exacts)

```
###RISCV_STARTUP_BOOT_ENTRY###=>
```

### Outils PC

| Outil | Usage |
|---|---|
| `tools/make_sd_image.py` | Crée image SD 2 Mo : `python make_sd_image.py app.bin -o sd.img` |
| `tools/uart_prog.py` | Charge l'appli via UART (protocole v2, CRC vérifié) : `python uart_prog.py app.bin --port COM3` |
| `tools/autotest_check.py` | Validation auto : `python autotest_check.py --port COM3 [--prog] [--app main.bin]` |

### Logs UART système (460800 bauds)

```
RiscV       ← CPU démarre en ROM
SDCard      ← SD détectée (ou PROG? si absente)
SDRAM       ← 2 Mo copiés en SDRAM
Jump        ← avant le saut
App         ← application démarre
VGA         ← IRQ vsync (transfert image)
DMA         ← IRQ DMA done
Image       ← IRQ image terminée
```

---

## 3. Application (sw/main_hal.c)

Point d'entrée après boot. Utilise la HAL pour :

```c
int main(void) {
    hmi_init();
    uart_sys_init();
    irq_init();

    // Charger image SD → SDRAM → SRAM (VGA)
    if (sd_init())
        sd_read_to_sdram(0, 4096, (void*)SDRAM_BASE);
    gfx_dma_image_to_fb(SDRAM_BASE, 640*480);

    // Boucle principale avec WFI
    irq_enable(IRQ_VGA_VSYNC);
    while (1) __asm__ volatile("wfi");
}
```

### Handler d'interruptions

```c
void __attribute__((interrupt)) irq_handler(void) {
    uint32_t pending = irq_status();
    for (int i = 0; i < 32; i++) {
        if (pending & (1u << i)) {
            irq_clear(i);
            switch (i) {
                case IRQ_VGA_VSYNC:  gfx_dma_image_to_fb(next_img, 640*480); break;
                case IRQ_UART_SYS_RX: handle_rx(); break;
                case IRQ_TIMER0:     on_timer(); break;
                // ...
            }
        }
    }
}
```

---

## 4. Compilation

### 4.1 Toolchain

```bash
# Installation
sudo apt install gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf

# Ou build from source : https://github.com/riscv-collab/riscv-gnu-toolchain
```

### 4.2 Build standard

```bash
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 \
    -O2 -g -nostdlib -nostartfiles \
    -T linker.ld \
    startup.S main.c hal/*.c \
    -o firmware.elf

riscv64-unknown-elf-objcopy -O binary firmware.elf firmware.bin
riscv64-unknown-elf-objdump -d firmware.elf > firmware.lst
```

### 4.3 Linker script (linker.ld)

```ld
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
    bram (rwx) : ORIGIN = 0x00000000, LENGTH = 32K
    sdram (rwx) : ORIGIN = 0x10000000, LENGTH = 16M
}
SECTIONS {
    .text : { *(.text.startup) *(.text*) *(.rodata*) } > bram
    .data : { __global_pointer$ = . + 0x800; *(.data*) *(.sdata*) } > bram
    .bss  : { __bss_start = .; *(.bss*) *(COMMON) __bss_end = .; } > bram
}
```

---

## 5. Debug JTAG (OpenOCD + GDB)

### 5.1 Configuration OpenOCD

```tcl
# openocd_de2115.cfg
interface altera_usb_blaster
transport select jtag
adapter speed 1000
jtag newtap riscv cpu -irlen 5 -expected-id 0x00000001
target create riscv.riscv riscv -chain-position riscv.cpu
```

### 5.2 Commandes GDB

```gdb
(gdb) target remote :3333
(gdb) load                  # upload firmware via JTAG
(gdb) break main
(gdb) continue
(gdb) step                  # pas à pas
(gdb) print variable
(gdb) x/16xw 0x10000000     # dump mémoire SDRAM
(gdb) set *(uint32_t*)0x20000000 = 0xFF  # écrire GPIO (LEDs)
```

---

## 6. Fichiers software

| Répertoire | Contenu |
|---|---|
| `sw/boot/` | bootloader.S (SD + UART fallback) |
| `sw/app/` | main.c (application) |
| `sw/` | main_hal.c (demo HAL) |
| `tools/` | make_sd_image.py, uart_prog.py (protocole v2), autotest_check.py, de2115.py (API pilotable par Vibe — voir skill `.vibe/skills/de2115-card/`) |
| `hal/` | de2115_regs.h, de2115_hal.h/.c, graphics.h/.c, font8x8.h/.c |
