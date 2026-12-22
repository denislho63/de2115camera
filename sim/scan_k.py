import sim_hw as S

def measure(K, nframes=4):
    S.K_CLR = K
    chip=S.Chip()
    for w in range(640*480//2):
        chip.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)
    sif=S.SramIf(); br=S.Bridge(); vga=S.Vga(); cpu=S.Cpu([])
    img=[[None]*640 for _ in range(480)]
    frame=0
    while frame<nframes:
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
    out=[]
    for y in (0,100,479):
        row=img[y]; off=None
        for d in range(640):
            if all(row[x] is not None and row[x]==((y*640+(x-d))&0xFF) for x in range(0,640,53)):
                off=d; break
        out.append((y,off,row[0:6]))
    return out

for K in range(0,7):
    print("K=",K, measure(K))
