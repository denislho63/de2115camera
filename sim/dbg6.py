import sim_hw as S

# Prime la puce directement : octet fb[i] = i & 0xFF  (mot 16b = {byte1, byte0})
chip=S.Chip()
for w in range(640*480//2):
    chip.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)

sif=S.SramIf(); br=S.Bridge(); vga=S.Vga()
cpu=S.Cpu([])  # pas d'accès sys
img=[[0]*640 for _ in range(480)]
t=0; frame=0
NFRAMES=6
while frame<NFRAMES:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip)
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.v<480 and vga.h<640:
        img[vga.v][vga.h]=(vga.r or vga.g or vga.b) and 1
        # récupère la vraie valeur : pix = octet fb ; on recalcule depuis r,g,b c'est mieux
    if vga.h==799 and vga.v==524: frame+=1
    t+=1

# plutôt que r,g,b (conversion), re-simule en capturant pix brut : refait un run en capturant pix
# -> plus simple : on regarde juste l'alignement via la position du mot connu.
# Affiche les 16 premiers pixels de la ligne 0 et de la ligne 100 du DERNIER frame capturé
# (img ne contient que 0/1 ; on refait avec capture de pix)
img2=[[0]*640 for _ in range(480)]
chip2=S.Chip()
for w in range(640*480//2):
    chip2.mem[w] = ((2*w+1)&0xFF)<<8 | ((2*w)&0xFF)
sif=S.SramIf(); br=S.Bridge(); vga=S.Vga(); cpu=S.Cpu([])
frame=0
while frame<NFRAMES:
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    cpu.sys_edge(br.ready())
    br.sys_edge(cpu.bus_req,cpu.bus_addr,cpu.bus_wdata,sif.sys_ready,sif.sys_rdata)
    sif.sys_edge(sif.ack_vga,sif.rdata_vga)
    sif.vga_edge(br.req(),br.addr(),br.wdata(),br.we,vga.fb_addr,chip2)
    # espionne pix consommé
    if vga.v<480 and vga.h<640 and vga.mcount!=0:
        mot=vga.wbuf[(vga.head+(vga.pig>>1))&7]
        img2[vga.v][vga.h]=(mot>>(8 if vga.half else 0))&0xFF
    vga.edge(sif.vga_data_d,sif.vga_valid_d)
    if vga.h==799 and vga.v==524: frame+=1

print("ligne 0, x=0..15   fb attendu:", [ (0*640+x)&0xFF for x in range(16)])
print("ligne 0, x=0..15   écran     :", img2[0][0:16])
print("ligne 100, x=0..15 fb attendu:", [ (100*640+x)&0xFF for x in range(16)])
print("ligne 100, x=0..15 écran     :", img2[100][0:16])
# offset : premier x où écran == fb attendu à la position 0
for y in (0,100,479):
    row=img2[y]
    # trouve décalage d : row[(x+d)%640] == (y*640+x)&0xFF pour tout x
    for d in range(640):
        if all(row[(x+d)%640]==((y*640+x)&0xFF) for x in range(0,640,37)):
            print(f"ligne {y}: décalage = {d} px (screen x=0 montre fb x={d})")
            break
    else:
        print(f"ligne {y}: pas de décalage constant trouvé; row[0:8]={row[0:8]} attendu[0:8]={[ (y*640+x)&0xFF for x in range(8)]}")
