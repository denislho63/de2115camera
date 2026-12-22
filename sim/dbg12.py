import sim_hw as S

chip=S.Chip()
for w in range(640*480//2):
    chip.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga(); cpu=S.Cpu([])
frame=0; t=0
while frame<3:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524: frame+=1
    t+=1

# affiche les push autour du début de la ligne v=1 (chercher h==640 de v=0)
idx=[i for i,l in enumerate(vga.push_log) if l[1]==1 and l[0]<=4]
if idx:
    s=max(0,idx[0]-8)
    for l in vga.push_log[s:idx[0]+6]:
        print(f"h={l[0]} v={l[1]} data={l[2]:04X} seq_addr={l[3]:05X}")
