import sim_hw as S
chip=S.Chip(); sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
writes=[]
for i in range(200): writes.append((i*4, 0xFFFFFFFF))
cpu=S.Cpu(writes)
stats={'valid1':0,'push':0,'pop':0,'lit':0}
t=0
while t<200000:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    if sif.vga_data_valid: stats['valid1']+=1
    old=vga.mcount
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    vga.edge(sif.vga_data,sif.vga_data_valid)
    if vga.mcount>old: stats['push']+=1
    if vga.mcount<old: stats['pop']+=1
    if vga.h<640 and vga.v<480 and (vga.r or vga.g or vga.b): stats['lit']+=1
    t+=1
print(stats, 'v=',vga.v,'h=',vga.h,'mcount=',vga.mcount,'rd=',vga.rd_x,vga.rd_y,'phase=',vga.phase,'emitted=',vga.emitted)
print('chip[0..3]=',[hex(chip.mem[i]) for i in range(4)])
