#!/usr/bin/env python3
"""
uart_prog.py — Programme la DE2-115 via l'UART système (460800 bauds)
sans SD card.

Protocole :
  1. Ouvrir le port série à 460800 bauds
  2. Attendre "RiscV\n" puis "PROG?\n" (pas de SD card)
  3. Envoyer '#' + marqueur "###RISCV_STARTUP_BOOT_ENTRY###=>" + 2 octets pad
  4. Envoyer 64 Ko de app.bin
  5. Le bootloader envoie "UART\n", "SDRAM\n", "Jump\n" puis exécute

Usage:
    python uart_prog.py app.bin --port /dev/ttyUSB0
"""

import sys
import serial
import time

MARKER = b"###RISCV_STARTUP_BOOT_ENTRY###=>"
MARKER_PADDED = MARKER + b"\x00\x00"  # 32 octets
LOAD_SIZE = 64 * 1024  # 64 Ko

def main():
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <app.bin> --port <tty>")
        sys.exit(1)

    app_file = sys.argv[1]
    port = "/dev/ttyUSB0"
    if "--port" in sys.argv:
        port = sys.argv[sys.argv.index("--port") + 1]

    with open(app_file, "rb") as f:
        app_data = f.read()

    if len(app_data) > LOAD_SIZE:
        print(f"Erreur: app.bin trop grand ({len(app_data)} > {LOAD_SIZE})")
        sys.exit(1)

    print(f"Ouverture {port} @ 460800 bauds...")
    ser = serial.Serial(port, 460800, timeout=10)
    time.sleep(0.5)
    ser.reset_input_buffer()

    # Attendre PROG?
    print("Attente de 'PROG?'...")
    buf = b""
    while b"PROG?" not in buf:
        buf += ser.read(1)
        if not buf:
            print("Timeout - pas de réponse du bootloader")
            sys.exit(1)
    print("PROG? reçu. Envoi du marqueur...")

    # Envoyer '#' + reste du marqueur + 64 Ko de données
    payload = b"#" + MARKER_PADDED[1:] + app_data  # '#' + 31 octets marqueur + app
    # En fait le bootloader a déjà reçu le '#', il faut envoyer les 31 suivants
    payload = MARKER_PADDED[1:] + app_data
    ser.write(payload)
    print(f"Envoyé {len(payload)} octets ({len(app_data)} octets app + 31 octets marqueur)")

    # Lire les réponses
    print("Réponses du bootloader:")
    for _ in range(20):
        line = ser.readline()
        if line:
            print(f"  {line.decode(errors='replace').strip()}")
        if b"Jump" in line:
            print("Boot OK !")
            break

    ser.close()

if __name__ == "__main__":
    main()
