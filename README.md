# ============================================================================
#  DE2-115 RISC-V Project — Documentation Principale
#  SoC complet avec PicoRV32 sur Terasic DE2-115 (Cyclone IV E)
# ============================================================================

Projet complet d'un **System-on-Chip (SoC)** open-source sur la carte
**Terasic DE2-115**, centré autour d'un cœur **RISC-V PicoRV32 (RV32IM)**.

---

## 1. Vue d'ensemble

```
┌──────────────────────────────────────────────────────────────────────┐
│                         DE2-115 (EP4CE115F29C7)                         │
│  ┌─────────────┐  ┌─────────┐  ┌─────────┐  ┌─────────────────┐ │
│  │   PicoRV32   │  │  BRAM   │  │  SDRAM  │  │   SRAM (VGA FB) │  │
│  │   RV32IM     │  │  32+32KB│  │  32 MB  │  │    1 MB         │  │
│  │  @ 50 MHz    │  │ code+   │  │ données │  │  640×480×16b    │  │
│  │              │  │ blocs   │  │ + boot  │  │                 │  │
│  └──────┬──────┘  └─────────┘  └────┬────┘  └─────────────────┘ │
│         │                              │                            │
│  ┌──────┴──────────────────────────────┴──────────────────────────┐  │
│  │                    Bus système 32 bits + Arbitre CPU/DMA       │  │
│  │  ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐    │  │
│  │  │ HMI │ │UART │ │ I2C │ │ SPI │ │ DMA │ │ IRQ │ │ VGA │ │SD│    │  │
│  │  │LEDs │ │sys  │ │M/S  │ │M/S  │ │4ch  │ │32   │ │     │ │  │    │  │
│  │  │7seg │ │460k │ │     │ │     │ │     │ │IRQ  │ │     │ │  │    │  │
│  │  │KEY  │ │UART │ │     │ │     │ │     │ │timers│ │     │ │  │    │  │
│  │  │SW   │ │app  │ │     │ │     │ │     │ │     │ │     │ │  │    │  │
│  │  └──┬──┘ └─────┘ └─────┘ └─────┘ └─────┘ └─────┘ └─────┘    │  │
│  └─────┼────────────────────────────────────────────────────────┘  │
│        │ JTAG Debug (OpenOCD/GDB)                                   │
│  ┌─────┴─────┐                                                     │
│  │  Caméra   │  D5M 5MP → SDRAM (frame buffer)                     │
│  │  JTAG TAP │  Programmation + debug RISC-V                        │
│  └───────────┘                                                     │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 2. Caractéristiques principales

| Domaine | Fonctionnalités |
|---|---|
| **CPU** | PicoRV32 RV32IM, 50 MHz, ~2500 LUTs, licence ISC |
| **Boot** | ROM BRAM → SD card raw (2 Mo, marqueur 32 octets) ou UART fallback (`PROG?`) |
| **Mémoire** | BRAM 64 KB (code + 4 blocs 8 KB) + SDRAM 32 MB + SRAM 1 MB (VGA) |
| **Affichage** | VGA 640×480@60Hz, frame buffer SRAM, DMA SDRAM→SRAM |
| **HMI** | 8× 7-seg, 18 LEDR, 9 LEDG, 4 KEY (edge IRQ), 18 SW, **LCD 16×2** |
| **Com.** | UART sys 460800, UART app 115200, I2C master+slave, SPI master+slave, SD card SPI, **USB device CY7C67200** |
| **DMA** | 4 canaux, descripteurs chaînés, SDRAM↔SD↔BRAM↔SRAM |
| **IRQ** | 32 lignes : 4 timers 32b, 8 GPIO edge, VGA vsync, UART, DMA, I2C, SPI, SD, Image |
| **Debug** | JTAG TAP + DTM + Debug Module (RISC-V v0.13) + JTAG UART + **Analyseur logique 16 voies** (SW[3]/KEY[2], rendu VGA) |
| **HAL** | ~500 lignes C : HMI, UART, I2C, SPI, DMA, IRQ, timers, SD, graphics |

---

## 3. Structure du projet

```
DE2_115_RISCV_PROJECT/
├── README.md                  ← Ce fichier (vue d'ensemble)
├── docs/
│   ├── HARDWARE.md            ← Documentation hardware détaillée
│   ├── SOFTWARE.md            ← Documentation software/bootloader
│   └── HAL.md                 ← Documentation de la HAL C
├── DE2_115_RISCV_HAL/         ← HAL complète (regs, hal, graphics, font)
├── DE2_115_RISCV_SD_BOOT/     ← Bootloader SD + UART fallback
├── DE2_115_RISCV_JTAG/        ← JTAG debug (TAP, DTM, DM)
├── DE2_115_RISCV_IRQ/         ← Contrôleur d'interruptions
├── DE2_115_RISCV_VGA_SRAM/    ← VGA + SRAM frame buffer + DMA
├── DE2_115_RISCV_DMA_ADV/     ← DMA avancé (SDRAM↔SD↔BRAM)
├── DE2_115_RISCV_SOC_PERIPH/   ← SoC périphériques (UART/I2C/SPI/DMA)
└── DE2_115_RISCV_HMI/         ← HMI (7-seg, LEDs, KEY, SW)
```

---

## 4. Démarrage rapide

### 4.1 Prérequis
```bash
# Toolchain RISC-V
sudo apt install gcc-riscv64-unknown-elf

# OpenOCD pour le debug JTAG
sudo apt install openocd

# PicoRV32
git clone https://github.com/YosysHQ/picorv32.git
```

### 4.2 Build du firmware
```bash
cd DE2_115_RISCV_HAL
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -Os -nostdlib \
    -T linker.ld startup.S sw/main_hal.c hal/de2115_hal.c hal/graphics.c hal/font8x8.c \
    -o firmware.elf
riscv64-unknown-elf-objcopy -O binary firmware.elf firmware.bin
```

### 4.3 Boot via SD card
```bash
python ../DE2_115_RISCV_SD_BOOT/tools/make_sd_image.py firmware.bin -o sd.img
sudo dd if=sd.img of=/dev/sdX bs=512 conv=fsync
```

### 4.4 Boot via UART (sans SD)
```bash
python ../DE2_115_RISCV_SD_BOOT/tools/uart_prog.py firmware.bin --port /dev/ttyUSB0
# Terminal série à 460800 bauds :
picocom -b 460800 /dev/ttyUSB0
# Sortie : RiscV / PROG? / ... / Jump
```

### 4.5 Debug JTAG
```bash
openocd -f ../DE2_115_RISCV_JTAG/sw/openocd_de2115.cfg &
riscv64-unknown-elf-gdb firmware.elf
  (gdb) target remote :3333
  (gdb) load
  (gdb) break main
  (gdb) continue
```

---

## 5. Memory Map global

| Adresse | Taille | Périphérique |
|---|---|---|
| `0x0000_0000` | 32 KB | BRAM code (bootloader) |
| `0x1000_0000` | 16 MB | SDRAM (code app + data + images) |
| `0x2000_0000` | 32 B | HMI (HEX, LED, KEY, SW) |
| `0x2000_0010` | 16 B | UART app |
| `0x2000_0020` | 16 B | I2C master |
| `0x2000_0030` | 16 B | I2C slave |
| `0x2000_0040` | 16 B | SPI master |
| `0x2000_0050` | 16 B | SPI slave |
| `0x2000_0060` | 64 B | DMA (4 canaux) |
| `0x2000_00A0` | 16 B | Timer |
| `0x2000_0200` | 32 B | SD card boot reader |
| `0x2000_0300` | 16 B | UART système 460800 |
| `0x2000_0400` | 128 B | IRQ controller + timers |
| `0x2000_0500` | 32 B | **USB device CY7C67200** (HPI) |
| `0x2000_0600` | 16 B | **LCD 16×2 HD44780** |
| `0x2000_0700` | 256 B | Caméra D5M (config + capture engine) |
| `0x2000_0900` | 32 B | **Analyseur logique 16 voies** (voir `docs/LOGIC_ANALYZER.md`) |
| `0x4000_0000` | 32 KB | 4 blocs BRAM (8 KB chacun) |
| `0x5000_0000` | 1 MB | SRAM frame buffer VGA (mappée) |

---

## 6. Ressources FPGA (EP4CE115F29C7)

| Ressource | Utilisé | Total | % |
|---|---|---|---|
| LUTs | ~5 000 | 114 480 | 4,4 % |
| M9K BRAM | ~80 | 432 | 18 % |
| SDRAM externe | 16 MB | 32 MB | 50 % |
| SRAM externe | 600 KB | 1 MB | 60 % |

---

## 7. Licence

- **PicoRV32** : ISC License (YosysHQ)
- **SERV** : ISC License (olofk)
- **font8x8** : domaine public (Daniel Hepper)
- **Code du projet** : ISC License — utilisation libre pour DE2-115

---

## 8. Références

- [PicoRV32](https://github.com/YosysHQ/picorv32)
- [RISC-V Debug Spec v0.13](https://riscv.org/wp-content/uploads/2024/12/riscv-debug-release.pdf)
- [Terasic DE2-115](https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=139&No=502)
- [OpenOCD](http://openocd.org/)
- [font8x8](https://github.com/dhepper/font8x8)
