#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
autotest_check.py — Validation automatique de la DE2-115 via l'UART système.

Principe :
  1. (option --prog) programme le .sof via quartus_pgm (USB-Blaster)
  2. ouvre le port série 460800 8N1
  3. attend le prompt "PROG?" du bootloader, envoie 'T'
  4. collecte le flux : lignes "AT ..." (autotest) + blocs "DUMP ..." (dumps)
  5. vérifie : 8 tests OK, "AT END ... FAIL=0 FAILMASK=00000000",
     2 dumps d'images (SRAM 50000000 couleur, 5004B000 gris, 0x4B000 octets)
     avec SUM cohérent
  6. sauvegarde cam_color.ppm (RGB8 RRRGGGBB -> RGB24) et cam_gray.pgm
  7. exit 0 si tout est OK, 1 sinon (utilisable en CI)

API réutilisable (pour Vibe / autres scripts) :
    from autotest_check import run_autotest
    report = run_autotest(port="COM3", prog=False, app=None, outdir="autotest_out")
    # report = {"ok": bool, "tests": {...}, "at_end": {...}, "dumps": [...],
    #           "images": {...}, "errors": [...]}

Usage CLI :
  python tools/autotest_check.py --port COM3 [--prog] [--app main.bin] [--json report.json]
  python tools/autotest_check.py --simulate flux.txt --outdir out   # test hors carte
"""

import argparse
import json
import os
import re
import subprocess
import sys
import time

BAUD = 460800
IMG_W, IMG_H = 640, 480
IMG_SIZE = IMG_W * IMG_H            # 0x4B000
FB1 = 0x50000000                     # bloc 1 : image couleur RGB8
FB2 = 0x5004B000                     # bloc 2 : image grise 8 bits

RE_PROG = re.compile(rb"PROG\?")
RE_AT_RUN = re.compile(rb"AT (\d+) RUN (.+)")
RE_AT_RES = re.compile(rb"AT (\d+) (OK|FAIL) ([0-9A-F]{8})")
RE_AT_END = re.compile(rb"AT END PASS=(\d+) FAIL=(\d+) PASSMASK=([0-9A-F]{8}) FAILMASK=([0-9A-F]{8})")
RE_DUMP_HDR = re.compile(rb"DUMP (\S+) ([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8})")
RE_DUMP_END = re.compile(rb"DUMP END SUM=([0-9A-Fa-f]{8})")
RE_HEXLINE = re.compile(rb"^[0-9A-Fa-f]+$")


def rgb8_to_rgb24(b):
    """RRRGGGBB -> (r,g,b) 8 bits (réplication de bits)."""
    r3 = (b >> 5) & 0x7
    g3 = (b >> 2) & 0x7
    b2 = b & 0x3
    r = (r3 << 5) | (r3 << 2) | (r3 >> 1)
    g = (g3 << 5) | (g3 << 2) | (g3 >> 1)
    bb = (b2 << 6) | (b2 << 4) | (b2 << 2) | b2
    return r, g, bb


def save_ppm(path, data):
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (IMG_W, IMG_H))
        out = bytearray(IMG_SIZE * 3)
        for i, b in enumerate(data):
            r, g, bb = rgb8_to_rgb24(b)
            out[3 * i] = r
            out[3 * i + 1] = g
            out[3 * i + 2] = bb
        f.write(out)


def save_pgm(path, data):
    with open(path, "wb") as f:
        f.write(b"P5\n%d %d\n255\n" % (IMG_W, IMG_H))
        f.write(bytes(data))


def stats(data):
    if not data:
        return None
    return {"min": min(data), "max": max(data), "mean": round(sum(data) / len(data), 1)}


def program_card(sof, cable="USB-Blaster", quartus_bin=None):
    if quartus_bin is None:
        quartus_bin = os.environ.get("QUARTUS_BIN", r"C:\intelFPGA_lite\20.1\quartus\bin64")
    pgm = os.path.join(quartus_bin, "quartus_pgm.exe")
    if not os.path.exists(pgm):
        pgm = os.path.join(quartus_bin, "quartus_pgm")
    print(f"[prog] {pgm} -c {cable} -m JTAG -o p;{sof}")
    subprocess.run([pgm, "-c", cable, "-m", "JTAG", "-o", f"p;{sof}"], check=True)


def run_autotest(port=None, simulate=None, prog=False, sof=None, cable="USB-Blaster",
                 app=None, outdir="autotest_out", timeout=240, verbose=True):
    """Lance la validation et retourne un rapport (dict).
    port=None + simulate=None -> erreur. simulate=fichier -> test hors carte (pas de --prog/--app)."""
    import serial  # import local : le mode --simulate n'a pas besoin de pyserial

    report = {"ok": False, "tests": {}, "at_end": None, "dumps": [], "images": {},
              "app_rc": None, "errors": []}
    if sof is None:
        sof = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "..", "hw", "DE2115camera.sof")
    if prog:
        if simulate:
            raise ValueError("--prog incompatible avec --simulate")
        program_card(os.path.abspath(sof), cable)
        time.sleep(3)  # reset + boot

    os.makedirs(outdir, exist_ok=True)
    if simulate:
        ser = open(simulate, "rb")
        if verbose:
            print(f"[sim ] lecture du flux depuis {simulate}")
    else:
        if not port:
            raise ValueError("port requis (ou simulate=)")
        # RS-232 3 fils : RX/TX seuls — pas de DTR/RTS/CTS/DSR, pas de XON/XOFF
        ser = serial.Serial(port, BAUD, timeout=1, rtscts=False, dsrdtr=False, xonxoff=False)
        ser.rts = False
        ser.dtr = False
        if verbose:
            print(f"[uart] {port} @ {BAUD} bauds — attente du prompt PROG? ...")

    results = {}
    dumps = []
    img_data = {FB1: None, FB2: None}   # images 640x480 reçues
    at_end = None
    cam_end = False
    t0 = time.time()

    def readline():
        return ser.readline().strip()

    # ---- attente du prompt PROG? ----
    found_prog = False
    while time.time() - t0 < timeout:
        line = readline()
        if line and verbose:
            print("  <-", line.decode(errors="replace"))
        if RE_PROG.search(line):
            found_prog = True
            break
        if simulate and not line:
            break
    if not found_prog:
        report["errors"].append("prompt PROG? non reçu (timeout)")
        ser.close()
        report["ok"] = False
        return report

    if not simulate:
        if verbose:
            print("[uart] envoi de 'T' (autotest complet + caméra)")
        ser.write(b"T")

    # ---- collecte du flux jusqu'à AT CAM END ----
    dump = None
    while time.time() - t0 < timeout:
        line = readline()
        if not line:
            if simulate:
                break
            continue
        if dump is not None:
            m = RE_DUMP_END.search(line)
            if m:
                data = bytes(dump[3])
                ok = (sum(data) & 0xFFFFFFFF) == int(m.group(1), 16) and len(data) == dump[2]
                dumps.append({"src": dump[0].decode(), "addr": dump[1],
                              "size": dump[2], "sum_ok": ok, "nbytes": len(data)})
                if verbose:
                    print(f"  [DUMP] {dump[0].decode()} addr=0x{dump[1]:08X} size={dump[2]} "
                          f"sum_ok={ok} ({len(data)} o)")
                if dump[2] == IMG_SIZE and dump[1] in img_data:
                    img_data[dump[1]] = data
                dump = None
            elif RE_HEXLINE.match(line) and len(line) % 2 == 0:
                dump[3].extend(bytes.fromhex(line.decode()))
            elif verbose:
                print("  <-", line.decode(errors="replace"))
            continue

        m = RE_DUMP_HDR.match(line)
        if m:
            dump = (m.group(1), int(m.group(2), 16), int(m.group(3), 16), bytearray())
            continue
        m = RE_AT_RUN.match(line)
        if m:
            if verbose:
                print(f"  [RUN ] test {m.group(1).decode()}: {m.group(2).decode()}")
            continue
        m = RE_AT_RES.match(line)
        if m:
            i, status, detail = int(m.group(1)), m.group(2).decode(), m.group(3).decode()
            results[i] = {"ok": status == "OK", "detail": detail}
            if verbose:
                print(f"  [{'OK ' if status == 'OK' else 'KO '}] test {i}: {detail}")
            continue
        m = RE_AT_END.match(line)
        if m:
            at_end = {"pass": int(m.group(1)), "fail": int(m.group(2)),
                      "pass_mask": int(m.group(3), 16), "fail_mask": int(m.group(4), 16)}
            if verbose:
                print(f"  [END ] {at_end}")
            continue
        if line.startswith(b"AT CAM END"):
            cam_end = True
            if verbose:
                print("  [CAM ] séquence caméra terminée")
            break
        if verbose and line:
            print("  <-", line.decode(errors="replace"))

    # ---- chargement optionnel de l'appli (protocole v2) ----
    app_rc = None
    if app and not simulate:
        import uart_prog
        if verbose:
            print(f"[uart] chargement de l'appli {app} (protocole v2) ...")
        app_rc = uart_prog.load_app(ser, app, verbose=verbose)
        if verbose:
            print(f"[app ] load_app -> rc={app_rc}")

    ser.close()

    # ---- verdict ----
    errors = report["errors"]
    if not cam_end:
        errors.append("flux tronqué avant AT CAM END (timeout)")
    if at_end is None:
        errors.append("pas de ligne AT END")
    elif at_end["fail"] != 0 or at_end["fail_mask"] != 0:
        errors.append(f"AT END fail={at_end['fail']} fail_mask=0x{at_end['fail_mask']:08X}")
    for i in range(8):
        if i not in results:
            errors.append(f"test {i} sans résultat")
        elif not results[i]["ok"]:
            errors.append(f"test {i} KO (detail={results[i]['detail']})")
    if app_rc is not None and app_rc != 0:
        errors.append("chargement de l'appli échoué (CRC KO / pas de Jump)")

    img1 = next((d for d in dumps if d["src"] == "SRAM" and d["addr"] == FB1 and d["size"] == IMG_SIZE), None)
    img2 = next((d for d in dumps if d["src"] == "SRAM" and d["addr"] == FB2 and d["size"] == IMG_SIZE), None)
    if img1 is None:
        errors.append("dump image couleur (SRAM 50000000, 0x4B000) absent")
    else:
        if not img1["sum_ok"]:
            errors.append("dump image couleur: SUM incohérent")
        p = os.path.join(outdir, "cam_color.ppm")
        save_ppm(p, img_data[FB1])
        report["images"]["color"] = {"path": p, "stats": stats(img_data[FB1])}
        if verbose:
            print(f"image couleur -> {p}  ({report['images']['color']['stats']})")
    if img2 is None:
        errors.append("dump image grise (SRAM 5004B000, 0x4B000) absent")
    else:
        if not img2["sum_ok"]:
            errors.append("dump image grise: SUM incohérent")
        p = os.path.join(outdir, "cam_gray.pgm")
        save_pgm(p, img_data[FB2])
        report["images"]["gray"] = {"path": p, "stats": stats(img_data[FB2])}
        if verbose:
            print(f"image grise   -> {p}  ({report['images']['gray']['stats']})")

    report["tests"] = {str(k): v for k, v in sorted(results.items())}
    report["at_end"] = at_end
    report["dumps"] = dumps
    report["app_rc"] = app_rc
    report["ok"] = not errors

    if verbose:
        print("=" * 60)
        if errors:
            print("ECHEC:")
            for e in errors:
                print("  -", e)
        else:
            print("SUCCES: 8/8 tests OK, AT END FAIL=0, 2 images reçues et validées (SUM ok)"
                  + (", appli chargée" if app_rc == 0 else ""))
    return report


def main():
    ap = argparse.ArgumentParser(description="Validation automatique DE2-115 (autotest UART)")
    ap.add_argument("--port", default=None, help="port série ex. COM3 ou /dev/ttyUSB0")
    ap.add_argument("--prog", action="store_true", help="programmer le .sof avant (quartus_pgm)")
    ap.add_argument("--sof", default=None, help="chemin du .sof (défaut ../hw/DE2115camera.sof)")
    ap.add_argument("--cable", default="USB-Blaster")
    ap.add_argument("--outdir", default="autotest_out")
    ap.add_argument("--timeout", type=int, default=240, help="timeout global (s)")
    ap.add_argument("--simulate", default=None,
                    help="lire le flux depuis un fichier au lieu du port série (test du parser)")
    ap.add_argument("--app", default=None,
                    help="après les tests, charger cette appli via le protocole UART v2 (uart_prog.load_app)")
    ap.add_argument("--json", default=None, help="écrire le rapport JSON dans ce fichier")
    args = ap.parse_args()
    if not args.simulate and not args.port:
        ap.error("--port est requis (ou --simulate FICHIER pour un test hors carte)")

    report = run_autotest(port=args.port, simulate=args.simulate, prog=args.prog, sof=args.sof,
                          cable=args.cable, app=args.app, outdir=args.outdir,
                          timeout=args.timeout)
    if args.json:
        with open(args.json, "w") as f:
            json.dump(report, f, indent=2, default=str)
        print(f"rapport JSON -> {args.json}")
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
