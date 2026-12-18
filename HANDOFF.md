# ============================================================================
#  HANDOFF.md — Contexte de reprise du projet DE2-115 RISC-V
#  Lire ce fichier en premier pour reprendre le projet rapidement.
# ============================================================================

## 1. Dépôt GitHub

- **URL** : https://github.com/denislho63/de2115camera.git
- **Branche** : `main`
- **Dernier commit** : voir `git log --oneline -1`
- **Push** : `git push origin main` (depuis `DE2_115_RISCV_PROJECT/`)

## 2. Emplacement local du projet

```
C:\de2-115\DE2-115_v.3.0.6_SystemCD\DE2_115_demonstrations\DE2_115_RISCV_PROJECT\
```

> Chemin Git Bash : `/c/de2-115/DE2-115_v.3.0.6_SystemCD/DE2_115_demonstrations/DE2_115_RISCV_PROJECT`

## 3. Architecture en une ligne

**PicoRV32 (RV32IM, 50 MHz)** sur **Terasic DE2-115** (Cyclone IV E EP4CE115F29C7) avec :
BRAM 64KB (code + 4 blocs 8KB) + SDRAM 32MB + SRAM 1MB (VGA FB) + VGA 640×480 +
DMA (SDRAM↔SD↔BRAM↔SRAM) + IRQ 32 lignes + JTAG debug + UART/I2C/SPI/LCD/USB/SD/HMI.

## 4. Structure du dépôt

```
DE2_115_RISCV_PROJECT/
├── HANDOFF.md          ← CE FICHIER (contexte de reprise)
├── README.md           ← Vue d'ensemble + quickstart
├── docs/
│   ├── HARDWARE.md     ← Doc HW : modules, broches, PLL, ressources
│   ├── SOFTWARE.md     ← Doc SW : bootloader, build, OpenOCD/GDB
│   └── HAL.md          ← Doc HAL : API complète
├── hw/                 ← 22 modules Verilog
│   ├── bus/            ← bus_arbiter.v, addr_decoder.v
│   ├── bram/           ← bram_blocks.v (4×8KB)
│   ├── dma/            ← dma_engine.v, dma_sram_fill.v
│   ├── hmi/            ← hmi_periph.v (7-seg, LED, KEY, SW)
│   ├── irq/            ← irq_controller.v (32 IRQ + 4 timers)
│   ├── jtag/           ← jtag_tap.v, jtag_dtm.v, riscv_debug_module.v
│   ├── lcd/            ← lcd_hd44780.v (LCD 16×2)
│   ├── periph/         ← uart_sys.v, uart_periph.v, i2c_*, spi_*, gpio.v
│   ├── sdcard/         ← sd_boot_reader.v, sdcard_spi.v
│   ├── sdram/          ← sdram_controller.v (IS42S16160 32Mo @100MHz), sdram_bus_if.v (CDC 50↔100MHz)
│   ├── sram/           ← sram_interface.v (frame buffer VGA)
│   ├── usb/            ← usb_device_cy7c67200.v (CY7C67200 HPI)
│   ├── vga/            ← vga_controller.v, de2_115_riscv_vga_sram.v
│   ├── camera/         ← d5m_controller.v, ccd_capture.v, raw2rgb.v, d5m_i2c_config.v (OV5640 5MP)
│   └── ip/picorv32/    ← cloner : git clone https://github.com/YosysHQ/picorv32.git
├── sw/
│   ├── bootloader.S    ← Boot SD (2Mo, marqueur) + UART fallback "PROG?"
│   ├── main.c          ← App demo HAL
│   ├── main_app.c      ← App bootée depuis SD
│   └── hal/            ← de2115_regs.h, de2115_hal.h/.c, graphics.h/.c, font8x8.h/.c
└── tools/
    ├── make_sd_image.py   ← Image SD 2Mo + marqueur boot
    └── uart_prog.py         ← Programmation UART 460800 bauds
```

## 5. Memory Map (rappel rapide)

| Adresse | Périphérique |
|---|---|
| `0x0000_0000` | BRAM 32KB (code bootloader) |
| `0x1000_0000` | SDRAM 16MB (code app + data + images) |
| `0x2000_0000` | HMI (HEX, LEDR, LEDG, KEY, SW, edge) |
| `0x2000_0010` | UART app (115200) |
| `0x2000_0020-5F` | I2C M/S, SPI M/S |
| `0x2000_0060` | DMA engine (4 canaux, descripteurs chaînés) |
| `0x2000_00B0` | DMA VGA (SDRAM→SRAM fill) |
| `0x2000_0200` | SD boot reader |
| `0x2000_0300` | UART système 460800 bauds |
| `0x2000_0400` | IRQ controller + 4 timers 32 bits |
| `0x2000_0500` | USB device CY7C67200 |
| `0x2000_0600` | LCD HD44780 16×2 |
| `0x2000_0700` | Caméra D5M OV5640 (ctrl + SCCB) |
| `0x4000_0000` | 4 blocs BRAM 8KB (0x4000_0000, 2000, 4000, 6000) |
| `0x5000_0000` | SRAM frame buffer VGA (mappée) |

## 6. Commandes essentielles

### Build firmware
```bash
cd sw/
riscv64-unknown-elf-gcc -march=rv32im -mabi=ilp32 -O2 -g -nostdlib \
    -T linker.ld bootloader.S main.c hal/*.c -o firmware.elf
riscv64-unknown-elf-objcopy -O binary firmware.elf firmware.bin
```

### Boot SD card
```bash
python tools/make_sd_image.py firmware.bin -o sd.img
sudo dd if=sd.img of=/dev/sdX bs=512 conv=fsync
```

### Boot UART (sans SD)
```bash
python tools/uart_prog.py firmware.bin --port /dev/ttyUSB0
picocom -b 460800 /dev/ttyUSB0    # logs: RiscV / SDCard|PROG? / SDRAM / Jump
```

### Debug JTAG
```bash
openocd -f openocd_de2115.cfg &
riscv64-unknown-elf-gdb firmware.elf
  (gdb) target remote :3333
  (gdb) load
  (gdb) break main
  (gdb) continue
```

### Git
```bash
cd "DE2_115_RISCV_PROJECT"
git add -A
git commit -m "message"
git push origin main
```

## 7. Séquence de boot (bootloader.S)

1. `"RiscV\n"` sur UART sys
2. Tente SD → OK : `"SDCard\n"` → lit 2Mo → `"SDRAM\n"` → cherche marqueur `###RISCV_STARTUP_BOOT_ENTRY###=>` (32 octets) → memmove 32 octets → `"Jump\n"` → `jr 0x1000_0000`
3. KO : `"PROG?\n"` → attend 1er octet UART → si `#` : reçoit marqueur + 64Ko → SDRAM → jump ; sinon reset

## 8. Points d'attention / décisions prises

- **PicoRV32** choisi (pas SERV) pour fréquence 50-80 MHz sur Cyclone IV
- **Boot SD sans FAT** : dump raw 2 Mo + marqueur 32 octets (lisible sur PC avec dd)
- **Fallback UART** à 460800 bauds pour programmation sans SD card
- **SRAM dédiée au VGA** (pas de refresh, accès 25 MHz continu)
- **DMA prioritaire sur CPU** dans l'arbitre bus
- **IRQ 12 = VGA vsync** → moment idéal pour DMA image suivante SDRAM→SRAM
- **4 blocs BRAM 8KB** réservés pour buffers rapides DMA (traitement image, audio...)
- **UART sys 460800** séparée de l'UART app 115200 (logs boot vs logs app)
- **CY7C67200 en mode DEVICE** (pas host) via HPI 16 bits

## 9. Ressources FPGA utilisées

| Ressource | Utilisé | Total | % |
|---|---|---|---|
| LUTs | ~6 600 | 114 480 | 5,8 % |
| M9K BRAM | ~80 | 432 | 18 % |

## 10. Prochaines étapes possibles (TODO)

- [x] Implémenter le vrai contrôleur SDRAM (`hw/sdram/sdram_controller.v` — IS42S16160 32Mo @100MHz + CDC)
- [ ] Connecter le top-level complet (tous les modules dans un seul .v)
- [ ] Firmware CY7C67200 pour USB CDC (port série virtuel côté PC)
- [x] Police 8x8 complète (`font8x8.c` — 256 glyphes, domaine public dhepper/font8x8)
- [ ] Double buffering VGA (2 frame buffers en SRAM, swap sur vsync)
- [x] Driver caméra D5M complet (`hw/camera/` — CCD_Capture + RAW2RGB + I2C/SCCB config OV5640)
- [ ] Tests unitaires HAL (simulation Verilator ou QEMU riscv32)
- [ ] CI GitHub Actions (build RISC-V + lint Verilog)

## 11. Liens utiles

- PicoRV32 : https://github.com/YosysHQ/picorv32
- RISC-V Debug Spec : https://riscv.org/wp-content/uploads/2024/12/riscv-debug-release.pdf
- DE2-115 : https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=139&No=502
- OpenOCD RISC-V : https://github.com/riscv-collab/riscv-openocd
- font8x8 : https://github.com/dhepper/font8x8

---

*Dernière mise à jour : 2025-12-19 — Ajout contrôleur SDRAM, police 8x8 complète (256 glyphes), driver caméra D5M (OV5640)*
