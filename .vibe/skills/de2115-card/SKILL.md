---
name: de2115-card
description: Load when working on the DE2-115 RISC-V SoC project (programmer la carte, lancer l'autotest UART, charger une appli, lire les rapports) — pilote la carte via tools/de2115.py, tools/autotest_check.py, tools/uart_prog.py.
---

# Pilotage de la carte DE2-115 depuis Vibe

Projet : `C:\de2-115\DE2-115_v.3.0.6_SystemCD\DE2_115_demonstrations\DE2_115_RISCV_PROJECT` (Git Bash : `/c/de2-115/.../DE2_115_RISCV_PROJECT`). Lire `HANDOFF.md` en premier pour le contexte.

## Prérequis carte
- Câble USB-Blaster + UART sys (CP2102/FTDI) branchés ; connaître le port COM (ex. `COM3`).
- Boot UART : `SW[0]=0` et pas de SD avec marqueur → prompt `PROG?` sur l'UART 460800.
- **Une seule instance de Quartus à la fois** (vérifier `tasklist | findstr quartus`).

## Commandes (depuis la racine du projet, Git Bash)

```bash
# Build complet (firmware + Quartus, ~2 min) — NE programme PAS
cmd //c build_all.cmd
# Build + programmation JTAG de la carte
cmd //c build_all.cmd PROG=1
```

## Pilotage via l'API Python `tools/de2115.py` (recommandé pour Vibe)

```bash
# Depuis la racine du projet :
python tools/de2115.py program                          # programme hw/DE2115camera.sof
python tools/de2115.py autotest --port COM3 --json autotest_out/report.json
python tools/de2115.py autotest --port COM3 --prog       # prog + autotest
python tools/de2115.py autotest --port COM3 --app sw/main_app.bin   # + charge l'appli
python tools/de2115.py load --port COM3 sw/main_app.bin  # charge l'appli seule
python tools/de2115.py probe --port COM3 --seconds 5      # lit ce que la carte envoie
```

En script Python (Vibe peut faire `python <fichier>` avec) :
```python
import sys; sys.path.insert(0, "tools")
import de2115
de2115.program()                                  # quartus_pgm
report = de2115.autotest(port="COM3", json_path="autotest_out/report.json")
# report = {"ok": bool, "tests": {"0": {"ok":..., "detail":...}, ...},
#           "at_end": {"pass":8,"fail":0,"pass_mask":255,"fail_mask":0},
#           "dumps": [...], "images": {"color": {"path":..., "stats":...}, ...},
#           "app_rc": int|None, "errors": [...]}
rc = de2115.load_app_file("COM3", "sw/main_app.bin")   # 0 = Jump OK (CRC OK)
```

Tests hors carte (parser) : `python tools/de2115.py autotest --simulate flux.txt`

## Protocole UART sys (460800 8N1) — commandes au prompt `PROG?`
- `T` = autotest complet (8 tests + séquence caméra) → flux `AT ...` + `DUMP ...`, puis retour au prompt
- `C` = séquence caméra seule
- `#` = charger appli (protocole v2) : `'#' + marqueur 32 o + len u32 LE + crc32 u32 LE` → `READY` → payload → `SDRAM` → `CRC OK|KO` → `Jump`

## Interpreprétation du rapport
- `report["ok"] == True` ⇔ 8/8 tests OK + `AT END FAIL=0 FAILMASK=0` + 2 images reçues (SUM ok) + appli chargée si demandée.
- `report["images"]["color"]["path"]` = `cam_color.ppm` (RGB8→RGB24), `["gray"]` = `cam_gray.pgm`.
- Tests : 0 BRAM, 1 SRAM, 2 SDRAM, 3 blocs BRAM, 4 DMA 9 ops, 5 VGA 8bpp, 6 analyseur logique, 7 HMI/timers/PS2.

## Pièges
- Ne jamais lancer deux `quartus_*` en parallèle (crash quartus_map ~4,6 Go).
- Git Bash : `cmd //c build_all.cmd` (le `//c` est volontaire), ne pas rediriger la sortie de build_all.cmd (l'approbation bloque) — lancer tel quel.
- Chemins Windows pour Python : `C:/tmp/...` (pas `/c/tmp`).
- `python` = Python 3.12 (WinPython) ; `python3` est un stub Windows Store — ne pas utiliser.
