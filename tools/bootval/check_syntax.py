import py_compile, sys, os
for f in [os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "de2115.py")]:
    py_compile.compile(f, doraise=True)
    print("OK", f)
# test rapide de decode_uart sur un signal synthétique : octet 0x41 ('A') 8N1 à 460800
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import de2115
spb = 50_000_000 / 460800  # ~108.5 échantillons/bit à div=1
n = 1024
rxd = [1] * n
start = 100
w = int(round(spb))
for k, b in enumerate([0] + [(0x41 >> j) & 1 for j in range(8)] + [1]):
    for m in range(w):
        idx = start + k * w + m
        if idx < n:
            rxd[idx] = b
samples = []
for i in range(n):
    s = rxd[i] << 1  # bit1 = RXD
    if i == n - 5:
        s |= 1 << 6   # rx_valid
    if 800 <= i < 900:
        s |= 1 << 0   # TXD bas (pas idle) - test
    samples.append(s)
d = de2115.decode_uart(samples, sample_div=1)
print("rx:", d["rx"])
print("tx:", d["tx"])
print("rx_baud:", d["rx_baud"], "tx_baud:", d["tx_baud"], "rx_shift:", hex(d["rx_shift_final"]))
assert d["rx"] and d["rx"][0]["byte"] == 0x41 and d["rx"][0]["ok"], "decode RX KO"
print("decode_uart OK")
