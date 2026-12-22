# simulator — Simulation cycle-accurate du chemin VGA/SRAM (DE2-115 RISC-V)

Scripts Python écrits pour déboguer l'instabilité VGA **sans ModelSim** (vsim.exe est
bloqué par le smart-approve de Vibe) : le chemin complet de lecture VGA est modélisé
cycle par cycle en Python, ce qui a permis de reproduire et corriger les 4 bugs VGA
(scroll vertical, glyphes illisibles, dérive X/Y, 2 px parasites — voir HANDOFF.md §21).

## Principe de fonctionnement

`sim_hw.py` modélise, à 10 ns près, avec **deux domaines d'horloge** (clk_sys 50 MHz,
clk_vga 25 MHz, fronts sys à +0/+20 ns, front vga à +40 ns) :

- `Chip` : puce SRAM IS61WV51216 (512K mots 16 bits), lecture combinatoire si
  `CE_N=0 & OE_N=0`, écriture si `CE_N=0 & WE_N=0`.
- `SramIf` : `hw/sram/sram_interface.v` — CDC sys→vga (`req_sync`, front montant),
  accès sys de 2 cycles vga, ack retour `ack_sync`→`sys_ready`, `sys_tail`,
  `vga_data_valid`, gel du port VGA pendant l'accès sys.
- `Bridge` : pont CPU 32 bits → 2 mots 16 bits (`hw/soc_core.v`, états IDLE/LO/GAP/HI/DONE).
- `Vga` : `hw/vga/vga_controller.v` — séquenceur `rd_x/rd_y`, buffer 2 mots, resync de
  début de ligne, consommation `head += 2` par groupe de 4 px.
- `Cpu` : scénario d'écritures CPU (texte via `vga_putchar`, remplissages).

**Détail essentiel** : `vga_data` est retardé d'un cycle (`vga_data_d`) car le contrôleur
lit la donnée de l'adresse émise au cycle précédent (latence 1 de la SRAM). Sans ce
délai, la sim ne reproduit pas les bugs.

Paramètres en tête de `sim_hw.py` : `K_CLR` (nb de cycles de flush différé du buffer
après resync) et `DISABLE_RESYNC` (désactive le resync de début de ligne).

## Fichiers

| Fichier | Rôle |
|---|---|
| `sim_hw.py` | Cœur du modèle (classes ci-dessus) + scénario par défaut exécuté à l'import (rend le glyphe « 1P » et readback SRAM). |
| `scan2.py` | Mesure l'offset de début de ligne (resync ON vs OFF) sous écritures CPU lourdes. |
| `scan_k.py` | Balaye `K_CLR` et mesure l'offset par ligne. |
| `dbg*.py` | Scénarios de debug one-shot (dbg2 : rendu glyphe ; dbg8 : offset par ligne pendant écritures CPU ; dbg15 : parasites début de ligne ; etc.). Importent `sim_hw`. |
| `sim_rd_seq.py` | Vérification purement algorithmique du wrap `rd_x/rd_y` : `<= 636` (bug) vs `< 636` (fix) → 477 doublons vs 0, adresses strictement +4. |
| `sim_text.py` | Reproduction purement logicielle du rendu texte (`vga_putchar` + police 8x8). |
| `tb_vga.v`, `run.do` | Testbench ModelSim pour le VHDL/Verilog réel (`sram_interface.v` + `vga_controller.v`). Chemins relatifs à ce répertoire (`../DE2-115_v.3.0.6_SystemCD/...`). |

## Usage

```
cd sim (dépôt)
python sim_hw.py        # scénario par défaut (rend le glyphe test)
python scan2.py         # offset de ligne resync ON/OFF
python scan_k.py        # balayage de K_CLR
python sim_rd_seq.py    # check du séquenceur rd_x/rd_y
python dbg8.py          # etc.
```

`python` = WinPython 3.12.4. Aucun paquet externe requis (stdlib uniquement).

Pour le testbench ModelSim (si vsim disponible hors Vibe) :
`vsim -do run.do` dans ce répertoire.
