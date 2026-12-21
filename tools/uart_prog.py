#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
uart_prog.py — Charge le programme applicatif sur la DE2-115 via l'UART
système (460800 bauds), sans SD card.

Protocole v2 (bootloader.c, commande '#' au prompt PROG?) :
  PC -> carte : '#' + marqueur 32 o + len u32 LE + crc32(payload) u32 LE
  carte -> PC : "READY\n"
  PC -> carte : payload (len octets)
  carte -> PC : "SDRAM\n" puis "CRC OK\n" (ou "CRC KO\n") puis "Jump\n"
  (en cas d'erreur : "ERR LEN\n", et retour au prompt PROG?)

CRC32 = zlib.crc32 (poly 0xEDB88320 réfléchi, init/xorout 0xFFFFFFFF),
identique au crc32_update() du bootloader.

Usage :
    python uart_prog.py app.bin --port COM3
    python uart_prog.py app.bin --port /dev/ttyUSB0
"""

import argparse
import struct
import sys
import time
import zlib

import serial

BAUD = 460800
MARKER = b"###RISCV_STARTUP_BOOT_ENTRY###=>"
assert len(MARKER) == 32, "le marqueur doit faire exactement 32 octets (MARKER_LEN du bootloader)"
LOAD_SIZE = 64 * 1024                          # 64 Ko max


def wait_for(ser, tokens, buf=b"", timeout=60):
    """Lit le port jusqu'à trouver l'un des tokens (bytes) dans le flux.
    Retourne (index_du_token, buffer_complet). Lève TimeoutError sinon."""
    if isinstance(tokens, (bytes, bytearray)):
        tokens = [tokens]
    t0 = time.time()
    while True:
        for i, tok in enumerate(tokens):
            if tok in buf:
                return i, buf
        if time.time() - t0 > timeout:
            raise TimeoutError(f"timeout en attendant {tokens}, reçu: {buf[-200:]!r}")
        chunk = ser.read(256)
        if chunk:
            buf += chunk


def load_app(ser, app_path, verbose=True):
    """Envoie app_path à la carte déjà au prompt PROG? (ou attendant PROG?).
    Retourne 0 si 'Jump' reçu (CRC OK), 1 sinon."""
    with open(app_path, "rb") as f:
        data = f.read()
    if not data:
        print("Erreur: fichier app vide")
        return 1
    if len(data) > LOAD_SIZE:
        print(f"Erreur: app trop grand ({len(data)} > {LOAD_SIZE} octets)")
        return 1
    crc = zlib.crc32(data) & 0xFFFFFFFF
    if verbose:
        print(f"app={app_path} len={len(data)} crc32={crc:08X}")

    # 1. attendre le prompt
    i, buf = wait_for(ser, b"PROG?", timeout=30)
    if verbose:
        print("PROG? reçu")

    # 2. envoyer '#' + marqueur 32 o + en-tête len/crc
    ser.write(b"#" + MARKER + struct.pack("<II", len(data), crc))

    # 3. attendre READY (ou ERR LEN)
    i, buf = wait_for(ser, [b"READY", b"ERR LEN"], buf, timeout=10)
    if i == 1:
        print("Carte: ERR LEN (longueur invalide)")
        return 1
    if verbose:
        print("READY reçu, envoi du payload...")

    # 4. envoyer le payload
    ser.write(data)
    ser.flush()

    # 5. attendre le verdict CRC
    i, buf = wait_for(ser, [b"CRC OK", b"CRC KO"], buf, timeout=30)
    if i == 1:
        print("Carte: CRC KO — payload corrompu, pas de saut")
        return 1
    if verbose:
        print("CRC OK")

    # 6. attendre le saut
    i, buf = wait_for(ser, b"Jump", buf, timeout=10)
    if verbose:
        print("Jump reçu — l'application démarre sur la carte")
    return 0


def main():
    ap = argparse.ArgumentParser(description="Charge une appli sur la DE2-115 via l'UART sys (protocole v2)")
    ap.add_argument("app", help="fichier binaire de l'application (<= 64 Ko)")
    ap.add_argument("--port", required=True, help="port série ex. COM3 ou /dev/ttyUSB0")
    ap.add_argument("--url", default=None, help="URL pyserial alternative ex. socket://127.0.0.1:5000")
    args = ap.parse_args()

    if args.url:
        ser = serial.serial_for_url(args.url, timeout=1)
    else:
        ser = serial.Serial(args.port, BAUD, timeout=1)
    try:
        rc = load_app(ser, args.app)
    finally:
        ser.close()
    sys.exit(rc)


if __name__ == "__main__":
    main()
