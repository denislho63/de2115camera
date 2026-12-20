# Analyseur logique 16 voies (Logic Analyzer) — `docs/LOGIC_ANALYZER.md`

Analyseur logique intégré au SoC, validé par l'utilisateur le 2026-12-20.

## 1. Principe

- **Acquisition hardware** (`hw/logic_analyzer.v`) : 16 signaux échantillonnés à
  `clk_sys / LA_SAMPLE_DIV` (50 MHz / 8 = **6,25 MHz**), stockés dans une mémoire
  de **1024 échantillons × 16 bits** (BRAM).
- **Sélection des signaux** : fichier édité à la main `hw/la_config.v`
  (module `la_signals`, bus `la_bus[15:0]`). Ne PAS ajouter `la_config.v` au .qsf
  (inclus via `` `include "la_config.v" `` dans `soc_core.v`).
- **Restitution** : le RiscV relit les échantillons par MMIO et dessine le
  chronogramme sur le **VGA** (frame buffer SRAM `0x5000_0000`, 640×480 RGB565).

## 2. Registres MMIO — base `0x2000_0900`

| Offset | Registre | Accès | Description |
|---|---|---|---|
| `0x00` | CTRL | W | bit0 = armement (1 = lancer acquisition) |
| `0x04` | STATUS | R | bit2 = `done` (sticky, fin d'acquisition) |
| `0x08` | COUNT | R | nombre d'échantillons capturés |
| `0x0C` | TRIG | W | bit de `la_bus` déclenchant l'acquisition (0..15), 31 = acquisition libre |
| `0x10` | IDX | W | index de lecture (0..1023) |
| `0x14` | DATA | R | échantillon `mem[IDX]` (16 bits en [15:0], lecture combinatoire) |

## 3. Configuration des signaux (`hw/la_config.v`)

- `LA_SAMPLE_DIV` : diviseur d'horloge d'échantillonnage (8 = 6,25 MHz).
- `LA_TESTMODE` :
  - **1** (mode test, par défaut) : signaux internes — bits 0-7 = compteur 8 bits
    (`presc[15:8]`), bit 8 = `presc[10]`, bit 9 = `presc[8]`, bit 10 = `presc[6]`,
    bit 11 = `presc[4]` (toggle rapide), bits 12-15 = walking-one.
    `LA_TRIG_BIT = 31` (acquisition libre dès l'armement).
  - **0** : vrais signaux caméra D5M — bit 1 = PIXLCLK, bit 2 = LVAL, bit 3 = FVAL
    (trigger par défaut), bit 4 = STROBE, bit 5/6 = frame_start/end,
    bit 7 = fb_valid, bit 8 = SDRAM req, bit 9/10 = SCLK/SDATA, bit 11 = KEY[1].

## 4. Utilisation (bootloader.S, routine `la_demo`)

- **Entrée en mode analyseur** : `SW[3]=1` **ou** `KEY[2]` maintenue au boot
  (maintenir KEY[2] ≥ 3 s après le reset à cause du délai de boot de 1 s).
- **Mode monocoup** : chaque appui sur `KEY[2]` lance une nouvelle acquisition
  puis redessine le chronogramme ; entre deux appuis l'image est stable.
- HEX0 affiche l'étape : `B` = mode LA, `1` = armé, `2` = acquisition terminée,
  `3` = avant tracé, `4` = tracé terminé. HEX0-3 = COUNT (nombre d'échantillons).

## 5. Rendu VGA

- Titre `LA` (ligne 0) + `N=<count>` (ligne 1) + `S=<status>` (ligne 2).
- **Liste des voies en haut à droite** : 2 colonnes de 8 (voies 0-7 puis 8-F),
  lignes texte 0-7, en blanc. Mode réel (`LA_TESTMODE 0`) :
  `1P`=PIXLCLK, `2L`=LVAL, `3F`=FVAL, `4S`=STROBE, `5t`=frame_start, `6g`=frame_end,
  `7V`=fb_valid, `8r`=SDRAM req, `9K`=SCLK, `AD`=SDATA, `BK`=KEY[1], 0 et C-F libres.
  Mode test (`LA_TESTMODE 1`) : `0C`..`7C` (compteur), `8P`/`9P`/`AP` (prescaler),
  `Bt` (toggle), `CL`..`FL` (walking-one).
- **Zone chronogramme** : y = 80..335, x = 8..631 (marges pour les étiquettes).
  - 16 bandes de 16 px (`y_base = 80 + 16b`), **fond blanc**, séparateur noir 1 px
    entre bandes.
  - Niveau **haut** = 1 px en `y_base+2`, niveau **bas** = 1 px en `y_base+10`,
    **front vertical** de `y_base+2` à `y_base+10` sur transition.
  - Couleur par voie = `la_col[b mod 4]` : **bleu, rouge, vert, noir**.
  - **Numéro de voie (0-F)** en noir en début (x=0..7) et fin (x=632..639) de chaque
    bande, à `y = 80 + 16b + 4`.
- Conversion échantillon → pixel : `i = (x-8) * 1024 / 624` (≈ 1,64 échantillon/px).

## 6. Fichiers concernés

| Fichier | Rôle |
|---|---|
| `hw/logic_analyzer.v` | Acquisition (FSM, mémoire 1024×16, MMIO) |
| `hw/la_config.v` | **Édition utilisateur** : signaux sondés, horloge, trigger |
| `hw/soc_core.v` | Instanciation + décodage `0x2000_0900-0x9FF` |
| `sw/bootloader.S` | `la_demo` (mode LA), `la_num_char`, `la_col`, `la_names`, `vga_plot/puts/putchar` |

## 7. Pièges déjà corrigés (ne pas régresser)

1. `done` doit être **sticky** (sinon COUNT remis à 0 à chaque cycle en S_IDLE).
2. Registres `t` clobberés par `vga_plot`/`vga_putchar`/`la_num_char` : sauvegarder
   les bits courant/précédent dans des registres `s` (les fronts étaient sinon
   dessinés sur toutes les colonnes).
3. `a1`/`a2` clobberés par `vga_putchar`/`la_num_char` : recalculer avant chaque appel.
4. Lecture `DATA` **combinatoire** (`always @(*) data_r = mem[idx_reg]`) pour éviter
   un off-by-one après écriture de `IDX`.
