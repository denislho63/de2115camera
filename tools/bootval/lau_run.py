import sys, time, json
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115, uart_prog

PORT = "COM3"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lau_run.json")

ser = de2115._open(PORT)
print("port ouvert, attends PROG? (appuie sur KEY0 maintenant)...", flush=True)
try:
    uart_prog.wait_for(ser, b"PROG?", timeout=40)
    print("PROG? recu", flush=True)
    ser.write(b"U")
    time.sleep(0.5)          # armement du LA (trigger compile = bit7 rx_active)
    ser.write(b"A")            # octet de trigger sur RXD
    cap = de2115._read_la_dump(ser, timeout=30)
    print(f"LA count={cap['count']} samples={len(cap['samples'])} sum_ok={cap['sum_ok']}", flush=True)
    d = de2115.decode_uart(cap["samples"], sample_div=1)
    print(json.dumps(d, indent=1, default=str), flush=True)
    with open(OUT, "w") as f:
        json.dump({"capture": {"count": cap["count"], "sum_ok": cap["sum_ok"]}, "uart": d,
                   "samples": cap["samples"]}, f)
    # dump brut des 64 premiers echantillons pour inspection manuelle
    print("samples[0:64] =", [hex(s) for s in cap["samples"][:64]], flush=True)
    nz = [i for i, s in enumerate(cap["samples"]) if s != 0]
    print(f"echantillons non nuls: {len(nz)} / {len(cap['samples'])}"
          + (f"  premiers indices: {nz[:20]}" if nz else ""), flush=True)
finally:
    ser.close()
print("TERMINE", flush=True)
