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
│   ├── HAL.md          ← Doc HAL : API complète
│   └── LOGIC_ANALYZER.md ← Doc analyseur logique 16 voies (VALIDÉ)
├── hw/                 ← Modules Verilog (~30 fichiers)
│   ├── DE2115camera.v  ← Top-level Quartus (wrapper: ports + PLL + reset + soc_core)
│   ├── soc_core.v      ← Cœur SoC (CPU + bus + tous les périphériques)
│   ├── bus/            ← bus_arbiter.v (FSM handshake), addr_decoder.v
│   ├── bram/           ← bram_blocks.v (4×8KB en M9K)
│   ├── common/         ← bram_32k.v (32KB M9K), seg7_dec.v, soc_pll.v, reset_sync.v, clignotant_1hz.v
│   ├── dma/            ← dma_engine.v, dma_sram_fill.v
│   ├── hmi/            ← hmi_periph.v (7-seg, LED, KEY, SW)
│   ├── irq/            ← irq_controller.v (32 IRQ + 4 timers)
│   ├── jtag/           ← jtag_tap.v, jtag_dtm.v, riscv_debug_module.v
│   ├── lcd/            ← lcd_hd44780.v (LCD 16×2)
│   ├── periph/         ← uart_sys.v, uart_periph.v, i2c_*, spi_*, gpio.v
│   ├── sdcard/         ← sd_boot_reader.v, sdcard_spi.v
│   ├── sdram/          ← sdram_controller.v, sdram_init.v, sdram_bus_if.v (IS42S16160 @100MHz)
│   ├── sram/           ← sram_interface.v (frame buffer VGA + accès CPU)
│   ├── usb/            ← usb_device_cy7c67200.v (CY7C67200 HPI)
│   ├── vga/            ← vga_controller.v
│   ├── camera/         ← d5m_controller.v, ccd_capture.v, raw2rgb.v, d5m_i2c_config.v (OV5640)
│   ├── logic_analyzer.v ← Acquisition 16 voies 1024×16b @ 0x2000_0900 (VALIDÉ)
│   └── la_config.v     ← Configuration LA (signaux sondés) — édité à la main, PAS dans le .qsf
│   ├── boot_b0..3.hex  ← BRAM 32k initialisée avec le bootloader (généré par sw/build.cmd)
│   └── ip/picorv32/    ← cloner : git clone https://github.com/YosysHQ/picorv32.git
├── sw/
│   ├── build.cmd       ← Script de compilation automatique (cmd.exe Windows, autonome)
│   ├── bin2hex.ps1     ← Conversion firmware.bin → boot_b0..3.hex (PowerShell)
│   ├── linker.ld       ← Linker script (BRAM 32K @ 0x0, stack top 0x7FF0)
│   ├── bootloader.S    ← Boot SD (2Mo, marqueur) + UART fallback + tests mémoire + 7-seg
│   ├── main.c          ← App demo HAL
│   ├── main_app.c      ← App bootée depuis SD
│   └── hal/            ← de2115_regs.h, de2115_hal.h/.c, graphics.h/.c, font8x8.h/.c
└── tools/
    ├── make_sd_image.py   ← Image SD 2Mo + marqueur boot
    └── uart_prog.py         ← Programmation UART 460800 bauds
```

## 5. Memory Map (répartition mémoire complète)

| Adresse | Taille | Périphérique | Accès CPU | Test boot |
|---|---|---|---|---|
| `0x0000_0000` | 32 KB | **BRAM interne** (code bootloader + stack) | ✅ | `test_bram()` → `E` si KO |
| `0x1000_0000` | 16 MB | **SDRAM** (code app + data + images) | ✅ via contrôleur 100 MHz | `test_sdram()` → `D` si KO |
| `0x2000_0000` | 32 B | HMI (HEX, LEDR, LEDG, KEY, SW) | ✅ | — |
| `0x2000_0010` | 16 B | UART app (115200, GPIO[35:34]) | ✅ | — |
| `0x2000_0020-5F` | 64 B | I2C M/S, SPI M/S | ✅ | — |
| `0x2000_0060` | 64 B | DMA engine (4 canaux) | ✅ | — |
| `0x2000_00B0` | 16 B | DMA VGA (SDRAM→SRAM) | ✅ | — |
| `0x2000_0200` | 32 B | SD boot reader | ✅ | — |
| `0x2000_0300` | 16 B | UART système 460800 | ✅ | — |
| `0x2000_0400` | 128 B | IRQ controller + 4 timers | ✅ | — |
| `0x2000_0500` | 32 B | USB device CY7C67200 | ✅ | — |
| `0x2000_0600` | 16 B | LCD HD44780 16×2 | ✅ | — |
| `0x2000_0700` | 256 B | Caméra D5M OV5640 (config + capture engine) | ✅ | IRQ frame_done |
| `0x2000_0900` | 32 B | **Analyseur logique 16 voies** (CTRL/STATUS/COUNT/TRIG/IDX/DATA) | ✅ | voir `docs/LOGIC_ANALYZER.md` |
| `0x2000_0720` | CTRL/STATUS/W/H/BUF0/BUF1/TIMER/FRAME_CNT (capture engine) | ✅ | double buffer SDRAM |
| `0x4000_0000` | 32 KB | 4 blocs BRAM 8KB (DMA rapide) | ✅ | — |
| `0x5000_0000` | 1 MB | **SRAM** (frame buffer VGA + CPU) | ✅ muxé avec DMA VGA | `test_sram()` → `A` si KO |
| `0x6000_0000` | 16 MB | **Flash** Intel 28F128J3 (fallback boot) | ✅ 4 octets/mot 32 bits | boot étape `4` |

**Stack** : `0x0000_7FF0` (haut de la BRAM 32k, pas en SDRAM).

## 6. Chaîne de compilation RISC-V (Windows)

### Installation
Toolchain xPack installée dans :
```
C:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin\
```
Compilateur : `riscv-none-elf-gcc` 14.2.0 (xPack GNU RISC-V Embedded GCC)

### Build automatique (recommandé)
```cmd
cd C:\de2-115\DE2-115_v.3.0.6_SystemCD\DE2_115_demonstrations\DE2_115_RISCV_PROJECT\sw
build.cmd
```
Le script fait :
1. `riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -O2 -nostdlib -T linker.ld bootloader.S -o firmware.elf`
2. `riscv-none-elf-objcopy -O binary firmware.elf firmware.bin`
3. `bin2hex.ps1` → génère `hw/boot_b0..3.hex` (BRAM 32k, 8192 mots × 4 bancs)
4. Affiche le désassemblage

### Build manuel
```cmd
set PATH=C:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin;%PATH%
cd sw\
riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -O2 -g -nostdlib -T linker.ld bootloader.S -o firmware.elf
riscv-none-elf-objcopy -O binary firmware.elf firmware.bin
powershell -File bin2hex.ps1 -BinFile firmware.bin -HwDir ..\hw
```

### Compilation Quartus + programmation
```cmd
cd hw\
quartus_sh --flow compile DE2115camera
quartus_pgm -c "USB-Blaster" -m JTAG -o "p;DE2115camera.sof"
```

## 7. Séquence de boot (bootloader.S)

Affichage 7-seg (HEX0) + délai 1s entre chaque étape :

| HEX0 | Étape | Description |
|---|---|---|
| `1` | RiscV démarré | CPU OK, BRAM lue |
| `E` | Erreur BRAM | test_bram() KO → boucle infinie |
| `A` | Erreur SRAM | test_sram() KO → boucle infinie |
| `D` | Erreur SDRAM | test_sdram() KO → continue quand même |
| `2` | Chargement SDCard | SW[0]=1 et SD OK, lit 2 Mo → SDRAM |
| `3` | Chargement UART | SW[0]=0 ou pas de SD, attend `PROG?` sur UART 460800 (timeout 2s) |
| `4` | Chargement Flash | Timeout UART 2s → cherche marqueur en flash @ 0x6000_0000 → copie 64 Ko → SDRAM |
| `5` | Jump to application | Saut vers `0x1000_0000` |

**Sélection boot** : `SW[0]=1` → tentative SD, `SW[0]=0` → UART (2s) → Flash → reset.
**Ordre de fallback** : SD → UART (2s timeout) → Flash → reset.
**Auto-test** : `SW[2]=1` ou `KEY[1]` enfoncée au boot → bypass SD/UART/Flash → boucle auto-test caméra (capture 640×480 → compte pixels gris>128 → HEX0-3 + VGA ligne0 `C=…`, ligne1 `F=…`) jusqu'à relâchement. ✅ Broches D5M ajoutées au QSF. Papier noir/blanc = test rapide. **VGA requis pour ce test** (affichage C=/F= + copie buffer caméra SDRAM→SRAM).
**Analyseur logique** : `SW[3]=1` ou `KEY[2]` maintenue au boot (≥3 s après reset) → mode LA monocoup : chaque appui sur `KEY[2]` = acquisition + chronogramme VGA (16 voies, bandes blanches, couleurs bleu/rouge/vert/noir, étiquettes 0-F des 2 côtés, liste des noms en haut à droite). ✅ **VALIDÉ par l'utilisateur le 2026-12-20** — voir `docs/LOGIC_ANALYZER.md`.

UART système (460800 bauds) : `RiscV\n` → `SDCard\n`/`PROG?\n` → `SDRAM\n` → `Jump\n`

## 8. Tests en cours (2026-12-20)

- ✅ **Analyseur logique 16 voies VALIDÉ** (2026-12-20) : acquisition 1024×16b @ 6,25 MHz, rendu VGA monocoup (KEY[2]), bandes blanches, signaux colorés, fronts exacts. Doc : `docs/LOGIC_ANALYZER.md`.

- ✅ **VGA validé** : boot = `hex 1` → `vga_clear_screen(black)` → `hex 2` (1s) → readback SRAM[0] sur HEX → `vga_puts("Starting")` vert ligne 0. 3 bugs corrigés :
  1. `soc_core.v` : pont SRAM 32↔16 bits (un mot CPU = 2 accès sys LO+GAP+HI, impulsion `sram_ready` unique) — avant, seul le mot bas était écrit → bandes verticales 1px
  2. `sram_interface.v` : front CDC corrigé (`req_sync[0] & ~req_sync[1]`, `ack_sync[0] & ~ack_sync[1]`) — avant, aucun accès sys ne démarrait → CPU bloqué sur 1er `sw` SRAM
  3. `bootloader.S` : `font_lut` réindexée (0-9, A-F=10-15, sp=16, S..g=17-23)
- ✅ CPU démarre, BRAM OK (affiche `1`)
- ✅ `call`/`ret` OK (bus_arbiter FSM corrigé, latence BRAM gérée)
- ✅ **test_sram() OK** — bus_arbiter attend `bus_ready`, sram_interface latch+gel VGA
- ✅ **test_sdram() OK** — vrai ALTPLL (100MHz + DRAM_CLK -3ns), CDC par toggle, `bus_ready` connecté à `sdram_ready`
- ✅ **Séquence boot OK** : `1` → tests → `3` (UART) si SW[0]=0 → timeout 2s → `4` (flash) → `5` (jump)
- ✅ **Délais calibrés** : `delay_1s` = 4,17M iter × 12 cycles ≈ 1s à 50 MHz (bus_arbiter = 4 cycles/instr)
- ✅ Détection absence carte SD : SW[0]=0 → saute SD, va direct en UART
- ✅ Fallback flash : timeout UART 2s → cherche marqueur @ 0x6000_0000 → copie SDRAM → jump
- ⬜ Boot UART end-to-end (envoi marqueur + 64 Ko → SDRAM → jump `5`)
- ⬜ Boot SD end-to-end (avec carte SD insérée)

## 9. Points d'attention / décisions prises

- **PicoRV32** avec `PROGADDR_RESET=0x0000_0000`, `STACKADDR=0x0000_7FF0` (BRAM, pas SDRAM)
- **bus_arbiter** : FSM IDLE→REQ→WAIT→DONE, `cpu_ready` uniquement quand rdata valide (latence BRAM=1 cycle)
- **BRAM en M9K** : 4 bancs 8 bits nommés séparément pour inférence automatique
- **Boot SD sans FAT** : dump raw 2 Mo + marqueur 32 octets
- **Fallback UART** 460800 bauds
- **Clignotant 1 Hz** indépendant sur LEDG[8] (`hw/common/clignotant_1hz.v`)
- **UART sys 460800** séparée de l'UART app 115200

## 10. Ressources FPGA utilisées (dernier fit)

| Ressource | Utilisé | Total | % |
|---|---|---|---|
| Logic elements | ~10 000 | 114 480 | ~9 % |
| Registres | ~6 000 | 114 480 | ~5 % |
| M9K BRAM | ~788 kbits | 3 981 kbits | ~20 % |
| Pins | 506 | 529 | 96 % |

## 11. Commandes Quartus (depuis hw/)

```cmd
cd hw\
quartus_sh --flow compile DE2115camera         REM map + fit + asm (~40 min)
quartus_map --read_settings_files=on --write_settings_files=off DE2115camera -c DE2115camera
quartus_fit --read_settings_files=off --write_settings_files=off DE2115camera -c DE2115camera
quartus_asm DE2115camera
quartus_sta DE2115camera -c DE2115camera        REM timing analysis
quartus_pgm -c "USB-Blaster" -m JTAG -o "p;DE2115camera.sof"
```

Le `.sof` est généré dans `hw/` et copié à la racine du projet.

## 12. TODO

- [x] Contrôleur SDRAM réel (`hw/sdram/`)
- [x] Police 8×8 complète (256 glyphes)
- [x] Driver caméra D5M (`hw/camera/`)
- [x] Toolchain RISC-V Windows + build.cmd autonome
- [x] Démarrage 100% BRAM (stack 0x7FF0)
- [x] bus_arbiter FSM avec handshake correct
- [x] **test_sram() OK** — bus_arbiter attend bus_ready, sram_interface latch+gel VGA
- [x] **test_sdram() OK** — vrai ALTPLL, CDC toggle, bus_ready connecté
- [x] **Séquence boot `1`→`3` validée** (SW[0]=0 → UART)
- [x] **Analyseur logique 16 voies validé par l'utilisateur** (SW[3]/KEY[2], rendu VGA)
- [ ] Boot UART end-to-end (marqueur + 64 Ko → SDRAM → `5`)
- [ ] Boot SD end-to-end (SW[0]=1 + carte SD)
- [ ] Firmware CY7C67200 USB CDC
- [ ] Double buffering VGA
- [ ] CI GitHub Actions

## 14. Caméra D5M (OV5640) — capture → SDRAM double buffer

Architecture : D5M → ccd_capture → raw2rgb (grayscale) → `cam_capture_engine` → SDRAM

| Registre | Adresse | Description |
|---|---|---|
| CAM_CTRL | `0x2000_0720` | bit0=start, bit1=SW trigger, bit2=timer on, bit3=GPIO trig on, bit4=single shot |
| CAM_STATUS | `0x2000_0724` | bit0=armed, bit1=busy, bit2=frame_done, bit3=buffer_idx, bit4=GPIO level |
| CAM_WIDTH | `0x2000_0728` | largeur (défaut 1280) |
| CAM_HEIGHT | `0x2000_072C` | hauteur (défaut 960) |
| CAM_BUF0 | `0x2000_0730` | adresse SDRAM buffer 0 (défaut `0x1000_0000`) |
| CAM_BUF1 | `0x2000_0734` | adresse SDRAM buffer 1 (défaut `0x1000_0000 + W*H*2`) |
| CAM_TIMER | `0x2000_0738` | période timer en ms |
| CAM_FRAME_CNT | `0x2000_073C` | compteur trames (RO) |

**Déclenchement** : SW (bit1 CTRL) | GPIO KEY[1] (front) | timer (ms)
**Double buffer** : buf0/buf1 alternés, `buffer_idx` indique le dernier écrit
**IRQ** : `frame_done` → IRQ ligne 23
**SDRAM** : port caméra prioritaire sur bus CPU pendant la capture

## 15. HAL Caméra (module dédié `sw/hal/camera.h` / `camera.c`)

| Fonction | Description |
|---|---|
| `cam_init(w, h)` | Init moteur capture (défaut 1280×960, BUF0=0x1000_0000) |
| `cam_request_image(buf)` | Capture dans buffer 1 ou 2, bloque jusqu'à frame_done, retourne adresse SDRAM |
| `cam_wait_frame_done()` | Polling status jusqu'à fin de trame |
| `rgb565_to_gray8(rgb565)` | Conversion RGB565 → gris 8 bits (Y = 77R+150G+29B >> 8) |
| `cam_count_noise_pixels(buf, threshold)` | Compte pixels gris > threshold (défaut 128) dans le buffer SDRAM |
| `hex_write4(value)` | Affiche 16 bits sur HEX0-HEX3 |

App démo : `sw/cam_demo.c` — capture buffer 1→2 en alternance, compte bruit, affiche HEX0-3.

## 16. Liens utiles

- PicoRV32 : https://github.com/YosysHQ/picorv32
- xPack RISC-V GCC : https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack
- DE2-115 : https://www.terasic.com.tw/cgi-bin/page/archive.pl?Language=English&CategoryNo=139&No=502
- font8x8 : https://github.com/dhepper/font8x8

---

*Dernière mise à jour : 2026-12-20 — Analyseur logique 16 voies validé par l'utilisateur (commit "Logic Analyser validated by user"), doc dédiée `docs/LOGIC_ANALYZER.md`.*

---

## Point d'avancement — debug pipeline caméra (2026-12-20, commit ca2f39d)

### Acquis et validés
- **Handshake SDRAM incassable** : contrôleur avec file d'attente (`*_pend`, `addr_lat` stable pendant l'accès), `sdram_bus_if` émet le toggle sur front montant uniquement + watchdog 400 µs. Plus de blocage CPU.
- **Contrôleur SDRAM row-hit** : PRECHARGE seulement au changement de ligne, ACTIVATE seulement si ligne fermée, plus d'auto-precharge. FIFO caméra 2048. Refresh 7 µs (tREFI).
- **Pont CPU→SRAM** : GAP de 3 cycles (60 ns > période 25 MHz) entre mots bas/haut — plus de perte du front.
- **Échantillonnage D5M sur front MONTANT de PIXLCLK** (comme la démo Terasic de référence) — les données capteur varient enfin avec la scène (voies LA A-C sensibles à la mire).
- **Résolution 640×480 1:1** (le capteur est configuré `VGA_640x480p60` dans `I2C_CCD_Config.v` ; supposer 1280×960 produisait un motif répété 5×). Copie SDRAM→SRAM = memcpy 32 bits. `F=4B000` (trame pleine), `C=` varie de ~0 à 4B00 selon mire.
- **Chemin SRAM→VGA validé** : motif de test (bandes verticales blanc/rouge 64 px + bandes horizontales bleues + diagonales vertes) écrit **directement en SRAM** → image correcte et stable.

### En cours / problème restant
- Avec le **vrai transfert caméra** (données lues en SDRAM pendant la copie), l'image réagit à la mire mais reste instable (bandes qui bougent d'un rafraîchissement à l'autre) → suspect : **lecture SDRAM** (row-hit / handshake) encore imparfaite, ou course résiduelle. Le test motif direct-SRAM étant stable, le pont SRAM/VGA est hors de cause.
- Auto-test caméra : KEY[1] au boot. En ce moment le test pré-remplit BUF0 avec le motif connu (pas de transfert caméra) pour isoler le problème.

### Prochaines étapes
1. Rétablir la vraie copie SDRAM→SRAM et stabiliser la lecture SDRAM (vérifier le row-hit au changement de ligne, ou revenir à auto-precharge si besoin).
2. Valider l'image caméra live (mire blanche/noire/objet) en KEY[1].
3. Remettre à jour docs (HARDWARE/SOFTWARE/HAL/LOGIC_ANALYZER) et pousser "Camera pipeline validated".
