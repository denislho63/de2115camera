V_VISIBLE = 480
N = V_VISIBLE * 160  # groupes par trame = 640*480/4 = 76800

def run(fixed):
    rd_x, rd_y = 0, 0
    out = []
    for _ in range(N):
        out.append(rd_y * 640 + rd_x)
        if fixed:
            if rd_x < 636: rd_x += 4
            else: rd_x = 0; rd_y = 0 if rd_y == V_VISIBLE - 1 else rd_y + 1
        else:
            if rd_x <= 636: rd_x += 4
            else: rd_x = 0; rd_y = 0 if rd_y == V_VISIBLE - 1 else rd_y + 1
    return out

for fixed in (False, True):
    f = run(fixed)
    dup = len(f) - len(set(f))
    mono = all(f[i+1] == f[i] + 4 for i in range(len(f)-1))
    print(f"fixed={fixed}: groupes/trame={len(f)} doublons={dup} strictement +4={mono} "
          f"dernier={f[-1]} attendu={640*480-4} couvrent={4*len(f)} px (attendu 307200)")
