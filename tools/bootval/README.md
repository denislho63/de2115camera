# bootloader-tools — Outils de validation du bootloader / UART (DE2-115)

Scripts de validation **manuelle** du bootloader PicoRV32 et de la liaison UART système
(460800 8N1, COM3 = adaptateur FTDI USB-RS232, pins UART_TXD=G9 / UART_RXD=G12,
rts/dtr=False, pas de CTS/RTS ni XON/XOFF).

L'outil principal reste celui du dépôt : `tools/de2115.py` (commandes `probe`, `la`,
`lau`, `autotest`, `load`, `program`). Les scripts ici sont des aides de debug brut,
utiles quand la carte ne répond plus comme prévu (boot bloqué, capture LA, etc.).

`python` = WinPython 3.12.4. Prérequis : `pyserial` (installé). Tous les scripts
utilisent le port **COM3 en dur** — si l'adaptateur change de port, lancer d'abord
`list_com.py` et éditer la constante `PORT`/`"COM3"` dans le script.

## Fichiers

| Fichier | Rôle |
|---|---|
| `list_com.py` | Liste les ports COM disponibles (détecte l'adaptateur FTDI `VID:PID=0403:6001`). |
| `check_syntax.py` | Vérifie la syntaxe de `tools/de2115.py` + test **hors carte** de `decode_uart()` sur une trame synthétique 0x41 ('A') 8N1 (vérifie le décodage au centre des bits, baud mesuré). |
| `raw_probe.py` | Ouvre COM3 et affiche **tout** le flux reçu pendant 90 s (banner `BOOT`, jalons `B1..B5`, `RiscV`, `PROG?`). Sert à voir jusqu'où va un boot. |
| `probe_long.py` | Sonde 40 s ; utile avec SW[3]=1 (la_demo) : chaque appui KEY2 doit produire `UUU` (test TX). |
| `multi_boot.py` | Sonde 100 s en comptant les `PROG?` reçus. Avec plusieurs appuis KEY0 espacés, valide qu'**à chaque reset** le boot atteint le prompt (détecte le bug de boot intermittent — HANDOFF §23). |
| `send_A.py` | Envoie `A` toutes les 50 ms pendant 60 s : en mode `LA_UART_MODE` avec la carte dans `la_demo`, chaque appui KEY2 arme le LA et un `A` déclenche la capture (test RX vu à l'écran). |
| `lau_run.py` | Séquence complète de capture LA en mode UART : attend `PROG?`, envoie `U`, attend 0,5 s, envoie `A` (trigger), lit le `DUMP LA`, décode (`decode_uart`) et sauve `lau_run.json` ici. |
| `lau_dbg.py` | Debug brut : envoie `L` (dump free-run) puis `U`+`A` et affiche les octets reçus tels quels (diagnostic quand aucun `DUMP` n'arrive). |

## Recettes usuelles

```
cd tools\bootval (dépôt)
python list_com.py                          # trouver le port de l'adaptateur
python raw_probe.py                         # boot : attendre BOOT/SW/KEY, B1..B5, RiscV, PROG?
python multi_boot.py                        # + appuyer 3x sur KEY0 espacés -> compter les PROG?
python lau_run.py                           # capture LA mode UART complète (carte à PROG?, SW[3]=0)
```

Procédure type après un flash : SW tous à 0 → KEY0 → attendre `PROG?` sur COM3 →
`python tools/de2115.py lau --port COM3` (depuis le dépôt) ou `python lau_run.py` ici.
