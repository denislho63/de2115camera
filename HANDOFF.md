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
│   ├── dma/            ← dma_xfer.v (SEUL DMA du SoC, dans le .qsf) ; dma_engine.v/dma_sram_fill.v gardés comme référence, hors .qsf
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
│   ├── startup.S       ← Entrée : sp=0x7FF0, gp, call boot_main
│   ├── bootloader.c    ← Bootloader en C (SD 2Mo/marqueur + UART + flash + tests + VGA 8bpp + autotest + LA)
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
| `0x2000_0060` | 64 B | *libre* (ancien DMA engine retiré) | — | — |
| `0x2000_0080` | 48 B | **VGA_CTRL** : [2:0]=vmode {b3,b2,b1}, [8]=lock SRAM | ✅ | — |
| `0x2000_00B0` | 16 B | *libre* (ancien dma_sram_fill retiré, remplacé par DMA2 op SD→SRAM) | — | — |
| `0x2000_00C0` | 32 B | **DMA exclusif** (dma_xfer, seul DMA) : 9 transferts à locks, blocs 32 o | ✅ | voir §18 |
| `0x2000_00E0` | 32 B | **Hôte PS/2 dual** (clavier+souris) : RX FIFO 16 o/canal + TX commandes | ✅ | voir §19 |
| `0x2000_0200` | 32 B | SD boot reader | ✅ | — |
| `0x2000_0300` | 16 B | UART système 460800 | ✅ | — |
| `0x2000_0400` | 128 B | IRQ controller + 4 timers | ✅ | — |
| `0x2000_0500` | 32 B | USB device CY7C67200 | ✅ | — |
| `0x2000_0600` | 16 B | LCD HD44780 16×2 | ✅ | — |
| `0x2000_0700` | 256 B | Caméra D5M OV5640 (config + capture engine) | ✅ | IRQ frame_done |
| `0x2000_0900` | 32 B | **Analyseur logique 16 voies** (CTRL/STATUS/COUNT/TRIG/IDX/DATA) | ✅ | voir `docs/LOGIC_ANALYZER.md` |
| `0x2000_0720` | CTRL/STATUS/W/H/BUF0/BUF1/TIMER/FRAME_CNT (capture engine) | ✅ | double buffer SDRAM |
| `0x4000_0000` | 32 KB | 4 blocs BRAM 8KB (DMA rapide) | ✅ | — |
| `0x5000_0000` | 1 MB | **SRAM** (frame buffer VGA 8 bpp + CPU) | ✅ muxé avec DMA VGA | `test_sram()` → `A` si KO |

**SRAM découpée en 4 blocs virtuels de 640×480 octets (0x4B000)** : bloc1 `0x5000_0000` (caméra RGB8), bloc2 `0x5004_B000` (gris 8 bits), bloc3 `0x5009_6000` (overlay RGB8, `0xDB`=transparent), bloc4 `0x500E_1000`+ (libre). Voir §17.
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
1. `riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -Os -g -nostdlib -ffunction-sections -fdata-sections -Wl,--gc-sections -T linker.ld startup.S bootloader.c -o firmware.elf`
2. `riscv-none-elf-objcopy -O binary firmware.elf firmware.bin`
3. `bin2hex.ps1` → génère `hw/boot_b0..3.hex` (BRAM 32k, 8192 mots × 4 bancs)
4. Affiche le désassemblage

### Build complet automatique (recommandé)
```cmd
build_all.cmd            REM firmware RISC-V + compilation Quartus (.sof), NE programme PAS
build_all.cmd PROG=1     REM idem + programmation JTAG de la carte (USB-Blaster)
```
Enchaîne `sw\build.cmd` puis `quartus_sh --flow compile DE2115camera` (depuis `hw\`, ~2 min),
copie le `.sof` à la racine du projet, et ne lance `quartus_pgm -c "USB-Blaster" -m JTAG -o "p;DE2115camera.sof"`
que si `PROG=1`. Chemins surchargeables via les variables d'environnement `QUARTUS_BIN`, `TOOLCHAIN`, `CABLE`.

### Build manuel
```cmd
set PATH=C:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin;%PATH%
cd sw\
riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -Os -g -nostdlib -ffunction-sections -fdata-sections -Wl,--gc-sections -T linker.ld startup.S bootloader.c -o firmware.elf
riscv-none-elf-objcopy -O binary firmware.elf firmware.bin
powershell -File bin2hex.ps1 -BinFile firmware.bin -HwDir ..\hw
```

### Compilation Quartus + programmation
```cmd
cd hw\
quartus_sh --flow compile DE2115camera
quartus_pgm -c "USB-Blaster" -m JTAG -o "p;DE2115camera.sof"
```

## 7. Séquence de boot (bootloader.c, 2026-12-21 : réécrit en C)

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
**Suite d'auto-tests** : `SW[4]=1` ou `KEY[3]` enfoncée au boot → 8 tests (mémoires, DMA 9 ops, VGA 8 bpp, LA, HMI) avec rapport VGA + HEX + LEDR/LEDG, sortie par `KEY[0]` — voir §20.

UART système (460800 bauds) : `RiscV\n` → `SDCard\n`/`PROG?\n` → `SDRAM\n` → `Jump\n`.
**Commandes au prompt `PROG?`** (boucle ; timeout 2 s seulement sur la 1ère commande → fallback flash, puis attente indéfinie) : **`#` = charger l'appli (protocole v2)** : `'#' + marqueur 32 o + len u32 LE + crc32 u32 LE` → `READY\n` → payload (≤64 Ko) → `SDRAM\n` → `CRC OK\n`/`CRC KO\n` → `Jump\n` (CRC32 = zlib.crc32, `crc32_update()` côté carte) · **`T` = autotest + caméra** (`autotest_run_ex(0)`, retour au prompt sans KEY[0]) · **`C` = séquence caméra seule** (`autotest_cam()`). Pilotage headless : `tools/autotest_check.py --port COM3 [--prog] [--app main.bin]` ; chargement appli seul : `tools/uart_prog.py app.bin --port COM3`.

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
quartus_sh --flow compile DE2115camera         REM map + fit + asm (~2 min)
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
- [x] **DMA à transferts exclusifs** (dma_xfer @ 0x2000_00C0, locks SDRAM/SRAM/BRAM, blocs 32 o, conversions caméra, gestion conflit caméra) — voir §18
- [ ] Boot UART end-to-end (marqueur + 64 Ko → SDRAM → `5`)
- [ ] Boot SD end-to-end (SW[0]=1 + carte SD)
- [x] **Suite d'auto-tests préparée** (`sw/autotest.c`, SW[4]/KEY[3]) : mémoires + 9 ops DMA + locks + VGA 8 bpp + rendu LA vérifié — voir §20
- [ ] Valider la suite d'auto-tests sur carte (SW[4]=1, PROG=1) : tous les tests doivent passer (LEDG=FF, LEDR=0, HEX=F/FF/0)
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

## 17. VGA 8 bpp — 4 blocs SRAM + overlay + lock (2026-12-21)

Le frame buffer SRAM (1 Mo) est vu comme **4 blocs de 640×480 octets** (1 octet = 1 pixel) :

| Bloc | Adresse CPU | Contenu typique | Format |
|---|---|---|---|
| 1 | `0x5000_0000` – `0x5004_AFFF` | image brute caméra | RGB8 `RRRGGGBB` |
| 2 | `0x5004_B000` – `0x5009_5FFF` | image niveaux de gris | gris 8 bits |
| 3 | `0x5009_6000` – `0x500E_0FFF` | affichage utilisateur (overlay) | RGB8, `0xDB` = transparent |
| 4 | `0x500E_1000` – `0x500F_FFFF` | libre | — |

**Registre `VGA_CTRL` @ `0x2000_0080`** (défaut `0x1` = bloc1 seul) :
- bits [2:0] = `vmode` = {b3, b2, b1} : `001`=bloc1, `010`=bloc2, `100`=bloc3, `101`=bloc1+bloc3, `110`=bloc2+bloc3
- bit 8 = `lock` : SRAM verrouillée → le VGA affiche du **noir** et la SRAM est entièrement rendue au CPU/DMA (`sram_interface` bloque le port VGA).

**Combinaisons** (par groupe de 4 pixels = mot 32 bits) — dans les deux cas c'est l'octet du **bloc 3** (overlay) qui décide :
- 1+3 : si octet bloc3 == `0xDB` → pixel du bloc1 (converti RGB8→VGA), sinon pixel du bloc3.
- 2+3 : si octet bloc3 == `0xDB` → pixel du bloc2 (gris), sinon pixel du bloc3 (RGB8→VGA). *(corrigé le 2026-12-21 : la clé est sur le bloc 3, comme en mode 1+3)*

**HW** : `vga_controller.v` lit la SRAM par mots 16 bits (2 pixels) via un banc circulaire de 8 mots (16 pixels), `SRAM_ADDR` combinatoire (latence 1 cycle) pour tenir 1 mot/cycle en mode combo ; conversions RGB8→VGA (`R={r,r,r[2:1]}`, `G={g,g,g[1:0]}`, `B={b,b,b,b}`) et gris→VGA (R=G=B=Y). `sram_interface.v` a un port `vga_lock`. Le pont CPU 32↔16 bits est inchangé (1 mot CPU = 4 pixels 8 bpp).

✅ **SW migré en 8 bpp** (2026-12-21) : `bootloader.c` (`vga_plot` RMW octet, `vga_w4` pose 4 octets sans read, `vga_putchar` rapide 2 `sw`/ligne via `mask4[]`, `vga_clear_screen` 76800 mots `{c,c,c,c}`, couleurs 8bpp `0xFF/0x1C/0xE0/0x03`) et `sw/hal/graphics.{h,c}` (`gfx_poke32`, `gfx_hline`, `gfx_draw_char` rapide, `FB_BLOC1/2/3`, `rgb565_to_rgb8`). Le motif autotest en **SDRAM reste en RGB565 16 bpp** (données caméra, comptage `rgb565_gray` inchangé).

✅ **Bootloader réécrit en C** (2026-12-21) : `sw/startup.S` (entrée, sp=0x7FF0, `call boot_main`) + `sw/bootloader.c` (~700 lignes, tout le boot : SD/UART/flash, tests mémoire, VGA 8 bpp, autotest caméra, analyseur logique). Compilé en `-Os -nostdlib` → **firmware.bin = 5712 octets** (< 32 Ko BRAM). `sw/build.cmd` compile `startup.S bootloader.c`.

## 18. DMA à transferts exclusifs (dma_xfer, 2026-12-21)

Nouveau moteur `hw/dma/dma_xfer.v` @ **`0x2000_00C0`**, à ports dédiés (SDRAM, SRAM, BRAM) — il ne passe PAS par le bus CPU. Pendant un transfert, **la source et la cible sont verrouillées** (`lock_sdram`/`lock_sram`/`lock_bram`) : tout accès CPU à une ressource verrouillée est **suspendu** (`bus_ready=0` dans `soc_core`) → plus d'accès concurrents, les contrôleurs mémoire n'ont qu'un seul maître.

| Registre | Adresse | Description |
|---|---|---|
| SRC / DST / LEN | `+0x00/+0x04/+0x08` | adresses octets + taille **octets source** (multiple de 8 si conversion) |
| CTRL | `+0x0C` | bit0=start, bit1=irq_en, bits[7:4]=**op** |
| STATUS | `+0x10` | bit0=busy, bit1=done, bit2=error, bit3=wait_cam |
| PROGRESS | `+0x14` | octets source consommés |
| LOCKS | `+0x18` | bit0=SDRAM verrouillée (DMA\|caméra), bit1=SRAM verrouillée (DMA\|VGA lock), bit2=BRAM verrouillée (DMA), bit3=dma_busy, bit4=cam_busy |

**Ops** (bits [7:4]) : `0` SD→SD · `1` SD→SD RGB565→RGB8 · `2` SD→SD RGB565→gris8 · `3` SD→SRAM · `4` SRAM→SD · `5` SD→BRAM · `6` BRAM→SD · `7` BRAM→SRAM · `8` SRAM→BRAM. BRAM = blocs 8 Ko @ `0x4000_0000`. Conversions HW identiques au SW (`RRRGGGBB` = `{r5[4:2],g6[5:3],b5[4:3]}` ; gris Rec.601 `(77R+150G+29B)>>8`). **Accès SDRAM par blocs de 32 octets** (8 mots lus d'un coup en row-hit, puis réécrits). Pendant un transfert SRAM, le **VGA est verrouillé (noir)** automatiquement (`vga_lock_eff = VGA_CTRL[8] | lock_sram`).

**Conflit caméra/SDRAM** : `cam_capture_engine` expose `cam_sdram_busy` (de la demande d'image jusqu'à la fin de l'écriture SDRAM) et bloque tout déclenchement tant que `lock_sdram` est actif ; réciproquement le DMA attend `cam_sdram_busy=0` avant de démarrer un transfert SDRAM (STATUS bit3=wait_cam).

**HAL** : `sw/hal/dma.h/.c` — `dma2_start(op,src,dst,len)`, `dma2_wait()`, `dma2_poll()`, `dma2_locks()`, `dma2_xfer()` ; registres dans `de2115_regs.h` (`DMA2_*`). IRQ 14 = DMA2 done. Wrappers HAL dans `de2115_hal.c` : `dma_sdram_to_sdram`, `dma_sdram_to_bram`, `dma_bram_to_sdram`, `dma_image_to_vga` (= op SD→SRAM), `dma_is_busy/progress/wait_done`.

**DMA1 retiré (2026-12-21)** : `dma_engine.v` (0x2000_0060) et `dma_sram_fill.v` (0x2000_00B0) supprimés du .qsf et de `soc_core` — remplacés par les ops de dma_xfer. Le CPU est désormais le **seul maître du bus** (`bus_arbiter` port DMA tie-off) et la SRAM n'a que 2 maîtres (pont CPU / DMA2). Plages 0x60 et 0xB0 libérées. Fichiers .v conservés hors .qsf comme référence.

**Simplification des contrôleurs mémoire (mono-maître garanti)** : la suspension CPU est étendue à `cam_sdram_busy` (SDRAM verrouillée = DMA **ou** caméra, voir LOCKS bit0) → à chaque instant un seul maître par ressource :
- `sdram_bus_if.v` : ack **diffusé** à tous les ports (`ready=cam_ready=dma_ready=ack_edge`), plus de routage par maître ni de watchdog de réémission (plus d'impulsion perdue) ;
- `sdram_controller.v` : latch direct de la requête (`if (req)`, plus de garde anti-débordement de file) ;
- `bram_blocks.v` : port DMA legacy supprimé, simple mux DMA2 > CPU ;
- `sram_interface.v` inchangé (gel VGA 2 cycles pour le CPU sans lock ; lock DMA → VGA noir, accès sys plein débit). Le row-hit SDRAM (efficacité des blocs 32 o), le refresh et le CDC 50↔100 MHz restent indispensables.

## 19. Hôte PS/2 dual (clavier + souris) — `hw/periph/ps2_host.v` @ `0x2000_00E0`

Broches (déjà dans le .qsf) : **clavier** `PS2_CLK`=G6 / `PS2_DAT`=H5, **souris** `PS2_CLK2`=G5 / `PS2_DAT2`=F5. Lignes open-drain (pull-up carte) : le FPGA ne force que des 0, sinon Z. Câblé top (`DE2115camera.v`) → `soc_core` → `ps2_host` (2 canaux `ps2_channel`).

- **RX (écoute)** : front descendant de CLK (horloge du périphérique 10-16,7 kHz, synchro 2FF @50 MHz) → trame 11 bits (start 0, 8 data LSB-first, parité impaire, stop 1) → FIFO 16 octets/canal. `STATUS` : bit0=rx_valid, bit1=overrun, bit3=frame_err, [15:8]=count. L'IRQ **24 (`IRQ_PS2`)** est levée quand un octet entre (si irq_en).
- **TX (commande)** : `TX_DATA` + `CTRL bit2=tx_go` → inhibit CLK≥100 µs, DAT=0 (RTS), relâche CLK, bits posés sur front montant (échantillonnés sur front descendant), stop, relâche, attente ACK. `STATUS bit2=tx_busy`.

| Registre | Offset canal | Description |
|---|---|---|
| CTRL | ch+0x00 | bit0=rx_en, bit1=irq_en, bit2=tx_go (auto-clear) |
| STATUS | ch+0x04 | bit0=rx_valid, bit1=overrun, bit2=tx_busy, bit3=frame_err, bit4/5=niveaux CLK/DAT, [15:8]=count |
| RX_DATA | ch+0x08 | lecture = pop FIFO (0xFFFFFFFF si vide) |
| TX_DATA | ch+0x0C | octet à envoyer |

Canal 0 = clavier (`PS2_CH_KB`), canal 1 = souris (`PS2_CH_MS`) — bit4 de l'offset. **HAL** `sw/hal/ps2.h/.c` : `ps2_init()`, `ps2_read(ch)` (-1 si vide), `ps2_rx_count(ch)`, `ps2_send(ch,byte)`, `ps2_mouse_init()` (0xFF reset + 0xF4 enable reporting), `ps2_mouse_packet()` (paquet 3 octets). Clavier : scancodes make/break (0xF0). Souris : paquets 3 octets, bit3 du 1er octet toujours à 1 (sync paquet).

**Gestionnaire HID** `sw/hal/hid.h/.c` (au-dessus de ps2) :
- Clavier : `hid_init()`, `kbd_poll()` (lit la FIFO PS/2 → buffer circulaire 16 événements `kbd_event_t{code,pressed}`, préfixes 0xE0/0xF0 gérés), `kbd_get(&ev)`, `kbd_getchar()` (ASCII set 2 : lettres/chiffres/espace/enter/backspace/esc ; flèches étendues → `KBD_ARROW_UP/DOWN/LEFT/RIGHT`, -1 vide, -2 non mappé/relâchement).
- Souris : `mouse_poll()` (assemble les paquets 3 octets avec synchro bit3, accumule dx/dy), `mouse_get(&x,&y,&btn)` — **position absolue clampée 0..639 × 0..479** (y inversé), boutons bit0=G bit1=D bit2=M.
- IRQ 24 à activer côté SW : `REG_IRQ_ENABLE |= (1u<<IRQ_PS2)` ; handler : `REG_IRQ_CLEAR = (1u<<24)` puis vider la FIFO.

## 20. Suite d'auto-tests matériels (2026-12-21) — `sw/autotest.c` + `sw/autotest.h`

**Déclenchement au boot** : `SW[4]=1` ou `KEY[3]` enfoncée → `autotest_run()` (appelé dans `boot_main` après les modes caméra/LA). **Sortie** : appui sur `KEY[0]` → retour au boot normal.

8 tests, exécutés en séquence :

| n° | Test | Contenu |
|---|---|---|
| 0 | `BRAM 32K` | walking-1/0 32 bits + test d'adresse complet 8192 mots |
| 1 | `SRAM 1M` | walking-1 par bloc de 256 Ko + motif LCG sur les 256 Ko mots (1 Mo) avec relecture |
| 2 | `SDRAM 1M` | idem à `0x1080_0000` (hors buffers caméra), 1 Mo LCG |
| 3 | `BRAM blocks` | 4×8 Ko @ `0x4000_0000`, LCG + relecture |
| 4 | `DMA 9 ops` | les 9 ops de `dma_xfer` sur 4096 o : op0 copie SD→SD ; op1/op2 conversions RGB565→RGB8/gris8 vérifiées octet par octet vs formules SW ; op3 SD→SRAM (bloc 4 `0x500E_1000`) ; op4 SRAM→SD ; op5/6 SD↔BRAM0 ; op7 BRAM→SRAM ; op8 SRAM→BRAM1. Pour chaque op : STATUS done, pas d'error, PROGRESS==LEN, et **LOCKS** vus pendant le transfert (SDRAM/SRAM/BRAM + DMA_BUSY selon l'op). |
| 5 | `VGA 8bpp` | motifs écrits dans les 3 blocs (bandes R/V/B/blanc, dégradé gris, overlay 0xDB + rectangle jaune), relecture SRAM échantillonée ; lock VGA (`VGA_CTRL[8]`) vérifié via `REG_DMA2_LOCKS` bit1 ; puis les 5 vmodes {1,2,4,5,6} 400 ms chacun (visuel) ; lock → noir 500 ms ; retour bloc 1 |
| 6 | `LOGIC ANALYZER` | caméra démarrée (`CAM_CTRL=1`, moteur SDRAM désarmé), acquisition LA libre (TRIG=31) : done, COUNT==1024, lecture stable, échantillons diversifiés ; rendu 8 bpp dans le bloc 1 (zone blanche y80..335, séparateurs, bordure, trace 16 voies, étiquettes 0-F) puis **vérification par relecture des pixels** : bordure blanche, séparateurs noirs, fonds de bandes blancs, glyphe "LA" vert, présence de pixels colorés dans le chronogramme |
| 7 | `HMI+TIMER+PS2` | readback LEDR/LEDG/HEX, timer 0 qui avance, PS/2 au repos (CLK=DAT=1, bits 4-5 STATUS, 2 canaux), KEY/SW/IRQ_RAW lisibles |

**Signaux de test** :
- **HEX0** = n° du test en cours ; **HEX1** = statut (`0`=OK, `E`=KO) ; **HEX2-3** = détail (adresse/décalage en échec). En fin : `HEX0=F`, `HEX1=masque pass`, `HEX2-3=masque fail`.
- **LEDR** : bit i allumée pendant le test i ; en fin de suite LEDR = **masque des tests KO** (0 = tout OK). Pendant l'attente DMA, LEDR fait un **chenillard** (activité rapide).
- **LEDG[7:0]** : bit i = test i **OK** (LEDG[8] = clignotant 1 Hz HW, non utilisé).
- **VGA** : rapport texte lignes 0-9 en bloc 1 (`AUTOTEST DE2-115`, une ligne par test `i NOM OK/KO xxxxxxxx`, ligne 9 `END pass=n fail=m ALL OK KEY0=boot`). Le test 6 laisse le chronogramme LA visible sous le rapport (y≥80). Pendant les tests 0-3, `VGA_CTRL=0x100` → écran noir.

**Séquence caméra post-autotest** (`at_camera_demo()` à la fin de `autotest_run()`, avant l'attente KEY[0]) :
1. init SCCB + `CAM_D5M_CTRL=1`, moteur capture 640×480, BUF0=`0x1000_0000` ; capture single-shot (`ENG_CTRL=0x10` puis `0x13`), attente `STATUS bit2=done` → DMA **op1** (RGB565→RGB8 vers scratch SDRAM `0x1090_0000`) puis **op3** (SD→SRAM **bloc 1**) ; `VGA_CTRL=1` (bloc 1 couleur), attente **2 s**, puis **dump UART de l'image complète** : `AT CAM DUMP BLK1` + `dump_uart_bram_sram(FB1, IMG_BYTES)` (DMA op8 SRAM→BRAM par paquets de 8 Ko, envoi hex 16 o/ligne, `DUMP SRAM 50000000 0004B000` … `DUMP END SUM=…`, ~14 s à 460800 ; écran noir pendant le dump car la SRAM est verrouillée) ;
2. nouvelle capture → DMA **op2** (RGB565→gris8) puis **op3** → **bloc 2** ; `VGA_CTRL=2` (gris), attente 2 s, puis **dump** : `AT CAM DUMP BLK2` + `dump_uart_bram_sram(FB2, IMG_BYTES)` (`DUMP SRAM 5004B000 0004B000` …) ;
3. bloc 3 rempli de `0xDB` + 4 lignes de texte (`DE2-115 CAMERA`, `640x480 GRAY 8BPP`, `BLOC2 + BLOC3`, `AUTOTEST DONE`) ; `VGA_CTRL=6` (**blocs 2+3**). La clé `0xDB` est testée sur le **bloc 3** (overlay) : le gris du bloc 2 reste visible à travers, les textes du bloc 3 passent par-dessus.

Lignes UART : `AT CAM START` / `AT CAM CAP1 PIX=<n>` / `AT CAM SHOW BLK1` / `AT CAM DUMP BLK1` + bloc `DUMP SRAM 50000000 0004B000` / `AT CAM CAP2 PIX=<n>` / `AT CAM SHOW BLK2` / `AT CAM DUMP BLK2` + bloc `DUMP SRAM 5004B000 0004B000` / `AT CAM SHOW BLK2+3` / `AT CAM END`.

**Build** : `sw/build.cmd` compile `startup.S bootloader.c autotest.c hal\font8x8.c` → firmware.bin = **16 541 o** (< 32 Ko). Dernier build complet OK (2026-12-21, PROG=0) : 13 515 LE (12 %), 8 025 regs, 506/529 pins, M9K 838 144 bits (21 %), STA 0 erreur, .sof 3 541 721 o.

**Protocole UART (contrôle automatique)** — UART système 460800 bauds @ `0x2000_0300`, lignes ASCII terminées par `\n` :
```
AT START
AT <i> RUN <nom>                                  début test i
AT <i> OK|FAIL <detail-hex8>                      résultat test i
AT <i> STAT HEX=........ LEDR=........ LEDG=.....  état panneau après test i
AT 4 OP=<op> SRC=........ DST=........ LEN=<n>      lancement transfert DMA (test 4)
AT 4 DONE ST=........ LOCKS=........ PROG=........   fin transfert DMA
AT END PASS=<n> FAIL=<n> PASSMASK=........ FAILMASK=........
AT STAT HEX=........ LEDR=........ LEDG=.....       état panneau final
```
Lecture côté PC : port série de l'UART sys (CP2102/FTDI, 460800 8N1), ex. `tools/uart_prog.py` ou un simple `pyserial`. Un script de contrôle peut attendre `AT END` puis parser `FAIL=`/`FAILMASK=` (0 = tout OK). Exemple de flux attendu si tout passe : `AT END PASS=8 FAIL=0 PASSMASK=000000FF FAILMASK=00000000`.

**Dump UART de blocs mémoire** (`sw/hal/dma.h/.c`, UART sys 460800) — pour valider des blocs de données en provenance de la BRAM/SDRAM/SRAM via le DMA :
- `dump_uart_bram(bram_addr, size)` : dump direct d'un bloc BRAM (`0x4000_0000+`) ;
- `dump_uart_bram_sdram(sdram_addr, size)` : DMA op5 SD→BRAM (paquets de 8 Ko en BRAM0..3) + attente + dump ;
- `dump_uart_bram_sram(sram_addr, size)` : idem avec op8 SRAM→BRAM.

Protocole : `DUMP <SRC> <addr-hex8> <size-hex8>\n` + lignes de 16 octets en hex (32 car.) + `DUMP END SUM=<somme hex8>\n`. Retour 0 OK, -1 erreur. Appels de démo dans le test 4 : `dump_uart_bram_sdram(SD_B, 64)` après op0 et `dump_uart_bram(BRAM0_BASE, 64)` après op6.

**Validation automatique headless** : `tools/autotest_check.py` — attend `PROG?` sur l'UART sys (460800), envoie `T`, parse le flux (`AT …`, `DUMP …`), vérifie 8/8 tests OK + `AT END FAIL=0 FAILMASK=0` + les 2 dumps d'images 640×480 (SUM vérifiée), sauve `cam_color.ppm` (bloc 1 RGB8→RGB24) et `cam_gray.pgm` (bloc 2) dans `--outdir`, exit 0/1 (CI). Options : `--prog`, `--app main.bin` (charge l'appli ensuite, protocole v2), `--json report.json`, `--simulate FICHIER` (test du parser hors carte, validé avec flux synthétique OK/KO). Usage : `python tools/autotest_check.py --port COM3 [--prog]`.

**Pilotable par Vibe** : `tools/de2115.py` = API importable (`de2115.program()`, `de2115.autotest(port=...) -> report dict`, `de2115.load_app_file(...)`, `de2115.probe(...)`) + CLI (`python tools/de2115.py autotest --port COM3 --json r.json`). Testée hors carte via `--simulate` (rapport dict + JSON vérifiés). Le skill Vibe `.vibe/skills/de2115-card/SKILL.md` documente tout ça (`/reload` pour le charger dans la session).

## 21. Fix instabilité VGA (2026-12-21, commit suivant 32732c2)

**Symptôme** : lignes décalées + écran qui défile vers le bas en boucle (wrap par le haut).
**Cause** : `hw/sram/sram_interface.v` — à chaque accès sys (CPU/DMA) pendant l'affichage, `vga_data_valid` ne passait à 0 qu'au dernier cycle de l'accès : le contrôleur VGA pushait un mot périmé (doublon) puis avançait → décalage d'un mot (2 px) par accès sys, cumulé = 320 mots/ligne = 1 ligne → défilement continu pendant les écritures CPU (textes, clear, images).
**Fix** : `vga_data_valid <= 0` dès le début de l'accès sys (`req_pulse_vga`), maintenue à 0 pendant tout l'accès sys + 1 cycle de garde (`sys_tail`) après la fin ; le contrôleur réémet alors la même adresse et récupère le bon mot (chemin « mot perdu » existant). Le VGA 8 bpp est stable après ce fix.

**Symptôme résiduel** (2026-12-21, 21:2x) : plus de décalage horizontal, mais défilement vertical continu (wrap par le haut).
**Cause** : `hw/vga/vga_controller.v` — wrap du séquenceur de lecture : `if (rd_x <= 636) rd_x += 4` laissait passer `rd_x = 640`, dont le groupe (`pix20 = rd_y*640 + 640`) relisait les 4 premiers pixels de la ligne suivante, puis le wrap `rd_x=0, rd_y+1` les relisait encore → 161 groupes (644 px) lus par ligne pour 640 affichés → dérive de +4 px/ligne = 1 ligne toutes les 120 lignes → roll vertical continu.
**Fix** (2026-12-21, build 21:29, 0 erreur) : `if (rd_x < 10'd636) rd_x += 4; else wrap` → exactement 160 groupes/ligne, adresses strictement +4, 0 doublon sur 307200 px/trame (vérifié par simulation `C:\de2-115\tmp\sim_rd_seq.py`).

**Symptôme** (2026-12-21, 21:5x) : écran stable mais texte illisible, « coupé en petits blocs » (chaque mot 16 bits affiché 2 fois, un mot sur deux sauté).
**Cause** : `hw/vga/vga_controller.v` — `head` avançait à `pig=1` (`if (pig[0]) head++`), donc à `pig=2,3` l'index `wbuf[head + (pig>>1)]` pointait sur `head+2` au lieu de `head+1` : chaque mot consommé 2 fois, un mot sur deux perdu.
**Fix** (2026-12-21, build 21:55, 0 erreur) : `head += 2` une seule fois par groupe de 4 pixels (`if (pig==3) head <= head+2; do_pop = 2`), `do_pop` passé en 2 bits. Vérifié par simulation cycle-accurate Python (`C:\de2-115\tmp\sim\sim_hw.py` + `dbg2.py`) : pont 32→16 + `sram_interface` + `vga_controller` + puce SRAM modélisés, le glyphe « 1P » rendu est parfait après le fix (avant : mots dupliqués/sautés).

**Symptôme** (2026-12-21, 22:0x) : en mode LA, le début de ligne est décalé (jusqu'à ~2/3 de l'écran) et la position Y change à chaque nouvelle mesure KEY[2] — la dérive dépend des accès sys pendant le dessin.
**Cause** : le séquenceur de lecture `rd_x/rd_y` n'avance qu'aux push réussis, tandis que l'affichage consomme au rythme de `h_cnt` ; pendant une interruption sys (buffer vidé), `head` décroche de `rd` et rien ne resynchronisait en début de ligne/trame → offset horizontal/vertical persistant, variable selon l'historique des écritures. (Reproduit en simu : offset constant 126 px sur toutes les lignes après une phase d'écriture ; `dbg8.py`.)
**Fix** (2026-12-21, build 22:10, 0 erreur) : resync en fin de chaque ligne (`h_cnt == H_TOTAL-1`, blanking) : `rd_x<=0; rd_y<=next_v; phase<=0; emitted<=0; head<=tail; mcount<=0; pig<=0; half<=0` — le buffer est vidé et le séquenceur réaligné sur la ligne suivante. Un accès sys ne peut plus causer qu'une latence transitoire (quelques pixels noirs) dans la ligne en cours, jamais un décalage permanent. Vérifié en simu (`dbg8.py` après fix) : chaque ligne démarre alignée (écran x=2 → fb x=0).
**Amélioration** (2026-12-21, build 22:19, 0 erreur) : resync déplacé en **début de blanking** (`h_cnt == H_VISIBLE` au lieu de `H_TOTAL-1`) : le precharge `prech` dispose alors de tout le blanking (h 640..799) pour lire le premier groupe de la ligne suivante → plus de pixels noirs/décalés en début de ligne (symptôme « ~2 px avant la ligne utile »). Simu `dbg8.py` après fix : offset 0 px sur toutes les lignes même pendant les écritures CPU (écran x=0 → fb x=0).

**Fix 2 px parasites en début de ligne** (2026-12-21, build 22:57, 0 erreur) : symptôme persistants (~2 px faux en début de ligne, étiquettes x=632 coupées en fin de ligne, position variable selon les mesures). Cause : au resync, le buffer était vidé immédiatement mais les 2 mots en vol dans le pipeline fb_addr→fb_data (latence 2 cycles) étaient poussés juste après → doublon/parasite de 1 mot (2 px) par ligne. Fix : le flush du buffer est **différé de 3 cycles** après le resync (`pend`) : les mots en vol sont poussés puis jetés par le flush (`head <= tail + do_push`), pig/half remis à 0 à ce moment. Vérifié en simu cycle-accurate (`C:\de2-115\tmp\sim\`, `scan2.py`/`dbg8.py`) : offset 0 px sur toutes les lignes, en idle comme pendant des écritures CPU continues (avant fix : offset 2 px constant).

**Sondage VGA par l'analyseur logique** (2026-12-21) : `hw/la_config.v` gagne un mode `` `define LA_VGA_MODE `` (activé) : `la_bus` = bit0 `vga_clk`, bit1 `VGA_HS`, bit2 `VGA_BLANK_N`, bit3..5 `R/G/B[0]`, bit6 `VGA_VS`, avec synchroniseur 2 bascules (CDC vga_clk 25 MHz → clk_sys 50 MHz) + `set_false_path` correspondant dans `DE2115camera.sdc` (sinon hold −1,9 ns). `LA_SAMPLE_DIV=2` (1 éch/px), trigger bit6 (front montant VS). Câblé dans `soc_core.v` (ports vga_* de `la_signals`).
**Commande UART `L`** au prompt `PROG?` → `autotest_la_dump()` : acquisition LA 1024 éch. + dump UART `DUMP LA <count8> <size8>` + hex + `DUMP END SUM=`. Côté PC : `python tools/de2115.py la --port COM3 --analyze [--div 2]` → `la_capture()` + `analyze_vga()` mesurent période HS (attendu 800 px), largeur sync HS (96 px), blank low (160 px), sync VS (2 lignes = 1600 px), toggles clk → verdict OK/KO (testé hors carte avec échantillons synthétiques OK/KO).

## 22. Mode LA UART (2026-12-21)

Pour sonder l'UART système (460800 8N1, pins **UART_TXD=G9, UART_RXD=G12**, 3.3-V LVTTL ; ne PAS utiliser CTS/RTS côté PC) : dans `hw/la_config.v`, remplacer `` `define LA_VGA_MODE `` par `` `define LA_UART_MODE ``. `LA_SAMPLE_DIV=1` (50 MHz, fenêtre 20,5 µs ≈ 9,4 bits, ~108 éch/bit), trigger bit7 = front montant de `rx_active` (début du bit start RX ; autres choix : 3=`tx_wr` début émission, 6=`rx_valid`, 31=libre).

`la_bus` : bit0=TXD pin, bit1=RXD pin, bit2=`rxd_sync2`, bit3=`tx_wr` (strobe écriture DATA), bit4=`rx_rd`, bit5=`tx_busy`, bit6=`rx_valid`, bit7=`rx_active`, bits15..8=`rx_shift[7:0]`. Nouveau port `dbg[13:0]` sur `uart_sys` (`{rx_shift, rx_active, rx_valid, tx_busy, rxd_sync2}`), strobes calculés dans `soc_core.v` (`uart_tx_wr`/`uart_rx_rd` = sel + bus_req + addr DATA).

**Commande UART `U`** → `autotest_la_dump_trig()` : comme `L` mais sans forcer `LA_TRIG=31` (le trigger compilé `LA_TRIG_BIT` est utilisé). Côté PC : `python tools/de2115.py lau --port COM3 [--byte A]` envoie `U`, attend 0,3 s (armement), envoie l'octet de trigger, puis `decode_uart()` décode les trames 8N1 sur RXD/TXD (échantillonnage au centre des bits), mesure le baud effectif (largeur des fronts), compte les strobes HW et lit `rx_shift` final. Note : à div=1 la fenêtre (9,4 bits) ne contient pas le bit de stop → `stop_ok=None` (pas un KO). Testé hors carte sur trame synthétique : `A`=0x41 décodé OK, baud mesuré 458716.

## 23. Bilan session LA-UART + bug boot intermittent (2026-12-22, carte indispo en fin de session)

**UART système VALIDÉ dans les deux sens sur la carte** (COM3 = adaptateur FTDI USB-RS232, 460800 8N1, rts/dtr=False) :
- **TX (carte→PC)** : `la_demo` émet `0x55`×3 à chaque appui KEY2 → PC reçoit `UUU` parfaitement ; la voie LA 0 (pin TXD) montre le carré 5 haut/5 bas = trame 0x55 correcte, ~108 éch/bit à 50 MHz (baud OK). Au boot : `BOOT\nSW=........ KEY=........\n` (banner ajouté en tête de `boot_main`), puis `RiscV\n` puis `PROG?`.
- **RX (PC→carte)** : envoi continu de `A` pendant appui KEY2 → capture LA : voie 1 (pin RXD) = trame 0x41 correcte, voie 2 (`rxd_sync2`) la suit, voie 7 (`rx_active`)=1 pendant la trame, voies 8-15 (`rx_shift`)=0x41. (voie 6 `rx_valid` = impulsion 1 cycle, hors fenêtre 9,4 bits — normal.)
- **Piège** : avec SW[3]=1 (ou KEY2 maintenue) au boot, `boot_main` entre dans `la_demo` (boucle infinie) et n'atteint JAMAIS le prompt `PROG?` → le lien paraît « mort ». Toujours SW[3]=0 pour le pilotage UART. `PROG?` n'est émis qu'au boot ; après 2 s sans touche, fallback flash (silencieux) puis reboucle.

**Bug ouvert — boot bloqué après le 1er boot suivant un flash** : boot juste après programmation : OK (hex 1→2→3→4, `PROG?`). Boots suivants (KEY0 ou reboucle flash) : bloquent après `B1` (banner + hex_show(1)), dans `vga_clear_screen`, HEX figé à 1, aucun heartbeat. Pistes écartées : registres sans reset (tous les modules ont un reset async), vga_ctrl lock (reset à 0x1), IRQ (masque à 0). Hypothèse retenue : **race CDC dans le pont SRAM** — `clk_cpu = CLOCK_50` et `clk_vga = pll_clk[3]` (25 MHz) sont de phase aléatoire ; le pont relâchait `sys_req` seulement 40 ns entre accès, parfois invisible à l'échantillonneur 25 MHz → accès jamais servi → CPU bloqué. **Fix appliqué (NON vérifié sur carte, carte devenue indispo)** : gaps élargis dans `soc_core.v` — GAP LO→HI = 5 cycles (100 ns), GAP inter-accès (st5) = 3 cycles après DONE (soit 80 ns à req bas). Heartbeat debug ajouté : `REG_HEX = i` tous les 16 mots dans `vga_clear_screen`, marqueurs UART `c`/`C`.

**Pour reprendre au retour de la carte** : flasher, SW tous à 0, sonde `python C:/de2-115/tmp/multi_boot.py` (à recréer : boucle lecture 100 s comptant `PROG?`), appuyer 3× sur KEY0 espacés → si ≥3 `PROG?`, le fix est bon ; sinon lire HEX au blocage (itération exacte du hang) et LEDG (bit7=bus_req, bit5=cpu_sram_req, bits4..2=sram_br_st). Programmation auto : `build_all.cmd PROG=1` (argument, pas variable d'env) fonctionne quand le câble USB-Blaster est détecté.

## 24. Outils de session dans le dépôt (2026-12-22)

- **`sim/`** — simulation cycle-accurate Python du chemin VGA/SRAM (pont 32→16, `sram_interface`, `vga_controller`, puce SRAM ; 2 domaines d'horloge ; `vga_data` retardé d'1 cycle). A servi à valider les 4 fixes VGA §21. Voir `sim/README.md`. Lancer : `cd sim && python scan2.py` (etc.). `run.do`/`tb_vga.v` = testbench ModelSim relatif à `../hw/`.
- **`tools/bootval/`** — outils de validation du bootloader/UART sur carte (sondes COM3, capture LA `U`+`A`, comptage des `PROG?` après resets KEY0, test hors carte de `decode_uart`). Chemins relatifs au script (`__file__`). Voir `tools/bootval/README.md`. Le port COM y est en dur (COM3) : `list_com.py` pour vérifier.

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
