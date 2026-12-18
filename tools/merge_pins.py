#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
merge_pins.py — Fusionne tous les fichiers .pin Quartus en un .pin exhaustif
organisé par catégories + un .qsf d'assignation complet.

Usage:
    python merge_pins.py <dir1> <dir2> ... -o DE2_115_ALL_PINS.pin
"""

import os, re, sys, glob

PIN_RE = re.compile(
    r'^([A-Za-z_][A-Za-z0-9_\[\]]*)\s*:\s*([A-Z]{1,3}\d{1,2})\s*:\s*(\S+)\s*:\s*([^:]*?)\s*:'
)

# Signaux à ignorer (parasites)
IGNORE_SIGS = {'NC', 'DNU', 'RESERVED_INPUT', 'RESERVED_INPUT_WITH_PULLUP',
               'RESERVED_INPUT_WITH_WEAK_PULLUP', 'VCCINT', 'VCCIO', 'VCCA', 'VCCD',
               'GNDA', 'GNDD', 'GND', 'VCC', 'GND+', 'VCCA_PLL', 'VCCD_PLL'}

# Ordre des catégories pour le fichier de sortie
CATEGORIES = [
    ('CLOCK',        ['CLOCK', 'ENETCLK', 'TD_CLK27', 'SMA']),
    ('BUTTONS/SW',   ['KEY', 'SW']),
    ('LED',          ['LEDR', 'LEDG']),
    ('7-SEG',        ['HEX']),
    ('LCD',          ['LCD']),
    ('UART',         ['UART']),
    ('PS2',          ['PS2']),
    ('SD CARD',      ['SD_']),
    ('VGA',          ['VGA']),
    ('AUDIO',        ['AUD']),
    ('I2C',          ['I2C', 'EEP_I2C']),
    ('ETHERNET',     ['ENET', 'NET']),
    ('TV DECODER',   ['TD_']),
    ('USB OTG',      ['OTG']),
    ('IR',           ['IRDA']),
    ('SDRAM',        ['DRAM']),
    ('SRAM',         ['SRAM']),
    ('FLASH',        ['FL_', 'FLASH']),
    ('CAMERA D5M',   ['D5M']),
    ('GPIO',         ['GPIO']),
    ('HSMC',         ['HSMC']),
    ('EX_IO/EJTAG',  ['EX_IO', 'EJ']),
    ('MISC',         ['CONF', 'NSTATUS', 'DCLK', 'DATA0', 'RESERVED']),
]

def categorize(sig):
    for cat, prefixes in CATEGORIES:
        for p in prefixes:
            if sig.startswith(p):
                return cat
    return 'OTHER'

def parse_pin_file(path):
    entries = {}
    with open(path, 'r', errors='replace') as f:
        for line in f:
            m = PIN_RE.match(line.strip())
            if m:
                sig, pin, direction, io_std = m.group(1), m.group(2), m.group(3), m.group(4).strip()
                if direction.lower() in ('power', 'gnd', ''):
                    continue
                base = sig.split('[')[0]
                if base in IGNORE_SIGS or sig in IGNORE_SIGS:
                    continue
                entries[sig] = (pin, direction, io_std)
    return entries

def merge_all(dirs):
    merged = {}          # signal normalisé (majuscule) -> (sig_original, pin, direction, io_std, src)
    case_map = {}        # signal.upper() -> signal original
    conflicts = []
    dups_case = []
    for d in dirs:
        for pf in glob.glob(os.path.join(d, '**', '*.pin'), recursive=True):
            for sig, (pin, direction, io_std) in parse_pin_file(pf).items():
                key = sig.upper()
                if key in merged:
                    # Doublon insensible à la casse (ex: VGA_SYNC_N vs VGA_SYNC_n)
                    if merged[key][0] != sig:
                        dups_case.append((merged[key][0], sig, merged[key][1], pin))
                    # Conflit de broche sur le même signal (même casse)
                    if merged[key][1] != pin:
                        conflicts.append((merged[key][0], merged[key][1], pin, os.path.basename(pf)))
                else:
                    merged[key] = (sig, pin, direction, io_std, pf)
                    case_map[key] = sig
    # Reconstruire le dict final avec le nom original (préférer la version majuscule standard)
    final = {}
    for key, (sig, pin, direction, io_std, src) in merged.items():
        # Préférer la version tout-majuscule si elle existe parmi les doublons
        final[sig] = (pin, direction, io_std, src)
    return final, conflicts, dups_case

def gen_pin(merged, out_path):
    by_cat = {}
    for sig, (pin, direction, io_std, src) in merged.items():
        by_cat.setdefault(categorize(sig), []).append((sig, pin, direction, io_std))

    with open(out_path, 'w', newline='\r\n') as f:
        f.write(" -- ==========================================================================\n")
        f.write(" -- DE2-115 — FICHIER .pin EXHAUSTIF (tous les périphériques)\n")
        f.write(" -- Généré par tools/merge_pins.py à partir de tous les .pin du SystemCD\n")
        f.write(" -- Sources : TRDB-D5M DE2_115_CAMERA + DE2_115_demonstrations (19 projets)\n")
        f.write(" -- ==========================================================================\n")
        f.write(f" -- {len(merged)} signaux assignés, organisés par catégorie\n\n")

        for cat, prefixes in CATEGORIES + [('OTHER', [])]:
            if cat not in by_cat:
                continue
            f.write(f"\n -- ===================== {cat} =====================\n\n")
            for sig, pin, direction, io_std in sorted(by_cat[cat]):
                f.write(f"{sig:<28}: {pin:<8}: {direction:<7}: {io_std:<18}:\n")
    print(f"[{out_path}] {len(merged)} signaux, {len(by_cat)} catégories")

def gen_qsf(merged, out_path):
    by_cat = {}
    for sig, (pin, direction, io_std, src) in merged.items():
        by_cat.setdefault(categorize(sig), []).append((sig, pin, io_std))

    with open(out_path, 'w', newline='\r\n') as f:
        f.write("# ============================================================================\n")
        f.write("#  DE2-115 — QSF exhaustif : toutes les assignations de broches\n")
        f.write("#  Généré par tools/merge_pins.py depuis les .pin du SystemCD\n")
        f.write("#  A copier dans le .qsf du projet Quartus.\n")
        f.write("# ============================================================================\n\n")
        f.write('set_global_assignment -name FAMILY "Cyclone IV E"\n')
        f.write('set_global_assignment -name DEVICE EP4CE115F29C7\n\n')
        for cat, prefixes in CATEGORIES + [('OTHER', [])]:
            if cat not in by_cat:
                continue
            f.write(f"\n# ===== {cat} =====\n")
            for sig, pin, io_std in sorted(by_cat[cat]):
                f.write(f'set_location_assignment PIN_{pin} -to {sig}\n')
                if io_std:
                    f.write(f'set_instance_assignment -name IO_STANDARD "{io_std}" -to {sig}\n')
    print(f"[{out_path}] QSF généré")

def main():
    args = sys.argv[1:]
    out = "DE2_115_ALL_PINS.pin"
    dirs = []
    i = 0
    while i < len(args):
        if args[i] == '-o' and i + 1 < len(args):
            out = args[i + 1]; i += 2
        else:
            dirs.append(args[i]); i += 1
    if not dirs:
        print("Usage: python merge_pins.py <dir1> [dir2...] [-o out.pin]"); sys.exit(1)

    merged, conflicts, dups_case = merge_all(dirs)
    if dups_case:
        print(f"{len(dups_case)} doublons de casse fusionnés (ex: {dups_case[0][0]} = {dups_case[0][1]})")
    if conflicts:
        print(f"{len(conflicts)} conflits de broches (1ère occurrence conservée):")
        seen = set()
        for sig, p1, p2, src in conflicts:
            if sig not in seen:
                seen.add(sig)
                print(f"  {sig}: {p1} vs {p2} ({src})")
    gen_pin(merged, out)
    gen_qsf(merged, os.path.splitext(out)[0] + ".qsf")

if __name__ == '__main__':
    main()
