#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
de2115.py — API Python de pilotage de la carte DE2-115, conçue pour être
appelée par Vibe (ou tout script) :

    import sys; sys.path.insert(0, "tools")
    import de2115

    de2115.program()                                   # programme le .sof (quartus_pgm)
    report = de2115.autotest(port="COM3")              # autotest complet -> dict
    print(report["ok"], report["tests"], report["images"])
    rc = de2115.load_app_file("COM3", "sw/main_app.bin")  # charge l'appli (protocole v2)
    lines = de2115.probe("COM3", seconds=5)          # lit ce que la carte envoie

CLI équivalente :
    python tools/de2115.py program [--sof ...]
    python tools/de2115.py autotest --port COM3 [--prog] [--app main.bin] [--json r.json]
    python tools/de2115.py load --port COM3 app.bin
    python tools/de2115.py probe --port COM3 [--seconds 5]
    python tools/de2115.py autotest --simulate flux.txt   # test hors carte

Prérequis : pyserial. La carte doit être en boot UART (SW[0]=0, pas de SD avec
marqueur) pour recevoir les commandes au prompt PROG?.
"""

import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import serial  # noqa: E402
import uart_prog  # noqa: E402
from autotest_check import run_autotest, program_card, BAUD  # noqa: E402

_HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SOF = os.path.abspath(os.path.join(_HERE, "..", "hw", "DE2115camera.sof"))


def program(sof=None, cable="USB-Blaster", quartus_bin=None):
    """Programme le FPGA via quartus_pgm (USB-Blaster). Retourne True si OK."""
    if sof is None:
        sof = DEFAULT_SOF
    try:
        program_card(os.path.abspath(sof), cable, quartus_bin)
        return True
    except Exception as e:
        print(f"[de2115] program KO: {e}")
        return False


def _open(port, url=None):
    if url:
        return serial.serial_for_url(url, timeout=1)
    return serial.Serial(port, BAUD, timeout=1)


def load_app_file(port, app, url=None):
    """Charge l'appli `app` sur la carte (protocole v2, CRC vérifié).
    Retourne 0 si 'Jump' reçu, 1 sinon."""
    ser = _open(port, url)
    try:
        return uart_prog.load_app(ser, app)
    finally:
        ser.close()


def autotest(port=None, prog=False, app=None, outdir="autotest_out", timeout=240,
             simulate=None, sof=None, cable="USB-Blaster", json_path=None, verbose=True):
    """Autotest complet (commande 'T' au prompt PROG?) -> rapport dict.
    passe prog=True pour programmer le .sof d'abord, app='main.bin' pour
    charger l'appli ensuite. json_path écrit le rapport en JSON."""
    report = run_autotest(port=port, simulate=simulate, prog=prog, sof=sof or DEFAULT_SOF,
                          cable=cable, app=app, outdir=outdir, timeout=timeout,
                          verbose=verbose)
    if json_path:
        with open(json_path, "w") as f:
            json.dump(report, f, indent=2, default=str)
        if verbose:
            print(f"rapport JSON -> {json_path}")
    return report


def probe(port, seconds=5, url=None):
    """Ouvre le port et retourne les lignes reçues pendant `seconds` (sonde)."""
    ser = _open(port, url)
    lines = []
    t0 = time.time()
    try:
        while time.time() - t0 < seconds:
            line = ser.readline()
            if line:
                lines.append(line.decode(errors="replace").rstrip())
    finally:
        ser.close()
    return lines


def main():
    ap = argparse.ArgumentParser(description="Pilotage DE2-115 (API de2115)")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("program", help="programme le .sof via quartus_pgm")
    p.add_argument("--sof", default=None)
    p.add_argument("--cable", default="USB-Blaster")

    p = sub.add_parser("autotest", help="autotest complet via UART (commande 'T')")
    p.add_argument("--port", default=None)
    p.add_argument("--prog", action="store_true")
    p.add_argument("--app", default=None)
    p.add_argument("--outdir", default="autotest_out")
    p.add_argument("--timeout", type=int, default=240)
    p.add_argument("--simulate", default=None, help="flux depuis un fichier (test hors carte)")
    p.add_argument("--sof", default=None)
    p.add_argument("--json", default=None, help="rapport JSON")

    p = sub.add_parser("load", help="charge une appli (protocole v2)")
    p.add_argument("--port", required=True)
    p.add_argument("app")

    p = sub.add_parser("probe", help="lit le port série pendant N secondes")
    p.add_argument("--port", required=True)
    p.add_argument("--seconds", type=float, default=5)

    args = ap.parse_args()
    if args.cmd == "program":
        ok = program(args.sof, args.cable)
        sys.exit(0 if ok else 1)
    if args.cmd == "autotest":
        rep = autotest(port=args.port, prog=args.prog, app=args.app, outdir=args.outdir,
                        timeout=args.timeout, simulate=args.simulate, sof=args.sof,
                        json_path=args.json)
        sys.exit(0 if rep["ok"] else 1)
    if args.cmd == "load":
        sys.exit(load_app_file(args.port, args.app))
    if args.cmd == "probe":
        for l in probe(args.port, args.seconds):
            print(l)
        sys.exit(0)


if __name__ == "__main__":
    main()
