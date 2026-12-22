import sim_hw as S

def run(writes, n_vga_cycles=3*525*800):
    chip=S.Chip(); sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
    cpu=S.Cpu(writes)
    img=[[0]*640 for _ in range(480)]
    lit=[0]*4
    t=0; frame=0
    while t<n_vga_cycles:
        cpu.sys_edge(br.ready())
        br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
        sif.sys_edge(sif.ack_vga,sif.rdata_vga)
        cpu.sys_edge(br.ready())
        br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
        sif.sys_edge(sif.ack_vga,sif.rdata_vga)
        sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
        vga.edge(sif.vga_data_d,sif.vga_valid_d)
        if vga.v<480 and vga.h<640 and (vga.r or vga.g or vga.b):
            img[vga.v][vga.h]=1
            lit[min(frame,3)]+=1
        if vga.h==0 and vga.v==0: frame+=1
        t+=1
    return img,chip,lit,frame

w = S.putchar_writes(54,0,S.font_1) + S.putchar_writes(55,0,S.font_P) \
  + S.putchar_writes(54,1,S.font_1) + S.putchar_writes(55,1,S.font_P)
img,chip,lit,frame=run(w)
print("lit/frame:",lit,"frames:",frame)
print("---- x=430..451, y=0..17 ----")
for y in range(18):
    print(''.join('#' if img[y][x] else '.' for x in range(430,452)))
