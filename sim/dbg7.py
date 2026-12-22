import sim_hw as S

# CPU réécrit en boucle tout le fb avec octet = (addr & 0xFF) (comme un redraw continu)
chip=S.Chip()
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()

class LoopCpu:
    def __init__(self):
        self.i=0; self.bus_req=0; self.bus_addr=0; self.bus_wdata=0; self.gap=1
    def sys_edge(self, ready):
        if self.gap>0:
            self.bus_req=0; self.gap-=1; return
        if ready:
            self.i=(self.i+1)%76800; self.gap=1
        a=self.i*4
        self.bus_req=1; self.bus_addr=0x50000000+a; self.bus_wdata=((a+3)&0xFF)<<24|((a+2)&0xFF)<<16|((a+1)&0xFF)<<8|(a&0xFF)

cpu=LoopCpu()
img=[[None]*640 for _ in range(480)]
frame=0; t=0
NFRAMES=8
while frame<NFRAMES:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    if vga.v<480 and vga.h<640 and vga.mcount!=0:
        mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        img[vga.v][vga.h]=(mot>>(8 if vga.half else 0))&0xFF
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524: frame+=1
    t+=1

for y in (0, 100, 300, 479):
    row=img[y]
    found=None
    for d in range(640):
        if all(row[x] is not None and row[x]==((y*640+(x-d))&0xFF) for x in range(0,640,53)):
            found=d; break
    if found is not None:
        print(f"ligne {y}: écran x=0 montre fb x={found} (décalage {found}px)")
    else:
        nn=sum(1 for x in range(640) if row[x] is None)
        print(f"ligne {y}: pas de décalage constant; None={nn}; row[0:12]={row[0:12]} attendu fb={[ (y*640+x)&0xFF for x in range(12)]}")
