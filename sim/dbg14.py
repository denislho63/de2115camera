import sim_hw as S
S.DISABLE_RESYNC = False
chip=S.Chip()
for w in range(640*480//2):
    chip.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga(); cpu=S.Cpu([])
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

for y in (0, 100, 479):
    row=img[y]
    exp=[(y*640+x)&0xFF for x in range(624,640)]
    got=row[624:640]
    print(f"ligne {y}: fin attendue {exp}")
    print(f"          fin obtenue  {got}")
    # offset global
    for d in range(640):
        if all(row[x] is not None and row[x]==((y*640+(x-d))&0xFF) for x in range(0,640,37)):
            print(f"          offset = {d} px"); break
