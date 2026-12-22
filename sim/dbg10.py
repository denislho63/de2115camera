import sim_hw as S

chip=S.Chip()
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()

class Cpu:
    def __init__(self): self.i=0; self.bus_req=0; self.bus_addr=0; self.bus_wdata=0; self.gap=1; self.done=False
    def sys_edge(self, ready):
        if self.done: self.bus_req=0; return
        if self.gap>0: self.bus_req=0; self.gap-=1; return
        if ready: self.i+=1; self.gap=1
        if self.i>=2000: self.done=True; self.bus_req=0; return   # peu d'écritures suffisent
        a=self.i*4
        self.bus_req=1; self.bus_addr=0x50000000+a; self.bus_wdata=0xA5A5A5A5

cpu=Cpu()
prev_fb_addr=0
pushes=[]  # adresse réellement pushée
t=0; n_push=0
trace=[]
while n_push<300 and t<200000:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    # push si emitted && fb_valid ; l'adresse pushée = fb_addr du cycle précédent
    if vga.emitted and sif.vga_data_valid:
        pushes.append(prev_fb_addr)
        n_push+=1
    prev_fb_addr=vga.fb_addr
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    vga.edge(sif.vga_data,sif.vga_data_valid)
    t+=1

# anomalies : adresse pushée saute
anom=[]
for i in range(1,len(pushes)):
    if pushes[i]!=(pushes[i-1]+1)&0x7FFFF:
        anom.append((i,pushes[i-1],pushes[i]))
print("pushes:",len(pushes),"anomalies:",len(anom))
print("premières anomalies (idx, prev, cur):",anom[:10])
print("séquence 0..30:",pushes[:30])
