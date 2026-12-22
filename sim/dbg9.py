import sim_hw as S

chip=S.Chip()
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()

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
frame=0; idle=0
pushes=0; pops=0; fp=[]  # per frame
# espionne aussi les pertes : push dont la data ne correspond pas à l'attendu
lost=[]
exp_addr=0
t=0
while idle<3:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    old_em=vga.emitted; old_mc=vga.mcount
    old_head=vga.head; old_half=vga.half; old_pig=vga.pig
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    if old_em and sif.vga_data_valid:
        pushes+=1
        # la donnée pushée correspond à fb_addr d'il y a 1 cycle ; on approxime par seq courant-1
        # vérif via contenu : mot attendu à l'adresse exp_addr
        exp_lo = chip.mem[exp_addr & (S.MEMW-1)]
        if sif.vga_data != exp_lo:
            if len(lost)<8: lost.append((t, exp_addr, sif.vga_data, exp_lo, vga.fb_addr))
        exp_addr+=1
    vga.edge(sif.vga_data,sif.vga_data_valid)
    if vga.mcount<old_mc: pops+=1  # mcount a diminué (approx: pop de 2 compte une fois, ok relatif)
    if vga.h==799 and vga.v==524:
        frame+=1
        fp.append((frame,pushes,pops,cpu.done))
        if cpu.done: idle+=1
    t+=1

print("par frame (frame, pushes cumul, pops cumul, cpu_done):")
for f in fp: print(f)
print("pertes (t, exp_addr, data reçue, data attendue, fb_addr):")
for l in lost: print(l)
