import sim_hw as S

def measure(disable, nframes=4):
    S.DISABLE_RESYNC = disable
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
        # capture avec coordonnées post-edge (le pixel affiché pendant le cycle h est calculé à l'edge h)
        vga.edge(sif.vga_data_d,sif.vga_valid_d)
        if 0<=vga.v<480 and 0<=vga.h<640 and vga.mcount!=0:
            pass
        if vga.h==799 and vga.v==524: frame+=1
    # deuxième passe avec capture correcte : refait en capturant AVANT edge avec h-1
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
        # pixel affiché pendant le cycle courant = calculé à l'edge précédent ; on capture les registres r,g,b
        # avec les coordonnées h-1 (car h a été incrémenté à l'edge précédent)... on capture tel quel et on décale après
        if 0<=vga.v<480 and 0<=vga.h<640 and vga.mcount!=0:
            mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
            pix=(mot>>(8 if vga.half else 0))&0xFF
            img[vga.v][vga.h]=pix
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

print("resync ON :", measure(False))
print("resync OFF:", measure(True))
