# Sim cycle-accurate (10ns) : pont 32->16 (soc_core) + sram_interface + vga_controller + puce SRAM
# But : reproduire l'écriture rapide vga_putchar pendant l'affichage et voir le rendu VGA.

MEMW = 1 << 19  # 512K mots 16 bits
K_CLR = 3      # nb de cycles de suppression des push après resync (paramétrable)
DISABLE_RESYNC = False

# ---------------- puce SRAM ----------------
class Chip:
    def __init__(self):
        self.mem = [0] * MEMW
    def pins_to_dq(self, ce_n, oe_n, addr, dq_oe, dq_out):
        if ce_n == 0 and oe_n == 0:
            return self.mem[addr & (MEMW - 1)]
        return None  # Z
    def write(self, ce_n, we_n, addr, dq):
        if ce_n == 0 and we_n == 0:
            self.mem[addr & (MEMW - 1)] = dq

# ---------------- sram_interface ----------------
class SramIf:
    def __init__(self):
        self.req_sync = [0, 0, 0]
        self.addr_s1 = 0; self.addr_s2 = 0
        self.wdata_s1 = 0; self.wdata_s2 = 0
        self.we_s1 = 0; self.we_s2 = 0
        self.ack_sync = [0, 0, 0]
        self.rdata_vga = 0; self.rdata_s1 = 0
        self.sys_ready = 0; self.sys_rdata = 0
        self.sys_active = 0; self.sys_st = 0; self.sys_tail = 0
        self.vga_data = 0; self.vga_data_valid = 0
        self.vga_data_d = 0; self.vga_valid_d = 0
        self.ack_vga = 0
        self.CE_N = 1; self.OE_N = 1; self.WE_N = 1
        self.dq_oe = 0; self.dq_out = 0
        self.vga_lock = 0

    def comb(self, vga_addr):
        sys_addr = self.addr_s2 if self.sys_active else vga_addr
        return sys_addr & (MEMW - 1)

    def vga_edge(self, sys_req, sys_addr, sys_wdata, sys_we, vga_addr, chip):
        # pipeline : le contrôleur lit les valeurs du cycle PRÉCÉDENT
        self.vga_data_d = self.vga_data
        self.vga_valid_d = self.vga_data_valid
        # valeurs pré-front
        req_pulse = self.req_sync[0] & ~self.req_sync[1]
        addr = self.comb(vga_addr)
        dq = chip.pins_to_dq(self.CE_N, self.OE_N, addr, self.dq_oe, self.dq_out)
        if dq is None:
            dq = self.dq_out if self.dq_oe else 0  # Z -> on prend ce qui drive (rien en lecture)
        # front montant clk_vga
        new = {}
        new['ack_vga'] = 0
        if not self.sys_active:
            if self.vga_lock:
                new['CE_N'] = 1; new['OE_N'] = 1; new['WE_N'] = 1; new['dq_oe'] = 0
                new['vga_data'] = 0; new['vga_data_valid'] = 0
            else:
                new['CE_N'] = 0; new['OE_N'] = 0; new['WE_N'] = 1; new['dq_oe'] = 0
                new['vga_data'] = dq
                new['vga_data_valid'] = 0 if self.sys_tail else 1
                new['sys_tail'] = 0
            if req_pulse:
                new['sys_active'] = 1; new['sys_st'] = 0
                new['vga_data_valid'] = 0
        else:
            new['vga_data_valid'] = 0
            if self.sys_st == 0:
                new['CE_N'] = 0
                if self.we_s2:
                    new['WE_N'] = 0; new['OE_N'] = 1; new['dq_oe'] = 1; new['dq_out'] = self.wdata_s2
                else:
                    new['WE_N'] = 1; new['OE_N'] = 0; new['dq_oe'] = 0
                new['sys_st'] = 1
            else:
                if not self.we_s2:
                    new['rdata_vga'] = dq
                new['CE_N'] = 1; new['WE_N'] = 1; new['OE_N'] = 1; new['dq_oe'] = 0
                new['ack_vga'] = 1
                new['sys_active'] = 0; new['sys_st'] = 0; new['sys_tail'] = 1
        # registres CDC
        new['req_sync'] = [sys_req, self.req_sync[0], self.req_sync[1]]
        new['addr_s1'] = sys_addr; new['addr_s2'] = self.addr_s1
        new['wdata_s1'] = sys_wdata; new['wdata_s2'] = self.wdata_s1
        new['we_s1'] = sys_we; new['we_s2'] = self.we_s1
        # applique
        for k, v in new.items():
            setattr(self, k, v)
        # écriture puce (front WE_N montant) : la puce écrit tant que CE_N=0,WE_N=0
        chip.write(self.CE_N, self.WE_N, addr, self.dq_out if self.dq_oe else 0)

    def sys_edge(self, ack_from_vga, rdata_from_vga):
        ack_pulse = self.ack_sync[0] & ~self.ack_sync[1]
        new = {}
        new['ack_sync'] = [ack_from_vga, self.ack_sync[0], self.ack_sync[1]]
        new['rdata_s1'] = rdata_from_vga
        new['sys_ready'] = 1 if ack_pulse else 0
        if ack_pulse:
            new['sys_rdata'] = self.rdata_s1
        for k, v in new.items():
            setattr(self, k, v)

# ---------------- pont CPU 32->16 (soc_core) ----------------
class Bridge:
    def __init__(self):
        self.st = 0; self.gap = 0; self.base = 0; self.we = 0
        self.wlo = 0; self.whi = 0; self.rlo = 0; self.rhi = 0; self.done = 0
    def req(self):
        return 1 if self.st in (1, 3) else 0
    def addr(self):
        return (self.base + 1) if self.st == 3 else self.base
    def wdata(self):
        return self.whi if self.st == 3 else self.wlo
    def ready(self):
        return 1 if self.st == 4 else 0
    def sys_edge(self, bus_req, bus_addr, bus_wdata, sram_ready, sram_rdata):
        if self.st == 0:
            if not bus_req:
                self.done = 0
            if bus_req and not self.done:
                self.base = (bus_addr >> 1) & (MEMW - 1)
                self.we = 1
                self.wlo = bus_wdata & 0xFFFF
                self.whi = (bus_wdata >> 16) & 0xFFFF
                self.st = 1
        elif self.st == 1:
            if sram_ready:
                self.rlo = sram_rdata; self.st = 2
        elif self.st == 2:
            if self.gap == 2:
                self.gap = 0; self.st = 3
            else:
                self.gap += 1
        elif self.st == 3:
            if sram_ready:
                self.rhi = sram_rdata; self.st = 4; self.done = 1
        elif self.st == 4:
            self.st = 0

# ---------------- vga_controller (mode 1 = bloc1 seul) ----------------
H_TOTAL, V_TOTAL = 800, 525
H_VISIBLE, V_VISIBLE = 640, 480

class Vga:
    def __init__(self):
        self.h = 0; self.v = 480
        self.hs = 1; self.vs = 1
        self.fb_addr = 0; self.emitted = 0
        self.phase = 0; self.rd_x = 0; self.rd_y = 0
        self.wbuf = [0] * 8
        self.head = 0; self.tail = 0; self.mcount = 0
        self.half = 0; self.pig = 0
        self.r = 0; self.g = 0; self.b = 0
        self.n_mots = 2
        self.pend = 0
        self.push_log = []

    def seq_addr(self):
        pix20 = self.rd_y * 640 + self.rd_x
        pix_half = pix20 >> 1
        if self.phase == 0: return pix_half
        if self.phase == 1: return pix_half + 1
        return pix_half  # (mode 1 : n_mots=2)

    def edge(self, fb_data, fb_valid, vlock=0):
        # snapshot (valeurs pre-front, comme le non-bloquant Verilog)
        h, v, emitted, phase, rd_x, rd_y = self.h, self.v, self.emitted, self.phase, self.rd_x, self.rd_y
        head, tail, mcount, half, pig = self.head, self.tail, self.mcount, self.half, self.pig
        wbuf = list(self.wbuf)
        vis = (h < H_VISIBLE) and (v < V_VISIBLE)
        next_v = 0 if v == V_TOTAL - 1 else v + 1
        prech = (rd_x == 0) and (rd_y == next_v)
        emit_ok = (not vlock) and (mcount < 8) and (vis or prech)
        pix20 = rd_y * 640 + rd_x
        pix_half = pix20 >> 1
        sa = pix_half if phase == 0 else pix_half + 1  # mode 1 : n_mots=2
        do_push = 0; do_pop = 0
        new_fb_addr = self.fb_addr; new_emitted = 0
        r = g = b = 0
        pend = self.pend
        if h == H_VISIBLE and not DISABLE_RESYNC:
            # resync du sequenceur en debut de blanking ; le flush du buffer
            # est fait 3 cycles plus tard (pend), apres que les mots en vol
            # (stale) ont ete pousses puis jetes.
            rd_x = 0; rd_y = next_v; phase = 0; new_emitted = 0
            pend = 3
        if emitted:
            new_emitted = 0
            if fb_valid:
                wbuf[tail] = fb_data
                tail = (tail + 1) & 7
                do_push = 1
                self.push_log.append((h, v, fb_data))
                if phase == self.n_mots - 1:
                    phase = 0
                    if rd_x < 636:
                        rd_x += 4
                    else:
                        rd_x = 0
                        rd_y = 0 if rd_y == V_VISIBLE - 1 else rd_y + 1
                else:
                    phase += 1
            else:
                new_emitted = 1
                new_fb_addr = sa
        if emit_ok and not emitted:
            new_fb_addr = sa
            new_emitted = 1
        if pend != 0:
            pend -= 1
            if pend == 0:
                head = tail; mcount = 0; pig = 0; half = 0
        # affichage
        img_mot = wbuf[(head + (pig >> 1)) & 7]
        pix = (img_mot >> (8 if half else 0)) & 0xFF
        if (not vlock) and vis and mcount != 0:
            r = ((pix >> 5) & 7) * 255 // 7
            g = ((pix >> 2) & 7) * 255 // 7
            b = (pix & 3) * 255 // 3
            if pig == 3:
                head = (head + 2) & 7
                do_pop = 2
            pig = (pig + 1) & 3
            half ^= 1
        mcount = (mcount + do_push - do_pop) & 0xF
        # compteurs + syncs (sur anciennes valeurs, comme les registres)
        hs = 0 if (656 <= h < 752) else 1
        vs = 0 if (490 <= v < 492) else 1
        if h < H_TOTAL - 1:
            h += 1
        else:
            h = 0
            v = 0 if v == V_TOTAL - 1 else v + 1
        self.h, self.v, self.emitted, self.phase = h, v, new_emitted, phase
        self.rd_x, self.rd_y, self.head, self.tail = rd_x, rd_y, head, tail
        self.mcount, self.half, self.pig = mcount & 0xF, half, pig
        self.pend = pend
        self.r, self.g, self.b = r, g, b
        self.fb_addr = new_fb_addr
        self.wbuf = wbuf
        self.hs, self.vs = hs, vs

# ---------------- CPU modèle : liste d'écritures 32 bits ----------------
class Cpu:
    def __init__(self, writes):
        self.writes = writes  # list of (byte_addr, w32)
        self.i = 0
        self.bus_req = 0; self.bus_addr = 0; self.bus_wdata = 0
        self.gap = 1  # PicoRV32 relâche mem_valid >= 1 cycle après mem_ready
    def sys_edge(self, ready):
        if self.gap > 0:
            self.bus_req = 0
            self.gap -= 1
            return
        if ready and self.i < len(self.writes):
            self.i += 1
            self.gap = 1  # bulle entre deux accès
        if self.i < len(self.writes):
            self.bus_req = 1
            self.bus_addr = self.writes[self.i][0]
            self.bus_wdata = self.writes[self.i][1]
        else:
            self.bus_req = 0

# ---------------- motif texte (identique sim SW) ----------------
mask4 = [0x00000000,0xFF000000,0x00FF0000,0xFFFF0000,
         0x0000FF00,0xFF00FF00,0x00FFFF00,0xFFFFFF00,
         0x000000FF,0xFF0000FF,0x00FF00FF,0xFFFF00FF,
         0x0000FFFF,0xFF00FFFF,0x00FFFFFF,0xFFFFFFFF]
font_1 = [0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00]
font_P = [0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00]

def putchar_writes(col, line, g, fg=0xFF):
    fgw = fg | (fg << 8) | (fg << 16) | (fg << 24)
    w = []
    p = line * 1280 + col * 2  # mots 32 bits -> octets : *4
    for r in range(8):
        b = g[r]
        w.append(((p) * 4, (mask4[b >> 4] & fgw) & 0xFFFFFFFF))
        w.append(((p + 1) * 4, (mask4[b & 15] & fgw) & 0xFFFFFFFF))
        p += 160
    return w

# ---------------- simu ----------------
def run(n_vga_cycles=3 * 525 * 800):
    chip = Chip()
    sif = SramIf()
    br = Bridge()
    vga = Vga()
    writes = []
    for i in range(76800):  # clear bloc1
        writes.append((i * 4, 0))
    writes += putchar_writes(54, 0, font_1)
    writes += putchar_writes(55, 0, font_P)
    cpu = Cpu(writes)
    img = [[0] * 640 for _ in range(480)]
    t = 0
    while t < n_vga_cycles:
        # fronts dans ce cycle vga de 40ns : sys à +0 et +20 ; vga à +40 (fin)
        # tick 0 : sys edge
        cpu.sys_edge(br.ready())
        br.sys_edge(cpu.bus_req, cpu.bus_addr, cpu.bus_wdata, sif.sys_ready, sif.sys_rdata)
        sif.sys_edge(sif.ack_vga, sif.rdata_vga)
        # tick 20 : sys edge
        cpu.sys_edge(br.ready())
        br.sys_edge(cpu.bus_req, cpu.bus_addr, cpu.bus_wdata, sif.sys_ready, sif.sys_rdata)
        sif.sys_edge(sif.ack_vga, sif.rdata_vga)
        # tick 40 : vga edge
        sys_req = br.req() if br.req() else 0
        sif.vga_edge(sys_req, br.addr(), br.wdata(), br.we, vga.fb_addr, chip)
        vga.edge(sif.vga_data_d, sif.vga_valid_d)
        if vga.h < 640 and vga.v < 480:
            img[vga.v][vga.h] = 1 if (vga.r or vga.g or vga.b) else 0
        t += 1
    return img, chip

img, chip = run()
print("---- rendu VGA x=430..450, y=0..9 (attendu : glyphe '1' puis 'P') ----")
for y in range(10):
    print(''.join('#' if img[y][x] else '.' for x in range(430, 451)))
# readback puce : row6 of '1' at col54 line0 : word32 base = (0*1280+54*2+6*160)*4 bytes
base = (0 * 1280 + 54 * 2 + 6 * 160) * 4
w16lo = chip.mem[(base // 2) & (MEMW - 1)]
w16hi = chip.mem[(base // 2 + 1) & (MEMW - 1)]
print(f"SRAM row6 '1': lo={w16lo:04X} hi={w16hi:04X}  attendu lo={mask4[7]:04X} hi={mask4[14]:04X}")
base0 = (0 * 1280 + 54 * 2) * 4
print(f"SRAM row0 '1': lo={chip.mem[base0//2]:04X} hi={chip.mem[base0//2+1]:04X}  attendu lo={mask4[1]:04X} hi={mask4[8]:04X}")
