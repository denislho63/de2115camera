# ============================================================================
#  HARDWARE.md — Documentation Hardware du projet DE2-115 RISC-V
# ============================================================================

## 1. Carte cible : Terasic DE2-115

| Caractéristique | Valeur |
|---|---|
| FPGA | Altera Cyclone IV E **EP4CE115F29C7** (780-pin FBGA) |
| LUTs | 114 480 |
| M9K BRAM | 432 blocs (3 888 Kbit) |
| PLL | 4 |
| Horloge | 3 entrées 50 MHz (CLOCK_50, CLOCK2_50, CLOCK3_50) |

### Ressources mémoires externes

| Mémoire | Chip | Taille | Bus | Usage |
|---|---|---|---|---|
| **SDRAM** | IS42S16160 (x2) | 32 MB | 32 bits @ 100 MHz | Code app, data, images caméra, buffers DMA |
| **SRAM** | IS61WV51216BLL | 1 MB (512K×16) | 16 bits | Frame buffer VGA 640×480×16b |
| **Flash** | EPCS64 | 8 MB | SPI | Configuration FPGA + stockage |

### Périphériques de la carte

| Périphérique | Interface | Broches clés |
|---|---|---|
| VGA DAC ADV7123 | 8R+8G+8B + HS/VS/CLK | VGA_R[7:0], VGA_G[7:0], VGA_B[7:0], VGA_HS, VGA_VS, VGA_CLK |
| Caméra D5M (TRDB-D5M) | Parallèle 12 bits + I2C | D5M_D[11:0], D5M_PIXLCLK, D5M_LVAL, D5M_FVAL, D5M_SCLK, D5M_SDATA |
| SD Card | SPI 4 bits | SD_CLK, SD_CMD, SD_DAT[3:0], SD_WP_N |
| UART RS232 | TX/RX | UART_TXD (G9), UART_RXD (G12) |
| 7-seg × 8 | 7 bits chacun | HEX0-HEX7 (actif bas) |
| LEDs | 18 rouges + 9 vertes | LEDR[17:0], LEDG[8:0] |
| Boutons KEY | 4, actif bas | KEY[0]=M23, KEY[1]=M21, KEY[2]=N21, KEY[3]=R24 |
| Switches SW | 18 | SW[17:0] |
| PS/2 × 2 | CLK/DAT | PS2_CLK (G6), PS2_DAT (H5), PS2_CLK2 (G5), PS2_DAT2 (F5) |
| **LCD 16×2 HD44780** | 8 bits + RS/EN/RW | LCD_DATA[7:0] (L3,L1,L2,K7,K1,K2,M3,M5), LCD_EN (L4), LCD_RS (M2), LCD_RW (M1), LCD_ON (L5), LCD_BLON (L6) |
| **USB OTG CY7C67200** | HPI 16 bits | OTG_DATA[15:0], OTG_ADDR[1:0], OTG_CS_N (A3), OTG_RD_N (B3), OTG_WR_N (A4), OTG_INT (D5), OTG_RST_N (C5) |
| I2C (EEPROM/Audio) | SCL/SDA | I2C_SCLK, I2C_SDAT |
| JTAG | TCK/TMS/TDI/TDO/TRST | Pins dédiés |

---

## 2. Architecture SoC (vue hardware)

```
                         ┌─────────────────────────────┐
   CLOCK_50 ────────────►│  PLL (ALTPLL)               │
   CLOCK2_50 ──────────►│   c0: 100 MHz (SDRAM ctrl)  │
                         │   c1: 100 MHz -108° (DRAM)   │
                         │   c2: 25 MHz (D5M XCLKIN)   │
                         │   c3/c4: 25/40 MHz (VGA)     │
                         └──────────────┬──────────────┘
                                        │
                         ┌──────────────┴──────────────┐
                         │       PicoRV32 RV32IM        │
                         │       @ 50 MHz              │
                         │  mem_valid/addr/wdata/...   │
                         └──────────────┬──────────────┘
                                        │ bus 32 bits
                         ┌──────────────┴──────────────┐
                         │    Bus Arbiter (CPU/DMA)    │
                         └──────────────┬──────────────┘
                                        │
        ┌──────────┬──────────┬─────────┼─────────┬──────────┬──────────┐
        ▼          ▼          ▼         ▼         ▼          ▼          ▼
     BRAM 64K   SDRAM ctl  HMI      UART/I2C  DMA      IRQ ctl   VGA/SRAM
     (code)    (100MHz)   (LED/     (M/S)     engine   (32 IRQ)  (25MHz)
                                7seg/KEY/SW)
```

---

## 3. Modules hardware détaillés

### 3.1 PicoRV32 (ip/picorv32/picorv32.v)

| Paramètre | Valeur |
|---|---|
| ISA | RV32IM |
| ENABLE_MUL | 1 |
| ENABLE_DIV | 1 |
| ENABLE_IRQ | 1 (32 lignes) |
| PROGADDR_RESET | 0x0000_0000 (BRAM) |
| STACKADDR | 0x11FF_FFF0 (haut SDRAM) |
| LUTs | ~2500 |

Signaux bus : `mem_valid`, `mem_ready`, `mem_addr[31:0]`, `mem_wdata[31:0]`, `mem_wstrb[3:0]`, `mem_rdata[31:0]`, `mem_instr`.

### 3.2 Bus Arbiter (rtl/bus/bus_arbiter.v)

Arbitre entre CPU et DMA. Priorité DMA (paramétrable). Signaux : `cpu_req/gnt/ready`, `dma_req/gnt/ready`, `bus_req/addr/wdata/wstrb/ready/rdata`.

### 3.3 Address Decoder (rtl/bus/addr_decoder.v)

Décode les 32 bits d'adresse vers les différents périphériques (voir memory map dans README).

### 3.4 BRAM

| Bloc | Adresse | Taille | Usage |
|---|---|---|---|
| BRAM principale | 0x0000_0000 | 32 KB | Code bootloader + data |
| BRAM bloc 0 | 0x4000_0000 | 8 KB | Buffer DMA rapide |
| BRAM bloc 1 | 0x4000_2000 | 8 KB | Buffer DMA rapide |
| BRAM bloc 2 | 0x4000_4000 | 8 KB | Buffer DMA rapide |
| BRAM bloc 3 | 0x4000_6000 | 8 KB | Buffer DMA rapide |

Implémenté en `reg [31:0] mem [0:2047]` par bloc → 8 M9K par bloc.

### 3.5 SDRAM Controller (hw/sdram/sdram_controller.v + sdram_bus_if.v)

Contrôleur SDRAM complet pour **IS42S16160** (32 Mo, 4 banks, 32 bits) @ 100 MHz :

| Paramètre | Valeur |
|---|---|
| Horloge | 100 MHz (sdram_clk), DRAM_CLK en phase 0° |
| Init | 200 µs wait → PRECHARGE ALL → 2× AUTO REFRESH → LOAD MODE (CL=2, BL=1, sequential) |
| Refresh auto | Toutes les ~15.625 µs (64 ms / 4096 rows) |
| Read latency | CL=2 (2 cycles @ 100 MHz) |
| Write | Avec auto-precharge (A10=1), DQM masque par octet |
| CDC | `sdram_bus_if.v` fait le pont 50 MHz (bus) ↔ 100 MHz (SDRAM) par handshake 2-FF |

Adresse : `addr[26:0]` → row=`addr[24:12]`, bank=`addr[26:25]`, col=`addr[11:3]`.

### 3.6 Caméra D5M (hw/camera/d5m_controller.v)

Driver complet pour la caméra **OV5640 5MP** (TRDB-D5M) :

| Sous-module | Fichier | Rôle |
|---|---|---|
| CCD Capture | `ccd_capture.v` | Capture pixels 12 bits depuis D5M_D/LVAL/FVAL/PIXCLK |
| RAW→RGB | `raw2rgb.v` | Conversion Bayer RGGB → RGB565 (16 bits) |
| Config I2C | `d5m_i2c_config.v` | SCCB/I2C pour programmer l'OV5640 (20 registres init 640×480) |
| Top | `d5m_controller.v` | Intègre les 3 modules + registres MMIO @ `0x2000_0700` |

Signaux D5M : `D5M_D[11:0]`, `D5M_PIXLCLK`, `D5M_LVAL`, `D5M_FVAL`, `D5M_STROBE`, `D5M_SCLK`, `D5M_SDATA`, `D5M_RESET_N`, `D5M_TRIGGER`, `D5M_XCLKIN` (25 MHz depuis PLL).

Frame buffer destination : adresse SDRAM configurable via `REG_CAM_FRAME_ADDR`.
IRQ `IRQ_CAM_FRAME` (23) sur chaque fin de trame.

### 3.7 Analyseur logique 16 voies (hw/logic_analyzer.v + hw/la_config.v)

Acquisition de 16 signaux (`la_bus`, configuré dans `la_config.v`) à
`clk_sys / LA_SAMPLE_DIV` (6,25 MHz), mémoire 1024 échantillons × 16 bits,
registres MMIO @ `0x2000_0900` (CTRL/STATUS/COUNT/TRIG/IDX/DATA).
Mode test interne (`LA_TESTMODE 1`) ou vrais signaux D5M (`LA_TESTMODE 0`,
trigger sur FVAL). Rendu du chronogramme sur VGA par le CPU (voir
`docs/LOGIC_ANALYZER.md`). ✅ Validé par l'utilisateur le 2026-12-20.

### 3.6 SRAM Interface (rtl/sram/sram_interface.v)

Interface SRAM IS61WV51216 (frame buffer VGA) :
- 2 ports : VGA read (25 MHz, prioritaire) + système R/W (DMA/CPU)
- 20 bits adresse, 16 bits data, CE/OE/WE/LB/UB

### 3.7 VGA Controller (rtl/vga/vga_controller.v)

| Paramètre | Valeur |
|---|---|
| Résolution | 640×480 |
| Pixel clock | 25.175 MHz |
| Format | RGB565 en SRAM → RGB888 sur VGA |
| H total | 800 (640+16+96+48) |
| V total | 525 (480+10+2+33) |
| Sync | actif bas |

### 3.8 DMA Engine (rtl/dma/dma_engine.v)

Moteur DMA avec descripteurs chaînés (5 mots × 32 bits) :
- Types : SDRAM(0), SD(1), BRAM0-3(2-5), BRAM main(6)
- 4 canaux indépendants
- FSM : FETCH → EXEC → READ → WRITE → NEXT → DONE

### 3.9 IRQ Controller (rtl/irq/irq_controller.v)

32 lignes d'IRQ pour le PicoRV32 + 4 timers 32 bits + edge detection GPIO.

### 3.10 JTAG Debug (rtl/jtag_tap.v, jtag_dtm.v, riscv_debug_module.v)

- TAP IEEE 1149.1 (16 états, IR 5 bits)
- DTM conforme RISC-V v0.13 (IDCODE, DTMCS, DMI 41 bits)
- Debug Module (dmcontrol, dmstatus, progbuf[16], sbaccess)

### 3.11 HMI (rtl/hmi/hmi_periph.v)

8 décodeurs 7-seg + LEDs + edge detection sur KEY[3:0].

### 3.12 UART système (rtl/uart_sys.v)

460800 bauds, RX+TX, diviseur = 50 MHz / 460800 ≈ 108.

### 3.13 SD Boot Reader (rtl/sd_boot_reader.v)

Contrôleur SD SPI pour le boot (CMD17 read single block, écriture directe SDRAM).

### 3.14 USB Device CY7C67200 (rtl/usb/usb_device_cy7c67200.v)

Driver pour le contrôleur USB OTG **Cypress CY7C67200** en mode **DEVICE**
(la DE2-115 apparaît comme périphérique USB sur le PC).

| Aspect | Détail |
|---|---|
| Interface FPGA↔CY7C67200 | HPI (Host Processor Interface) 16 bits |
| Bus données | `OTG_DATA[15:0]` (bidirectionnel, tri-state) |
| Adresses registres HPI | `OTG_ADDR[1:0]` : 0=DATA, 1=MAILBOX, 2=ADDR, 3=STATUS |
| Contrôle | `OTG_CS_N`, `OTG_RD_N`, `OTG_WR_N` |
| Interruption | `OTG_INT` (D5) → IRQ 22 |
| Reset | `OTG_RST_N` (C5) |

**Protocole HPI :**
1. Écrire l'adresse du registre dans `HPI_ADDR`
2. Lire/écrire la donnée via `HPI_DATA` avec CS/RD/WR actifs
3. Le firmware interne du CY7C67200 gère les endpoints USB

**Registres memory-mapped (@ 0x2000_0500) :**

| Offset | Registre | Description |
|---|---|---|
| `0x00` | CTRL | bit0=init, bit1=tx_start |
| `0x04` | STAT | bit0=busy, bit1=rx_valid, bit2=tx_done, bit3=usb_connected |
| `0x08` | TX_DATA | octet à envoyer au PC (W) |
| `0x0C` | RX_DATA | octet reçu du PC (R) |
| `0x10` | TX_LEN | nombre d'octets à envoyer |
| `0x14` | RX_LEN | nombre d'octets reçus |

**Broches OTG (QSF) :** OTG_CS_N=A3, OTG_RD_N=B3, OTG_WR_N=A4, OTG_INT=D5, OTG_RST_N=C5, OTG_ADDR[0]=H7, OTG_ADDR[1]=C3, OTG_DATA[0..15]=J6,K4,J5,K3,J4,J3,J7,H6,H3,H4,G1,G2,...

### 3.15 LCD HD44780 (rtl/lcd/lcd_hd44780.v)

Driver pour l'afficheur LCD **2 lignes × 16 caractères** (contrôleur HD44780) :

| Signal | Pin | Rôle |
|---|---|---|
| `LCD_DATA[7:0]` | L3,L1,L2,K7,K1,K2,M3,M5 | Bus données 8 bits |
| `LCD_EN` | L4 | Enable (pulse) |
| `LCD_RS` | M2 | 0=commande, 1=caractère |
| `LCD_RW` | M1 | 0=écriture (fixe) |
| `LCD_ON` | L5 | Power ON (fixe à 1) |
| `LCD_BLON` | L6 | Rétroéclairage (fixe à 1) |

**Commandes HD44780 gérées :** CLEAR (0x01), HOME (0x02), DISPLAY_ON (0x0C), FUNCSET 8 bits 2 lignes (0x38), SET_DDRAM (0x80|addr).

**Registres memory-mapped (@ 0x2000_0600) :**

| Offset | Registre | Description |
|---|---|---|
| `0x00` | DATA | caractère à écrire (W) |
| `0x04` | CMD | commande HD44780 (W) |
| `0x08` | POS | position curseur DDRAM (W) |
| `0x0C` | CTRL | bit[1:0]: 00=funcset, 01=display, 10=clear, 11=home (W) |
| `0x04` | STAT | busy (R) |

---

## 4. Horloges (PLL)

| Sortie | Fréquence | Usage |
|---|---|---|
| c0 | 100 MHz | Contrôleur SDRAM |
| c1 | 100 MHz (-108°) | DRAM_CLK (pin externe) |
| c2 | 25 MHz | D5M_XCLKIN (caméra) |
| c3 | 25.175 MHz | VGA_CLK (640×480) |
| c4 | 40 MHz | VGA_CLK (800×600) |

---

## 5. Consommation estimée

| Bloc | LUTs | M9K |
|---|---|---|
| PicoRV32 | 2 500 | 0 |
| Bus + arbitre + décodeur | 200 | 0 |
| BRAM (64 KB) | 0 | 64 |
| SDRAM controller | 400 | 0 |
| SRAM interface | 200 | 0 |
| VGA controller | 300 | 0 |
| DMA engine | 600 | 0 |
| IRQ controller + timers | 400 | 0 |
| HMI | 150 | 0 |
| UART × 2 | 200 | 0 |
| I2C M/S | 400 | 0 |
| SPI M/S | 300 | 0 |
| SD boot reader | 300 | 0 |
| JTAG debug | 700 | 0 |
| **Total** | **~6 650** | **~64** |
| **% du FPGA** | **5,8 %** | **15 %** |
