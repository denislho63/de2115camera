import sys, time
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115

ser = de2115._open("COM3")
print("port ouvert, sonde 40 s — appuie sur KEY2 plusieurs fois...", flush=True)
t0 = time.time()
buf = b""
while time.time() - t0 < 40:
    b = ser.read(256)
    if b:
        buf += b
        print(f"[{time.time()-t0:6.2f}s] {b!r}", flush=True)
print("FIN. total recu:", repr(buf), flush=True)
ser.close()
