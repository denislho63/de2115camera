import sim_hw as S

chip=S.Chip()
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()

font_1=[0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00]
font_8=[0x3C,0x66,0x66,0x3C,0x66,0x66,0x3C,0x00]

def wr32(byte_off, val):
    # un mot 32 bits via le pont (2 accès 16 bits, GAP 3)
    base = byte_off >> 1
    lo = val & 0xFFFF; hi = (val >> 16) & 0xFFFF
    # simule le pont via accès sys directs
    sif_req = [1, base, lo, 1]
    # on reutilise la bridge : on poste une requete
    writes.append((byte_off, val))

writes=[]
class CpuW:
    def __init__(self): self.i=0; self.bus_req=0; self.bus_addr=0; self.bus_wdata=0; self.gap=1
    def sys_edge(self, ready):
        if self.gap>0: self.bus_req=0; self.gap-=1; return
        if ready and self.i < len(writes): self.i+=1; self.gap=1
        if self.i < len(writes):
            self.bus_req=1; self.bus_addr=0x50000000+writes[self.i][0]; self.bus_wdata=writes[self.i][1]
        else: self.bus_req=0

def plot(x, y, c):  # RMW 32 bits
    off = y*640+x
    # read
    writes.append((off & ~3, None))  # placeholder read; on simule RMW en lisant la puce
# plus simple : on calcule le RMW côté simu en lisant chip.mem directement
def plot_(x, y, c):
    off = y*640+x
    widx = off >> 2
    cur = chip.mem[(widx*2) & (S.MEMW-1)] | (chip.mem[(widx*2+1) & (S.MEMW-1)] << 16)
    sh = (off & 3)*8
    cur = (cur & ~(0xFF<<sh)) | (c<<sh)
    writes.append((widx*4, cur))

def putchar_w(col, line, g, fg=0xFF):
    fgw = fg|(fg<<8)|(fg<<16)|(fg<<24)
    mask4 = S.__dict__.get('mask4') or [0x00000000,0xFF000000,0x00FF0000,0xFFFF0000,0x0000FF00,0xFF00FF00,0x00FFFF00,0xFFFFFF00,0x000000FF,0xFF0000FF,0x00FF00FF,0xFFFF00FF,0x0000FFFF,0xFF00FFFF,0x00FFFFFF,0xFFFFFFFF]
    p = line*1280 + col*2
    for r in range(8):
        b=g[r]
        writes.append((p*4,   (mask4[b>>4]&fgw)&0xFFFFFFFF))
        writes.append(((p+1)*4, (mask4[b&15]&fgw)&0xFFFFFFFF))
        p += 160

# dessine : fill blanc y=80..335 ; label '1' noir à (0,84) et (632,84) ; names col 54/66
for y in range(80, 336):
    for i in range(160):
        writes.append((y*640 + i*4, 0xFFFFFFFF))
# labels via RMW (après le fill, il faut relire -> on fait le RMW sur la valeur fill=0xFF..)
def num_char(x, y, g):
    for dy in range(8):
        for dx in range(8):
            if g[dy] & (0x80>>dx):
                off=(y+dy)*640 + x+dx
                widx=off>>2
                cur = chip.mem[(widx*2)&(S.MEMW-1)] | (chip.mem[(widx*2+1)&(S.MEMW-1)]<<16)
                sh=(off&3)*8
                cur=(cur & ~(0xFF<<sh))  # noir
                writes.append((widx*4, cur))
num_char(0, 84, font_1)
num_char(632, 84, font_1)
putchar_w(54, 0, font_1)
putchar_w(66, 0, font_8)

cpu=CpuW()
img=[[None]*640 for _ in range(480)]
frame=0
while frame<4:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    if 0<=vga.v<480 and 0<=vga.h<640 and vga.mcount!=0:
        mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        img[vga.v][vga.h]=(mot>>(8 if vga.half else 0))&0xFF
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524: frame+=1

print("--- etiquette gauche x=0..9, y=84..91 (attendu: '1' noir sur blanc) ---")
for y in range(84,92):
    print(''.join('#' if img[y][x]==0 else '.' for x in range(0,10)))
print("--- etiquette droite x=630..639, y=84..91 ---")
for y in range(84,92):
    print(''.join('#' if img[y][x]==0 else '.' for x in range(630,640)))
print("--- noms col 54/66 -> x=430..545, y=0..7 (attendu '1' a 432, '8' a 528) ---")
for y in range(0,8):
    print(''.join('#' if (img[y][x] or 0) else '.' for x in range(430,546)))
