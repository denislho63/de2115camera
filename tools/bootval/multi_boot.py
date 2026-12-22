import sys, time
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115

ser = de2115._open("COM3")
t0 = time.time()
buf = b""
nprog = 0
while time.time() - t0 < 100:
    b = ser.read(512)
    if b:
        buf += b
        nprog += b.count(b"PROG?")
        print(f"[{time.time()-t0:6.1f}s] {b!r}", flush=True)
print(f"FIN — {nprog} PROG? reçus", flush=True)
ser.close()
