import sim_hw as S

chip=S.Chip(); sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
w = S.putchar_writes(54,0,S.font_1) + S.putchar_writes(55,0,S.font_P)
cpu=S.Cpu(w)
pops=[]  # (h,v,head,half,pig,img_mot,pix)
t=0
while t<525*800*2 and vga.v<4:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    # espionne la conso : replique le calcul d'affichage
    if vga.h<640 and vga.v<4 and vga.mcount!=0:
        img_mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        pix=(img_mot>>(8 if vga.half else 0))&0xFF
        pops.append((vga.h,vga.v,vga.head,vga.half,vga.pig,img_mot,pix))
    vga.edge(sif.vga_data,sif.vga_data_valid)
    t+=1

print("pixels consommés pour y=0, x=430..450 :")
for p in pops:
    if p[1]==0 and 430<=p[0]<=450:
        h,v,head,half,pig,mot,pix=p
        print(f"x={h} head={head} half={half} pig={pig} mot={mot:04X} pix={pix:02X}")
