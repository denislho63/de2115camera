import sys, time
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115

ser = de2115._open("COM3")
print("envoi de 'A' toutes les 50 ms pendant 60 s — appuie sur KEY2 pour armer le LA...", flush=True)
t0 = time.time()
n = 0
while time.time() - t0 < 60:
    ser.write(b"A")
    n += 1
    time.sleep(0.05)
    b = ser.read(64)
    if b:
        print(f"recu: {b!r}", flush=True)
print(f"FIN, {n} octets 'A' envoyes", flush=True)
ser.close()
