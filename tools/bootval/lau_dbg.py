import sys, time
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115, uart_prog

ser = de2115._open("COM3")
print("attente PROG? ...", flush=True)
uart_prog.wait_for(ser, b"PROG?", timeout=60)
print("PROG? OK -> envoi 'L'", flush=True)
ser.write(b"L")
t0 = time.time()
buf = b""
while time.time() - t0 < 15:
    b = ser.read(512)
    if b:
        buf += b
print(f"--- recu apres L ({len(buf)} o) ---", flush=True)
print(repr(buf[:400]), flush=True)
print("...", flush=True)
print(repr(buf[-200:]), flush=True)
# puis test 'U' + 'A'
print("envoi 'U' ...", flush=True)
ser.write(b"U")
time.sleep(0.3)
ser.write(b"A")
t0 = time.time()
buf = b""
while time.time() - t0 < 15:
    b = ser.read(512)
    if b:
        buf += b
print(f"--- recu apres U+A ({len(buf)} o) ---", flush=True)
print(repr(buf[:400]), flush=True)
ser.close()
print("TERMINE", flush=True)
