import sim_hw as S

# instrumentation : log des push (position seq) et des Starved/valid transitions
chip=S.Chip(); sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
w = S.putchar_writes(54,0,S.font_1) + S.putchar_writes(55,0,S.font_P)
cpu=S.Cpu(w)
push_log=[]   # (rd_x,rd_y,phase_before_push, fb_addr, fb_data)
last_valid=1
t=0
maxlog=400
while t<60000 and len(push_log)<maxlog:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    old_em=vga.emitted; old_mc=vga.mcount
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    # log avant vga.edge : si emitted et fb_valid -> va push
    if old_em and sif.vga_data_valid:
        push_log.append((vga.rd_x,vga.rd_y,vga.phase,vga.fb_addr,sif.vga_data))
    vga.edge(sif.vga_data,sif.vga_data_valid)
    t+=1

# vérifie que les fb_addr pushés forment une séquence strictement +1 (mode 1, phase alterne)
prev=None
bad=0
for i,(rx,ry,ph,fa,fd) in enumerate(push_log):
    if prev is not None and fa != (prev+1)&0x7FFFF and not (ph==0):
        if bad<15:
            print(f"push#{i}: rd=({rx},{ry}) phase={ph} fb_addr={fa:05X} data={fd:04X} (prev={prev:05X})")
        bad+=1
    prev=fa
print("total pushes:",len(push_log),"anomalies:",bad)
# affiche les 40 premiers push
for i,(rx,ry,ph,fa,fd) in enumerate(push_log[:40]):
    print(f"push#{i}: rd=({rx},{ry}) ph={ph} addr={fa:05X} data={fd:04X}")
