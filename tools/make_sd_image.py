#!/usr/bin/env python3
"""
make_sd_image.py — Crée une image SD bootable pour le bootloader RISC-V.

Usage:
    python make_sd_image.py app.bin -o sd_image.bin
    # Puis copier sur la SD card (raw, sans file system) :
    #   dd if=sd_image.bin of=/dev/sdX bs=512

L'image contient :
  - [0 .. 2 Mo] : app.bin (programme principal) suivi du marqueur
                   "###RISCV_STARTUP_BOOT_ENTRY###=>"
  - Le bootloader lit les 2 Mo, trouve le marqueur, décale le programme
    au début de la SDRAM et saute dessus.

Avantage : la SD card est un simple dump brut, lisible sur PC
(pas besoin de FAT — copier le fichier directement).
"""

import sys
import struct

MARKER = b"###RISCV_STARTUP_BOOT_ENTRY###=>"
MARKER_LEN = 32
LOAD_SIZE = 2 * 1024 * 1024  # 2 Mo

# Le marqueur fait 30 caractères + on pad à 32 octets
MARKER_PADDED = MARKER + b"\x00" * (MARKER_LEN - len(MARKER))
assert len(MARKER_PADDED) == MARKER_LEN

def main():
    if len(sys.argv) < 4 or sys.argv[2] != "-o":
        print(f"Usage: {sys.argv[0]} <app.bin> -o <sd_image.bin>")
        sys.exit(1)

    app_file = sys.argv[1]
    out_file = sys.argv[3]

    with open(app_file, "rb") as f:
        app_data = f.read()

    if len(app_data) > LOAD_SIZE - MARKER_LEN:
        print(f"Erreur : app.bin trop grand ({len(app_data)} > {LOAD_SIZE - MARKER_LEN})")
        sys.exit(1)

    # Image = app_data + marqueur + padding jusqu'à 2 Mo
    image = bytearray(LOAD_SIZE)
    image[0:len(app_data)] = app_data
    # Le marqueur est placé juste après le programme
    image[len(app_data):len(app_data) + MARKER_LEN] = MARKER_PADDED

    with open(out_file, "wb") as f:
        f.write(image)

    print(f"Image SD créée : {out_file}")
    print(f"  Taille app    : {len(app_data)} octets")
    print(f"  Marqueur à    : offset {len(app_data)} (0x{len(app_data):08X})")
    print(f"  Taille image  : {LOAD_SIZE} octets (2 Mo)")
    print(f"\nCopier sur SD card (raw) :")
    print(f"  dd if={out_file} of=/dev/sdX bs=512 conv=fsync")

if __name__ == "__main__":
    main()
