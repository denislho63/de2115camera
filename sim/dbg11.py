import sim_hw as S

chip=S.Chip()
for w in range(640*480//2):
    chip.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga(); cpu=S.Cpu([])
frame=0; t=0
log=[]
while frame<3:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    # push si emitted && fb_valid_d ; adresse réelle = fb_addr du cycle précédent
    if vga.emitted and sif.vga_valid_d:
        log.append((t, vga.h, vga.v, vga.fb_addr, sif.vga_data_d, vga.rd_x, vga.rd_y, vga.phase, vga.rst_skip))
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524: frame+=1
    t+=1

# affiche les pushes autour du début de la ligne 1 (h==640 de v=0 -> v=1)
# trouve la séquence où v passe à 1
idx=[i for i,l in enumerate(log) if l[2]==1 and l[1]<10]
if idx:
    start=max(0,idx[0]-6)
    for l in log[start:idx[0]+8]:
        print(f"t={l[0]} h={l[1]} v={l[2]} fb_addr={l[3]:05X} data={l[4]:04X} rd=({l[5]},{l[6]}) ph={l[7]} skip={l[8]}")
