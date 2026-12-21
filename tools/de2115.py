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


def _read_la_dump(ser, timeout=30):
    """Parse le bloc DUMP LA sur le port série ouvert.
    Retourne {"count": int, "samples": [int 16 bits], "sum_ok": bool}."""
    import re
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


def la_capture(port, timeout=30, url=None):
    """Envoie 'L' au prompt PROG? et parse le bloc DUMP LA.
    Retourne {"count": int, "samples": [int 16 bits], "sum_ok": bool}."""
    ser = _open(port, url)
    try:
        uart_prog.wait_for(ser, b"PROG?", timeout=timeout)
        ser.write(b"L")
        return _read_la_dump(ser, timeout)
    finally:
        ser.close()


def la_uart_capture(port, byte=b"A", timeout=30, url=None, arm_delay=0.3):
    """Mode LA_UART_MODE : envoie 'U' (LA armé avec le trigger compilé, ex: start bit RX),
    attend que la carte soit armée, envoie `byte` pour déclencher, puis parse le DUMP LA."""
    ser = _open(port, url)
    try:
        uart_prog.wait_for(ser, b"PROG?", timeout=timeout)
        ser.write(b"U")
        time.sleep(arm_delay)      # la carte arme le LA en quelques µs
        ser.write(byte)             # octet de trigger (front start sur RXD)
        return _read_la_dump(ser, timeout)
    finally:
        ser.close()


def decode_uart(samples, sample_div=1, baud=460800, clk=50_000_000):
    """Décode une capture LA en mode LA_UART_MODE (la_config.v).
    bits : 0=TXD 1=RXD 2=rxd_sync2 3=tx_wr 4=rx_rd 5=tx_busy 6=rx_valid 7=rx_active
           bits 15..8 = rx_shift[7:0]
    Retourne un dict : octets RX/TX décodés, largeur de bit mesurée (baud effectif),
    compteurs de strobes HW, octet final de rx_shift."""
    n = len(samples)
    fs = clk / sample_div
    spb = fs / baud                      # échantillons par bit théorique

    def sig(b):
        return [(s >> b) & 1 for s in samples]

    txd, rxd, sync2 = sig(0), sig(1), sig(2)
    tx_wr, rx_rd, tx_busy, rx_valid, rx_active = sig(3), sig(4), sig(5), sig(6), sig(7)

    def rises(s):
        return sum(1 for i in range(1, n) if s[i] == 1 and s[i - 1] == 0)

    def decode(sig_line):
        """Détecte les bits start (front descendant) et décode 8N1."""
        out = []
        i = 1
        while i < n:
            if sig_line[i - 1] == 1 and sig_line[i] == 0:
                byte = 0
                ok = True
                for k in range(8):
                    c = int(i + (k + 1.5) * spb)   # centre du bit de donnée k (start = bit 0)
                    if c >= n:
                        ok = False
                        break
                    byte |= (sig_line[c] & 1) << k
                stop = int(i + 10.5 * spb)         # centre du bit de stop
                # fenêtre 1024 éch = 9,4 bits @div1 : le stop peut être hors fenêtre -> "inconnu"
                stop_ok = None if stop >= n else bool(sig_line[stop])
                widths, j, last = [], i + 1, i
                while j < n and len(widths) < 12:
                    if sig_line[j] != sig_line[j - 1]:
                        widths.append(j - last)
                        last = j
                    j += 1
                out.append({"start": i, "byte": byte,
                            "char": chr(byte) if 32 <= byte < 127 else ".",
                            "stop_ok": stop_ok, "ok": ok and stop_ok is not False,
                            "edge_widths": widths[:10]})
                i = max(i + 1, int(i + 10 * spb))   # saute l'octet (start+8 data+stop = 10 bits)
            else:
                i += 1
        return out

    rx, tx = decode(rxd), decode(txd)

    def med_baud(frames):
        ws = [w for f in frames for w in f["edge_widths"]]
        if not ws:
            return None
        ws.sort()
        med = ws[len(ws) // 2]
        return baud * spb / med if med else None

    rx_shift_final = (samples[-1] >> 8) & 0xFF if n else 0
    return {
        "n": n, "spb": round(spb, 2), "fs_mhz": round(fs / 1e6, 3),
        "rx": rx, "tx": tx,
        "rx_baud": med_baud(rx), "tx_baud": med_baud(tx),
        "rx_shift_final": rx_shift_final,
        "rxd_idle_high": all(v == 1 for v in rxd),
        "txd_idle_high": all(v == 1 for v in txd),
        "n_tx_wr": rises(tx_wr), "n_rx_rd": rises(rx_rd),
        "n_rx_valid": rises(rx_valid), "n_rx_active": rises(rx_active),
        "n_tx_busy": rises(tx_busy),
        "sync2_follows_rxd": sum(1 for i in range(n) if sync2[i] != rxd[i]),
    }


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

    p = sub.add_parser("lau", help="capture LA en mode UART (commande 'U' + octet de trigger) + décodage 8N1")
    p.add_argument("--port", required=True)
    p.add_argument("--div", type=int, default=1, help="LA_SAMPLE_DIV du .sof (défaut 1 en mode UART)")
    p.add_argument("--byte", default="A", help="octet envoyé après 'U' pour déclencher le LA (défaut 'A')")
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
    if args.cmd == "lau":
        cap = la_uart_capture(args.port, byte=args.byte.encode("latin1")[:1])
        print(f"LA: count={cap['count']} echantillons={len(cap['samples'])} sum_ok={cap['sum_ok']}")
        d = decode_uart(cap["samples"], sample_div=args.div)
        result = {"capture": {"count": cap["count"], "n": len(cap["samples"]), "sum_ok": cap["sum_ok"]},
                  "uart": d}
        print(f"fs={d['fs_mhz']} MHz  echantillons/bit theo={d['spb']}")
        print(f"RXD pin idle haut : {d['rxd_idle_high']}   TXD pin idle haut : {d['txd_idle_high']}")
        print(f"RX decodes       : {[(f['char'], hex(f['byte']), 'OK' if f['ok'] else 'KO') for f in d['rx']]}")
        print(f"TX decodes       : {[(f['char'], hex(f['byte']), 'OK' if f['ok'] else 'KO') for f in d['tx']]}")
        if d["rx_baud"]:
            print(f"RX baud mesure   : {d['rx_baud']:.0f}  (attendu 460800)")
        if d["tx_baud"]:
            print(f"TX baud mesure   : {d['tx_baud']:.0f}  (attendu 460800)")
        print(f"rx_shift final   : {d['rx_shift_final']:#04x}   ecarts rxd_sync2/RXD: {d['sync2_follows_rxd']}")
        print(f"strobes HW       : tx_wr={d['n_tx_wr']} rx_rd={d['n_rx_rd']} rx_valid={d['n_rx_valid']} "
              f"rx_active={d['n_rx_active']} tx_busy={d['n_tx_busy']}")
        if args.json:
            with open(args.json, "w") as f:
                json.dump(result, f, indent=2, default=str)
        ok = bool(d["rx"]) and all(f["ok"] for f in d["rx"])
        sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
