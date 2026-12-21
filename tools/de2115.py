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
    # RS-232 3 fils : RX/TX seuls — pas de DTR/RTS/CTS/DSR, pas de XON/XOFF
    kw = dict(timeout=1, rtscts=False, dsrdtr=False, xonxoff=False)
    if url:
        ser = serial.serial_for_url(url, **kw)
    else:
        ser = serial.Serial(port, BAUD, **kw)
    ser.rts = False   # ne pas activer les signaux de contrôle
    ser.dtr = False
    return ser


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


def la_capture(port, timeout=30, url=None):
    """Envoie 'L' au prompt PROG? et parse le bloc DUMP LA.
    Retourne {"count": int, "samples": [int 16 bits], "sum_ok": bool}."""
    import re
    ser = _open(port, url)
    try:
        uart_prog.wait_for(ser, b"PROG?", timeout=timeout)
        ser.write(b"L")
        buf = b""
        hdr = re.compile(rb"DUMP LA ([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8})")
        end = re.compile(rb"DUMP END SUM=([0-9A-Fa-f]{8})")
        hexline = re.compile(rb"^[0-9A-Fa-f]+$")
        data = bytearray()
        state = 0
        t0 = time.time()
        while time.time() - t0 < timeout:
            line = ser.readline().strip()
            if not line:
                continue
            if state == 0:
                m = hdr.match(line)
                if m:
                    count = int(m.group(1), 16)
                    state = 1
            elif state == 1:
                m = end.search(line)
                if m:
                    sum_ok = (sum(data) & 0xFFFFFFFF) == int(m.group(1), 16)
                    samples = [data[i] | (data[i + 1] << 8) for i in range(0, len(data) - 1, 2)]
                    return {"count": count, "samples": samples, "sum_ok": sum_ok}
                if hexline.match(line) and len(line) % 2 == 0:
                    data.extend(bytes.fromhex(line.decode()))
        raise TimeoutError("pas de DUMP LA complet reçu")
    finally:
        ser.close()


def analyze_vga(samples, sample_div=2):
    """Analyse les timings VGA capturés (mode LA_VGA_MODE, la_config.v).
    bits : 0=clk 1=HS 2=blank_n 3=R0 4=G0 5=B0 6=VS.
    1 échantillon = sample_div pixels (div=2 -> 1 éch/px).
    Retourne un dict de mesures + verdict vs 640x480@60 (H_TOTAL=800, HS=96...)."""
    n = len(samples)
    hs = [(s >> 1) & 1 for s in samples]
    vs = [(s >> 6) & 1 for s in samples]
    bl = [(s >> 2) & 1 for s in samples]
    clk = [s & 1 for s in samples]

    def edges(sig):
        fall, rise = [], []
        for i in range(1, n):
            if sig[i - 1] == 1 and sig[i] == 0:
                fall.append(i)
            if sig[i - 1] == 0 and sig[i] == 1:
                rise.append(i)
        return fall, rise

    hs_f, hs_r = edges(hs)
    vs_f, vs_r = edges(vs)
    bl_f, bl_r = edges(bl)
    periods = [b - a for a, b in zip(hs_f, hs_f[1:])]
    hs_low = [r - f for f, r in zip(hs_f, hs_r) if r > f]
    vs_low = [r - f for f, r in zip(vs_f, vs_r) if r > f]
    bl_low = [r - f for f, r in zip(bl_f, bl_r) if r > f]
    clk_toggles = sum(1 for i in range(1, n) if clk[i] != clk[i - 1])

    px = sample_div / 2  # pixels par échantillon : fs=50M/div, pixel=25M -> px = 25M/fs = div/2
    r = {
        "n": n,
        "hs_period_px": [p * px for p in periods],
        "hs_sync_low_px": [w * px for w in hs_low],
        "vs_sync_low_px": [w * px for w in vs_low],
        "blank_low_px": [w * px for w in bl_low],
        "clk_toggles": clk_toggles,
    }
    exp = {"hs_period": 800, "hs_sync": 96, "blank_low": 160, "vs_sync_lines": 2}
    ok = True
    if periods:
        r["hs_period_ok"] = all(abs(p * px - exp["hs_period"]) <= 2 * px for p in periods)
        ok &= r["hs_period_ok"]
    if hs_low:
        r["hs_sync_ok"] = all(abs(w * px - exp["hs_sync"]) <= 2 * px for w in hs_low)
        ok &= r["hs_sync_ok"]
    if bl_low:
        r["blank_ok"] = all(abs(w * px - exp["blank_low"]) <= 2 * px for w in bl_low)
        ok &= r["blank_ok"]
    if vs_low:
        # vsync = 2 lignes = 1600 px
        r["vs_sync_ok"] = all(abs(w * px - 1600) <= 4 * px for w in vs_low)
        ok &= r["vs_sync_ok"]
    r["clk_ok"] = clk_toggles > n // 4
    ok &= r["clk_ok"]
    r["ok"] = ok
    return r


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

    p = sub.add_parser("la", help="capture analyseur logique (commande 'L') + analyse VGA")
    p.add_argument("--port", required=True)
    p.add_argument("--div", type=int, default=2, help="LA_SAMPLE_DIV du .sof (défaut 2 en mode VGA)")
    p.add_argument("--analyze", action="store_true", help="analyse les timings VGA (mode LA_VGA_MODE)")
    p.add_argument("--json", default=None)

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
    if args.cmd == "la":
        cap = la_capture(args.port)
        print(f"LA: count={cap['count']} echantillons={len(cap['samples'])} sum_ok={cap['sum_ok']}")
        result = {"capture": {"count": cap["count"], "n": len(cap["samples"]), "sum_ok": cap["sum_ok"]}}
        if args.analyze:
            a = analyze_vga(cap["samples"], sample_div=args.div)
            result["vga"] = a
            print(f"HS period (px)   : {a['hs_period_px']}  attendu 800  -> {'OK' if a.get('hs_period_ok') else 'KO'}")
            print(f"HS sync low(px): {a['hs_sync_low_px']}  attendu 96   -> {'OK' if a.get('hs_sync_ok') else 'KO'}")
            print(f"BLANK low (px) : {a['blank_low_px']}  attendu 160  -> {'OK' if a.get('blank_ok') else 'KO'}")
            print(f"VS sync low(px): {a['vs_sync_low_px']}  attendu 1600 (2 lignes) -> {'OK' if a.get('vs_sync_ok') else 'KO'}")
            print(f"CLK toggles    : {a['clk_toggles']}       -> {'OK' if a.get('clk_ok') else 'KO'}")
            print(f"VERDICT VGA    : {'OK' if a['ok'] else 'KO'}")
        if args.json:
            with open(args.json, "w") as f:
                json.dump(result, f, indent=2, default=str)
        sys.exit(0 if (not args.analyze or result.get("vga", {}).get("ok")) else 1)


if __name__ == "__main__":
    main()
