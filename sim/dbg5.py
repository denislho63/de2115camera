import sim_hw as S

chip=S.Chip(); sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
w = S.putchar_writes(54,0,S.font_1) + S.putchar_writes(55,0,S.font_P)
cpu=S.Cpu(w)
pops=[]
t=0
while t<525*800*2:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    if vga.v==1 and 424<=vga.h<=456 and vga.mcount!=0:
        img_mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        pix=(img_mot>>(8 if vga.half else 0))&0xFF
        pops.append((vga.h,vga.head,vga.half,vga.pig,img_mot,pix,vga.mcount))
    vga.edge(sif.vga_data,sif.vga_data_valid)
    t+=1

print("pixels y=1, x=424..456 (attendu: '1' ligne1=0x38 -> px2,3,4 => x434,435,436 ; 'P' ligne1=0x66 -> px1,2,5,6 => x441,442,445,446):")
for h,head,half,pig,mot,pix,mc in pops:
    print(f"x={h} head={head} half={half} pig={pig} mot={mot:04X} pix={pix:02X} mcount={mc}")
