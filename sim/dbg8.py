import sim_hw as S

chip=S.Chip()
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()

# phase 1 : CPU écrit tout le fb (octet = addr&0xFF), phase 2 : idle 3 trames
class Cpu:
    def __init__(self): self.i=0; self.bus_req=0; self.bus_addr=0; self.bus_wdata=0; self.gap=1; self.done=False
    def sys_edge(self, ready):
        if self.done: self.bus_req=0; return
        if self.gap>0: self.bus_req=0; self.gap-=1; return
        if ready: self.i+=1; self.gap=1
        if self.i>=76800: self.done=True; self.bus_req=0; return
        a=self.i*4
        self.bus_req=1; self.bus_addr=0x50000000+a; self.bus_wdata=((a+3)&0xFF)<<24|((a+2)&0xFF)<<16|((a+1)&0xFF)<<8|(a&0xFF)

cpu=Cpu()
img=[[None]*640 for _ in range(480)]
push_seq=[]  # fb_addr de chaque push
frame=0; t=0; idle_frames=0
while idle_frames<3:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    # log push
    if vga.emitted and sif.vga_data_valid:
        push_seq.append(vga.fb_addr)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    if vga.v<480 and vga.h<640 and vga.mcount!=0:
        mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        img[vga.v][vga.h]=(mot>>(8 if vga.half else 0))&0xFF
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524:
        frame+=1
        if cpu.done: idle_frames+=1
    t+=1

# anomalies dans la séquence de push (doit être strictement +1)
anom=0; first=[]
for i in range(1,len(push_seq)):
    if push_seq[i]!=(push_seq[i-1]+1)&0x7FFFF:
        anom+=1
        if len(first)<10: first.append((i,push_seq[i-1],push_seq[i]))
print("pushes:",len(push_seq),"anomalies:",anom, first)

for y in (0,1,100,300,479):
    row=img[y]
    for d in range(640):
        if all(row[x] is not None and row[x]==((y*640+(x-d))&0xFF) for x in range(0,640,53)):
            print(f"ligne {y}: écran x=0 montre fb x={d} (offset {d}px)")
            break
    else:
        nn=sum(1 for x in range(640) if row[x] is None)
        print(f"ligne {y}: offset non constant; None={nn}; row[0:10]={row[0:10]} attendu={[(y*640+x)&0xFF for x in range(10)]}")
