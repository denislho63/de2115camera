# ============================================================================
#  bootloader.S — Bootloader RISC-V avec double source : SD Card OU UART
#
#  Séquence de boot :
#    1. Envoie "RiscV\n" sur UART système (460800 bauds)
#    2. Tente d'initialiser la SD card
#       → Si OK : envoie "SDCard\n", lit 2 Mo SD→SDRAM, envoie "SDRAM\n"
#       → Si KO : envoie "PROG?\n", attend réponse UART
#                  · Si 1er octet == '#' → cherche marqueur
#                    "###RISCV_STARTUP_BOOT_ENTRY###=>" dans le flux UART,
#                    puis reçoit 64 Ko suivants → SDRAM, puis "Jump\n" + jump
#                  · Sinon → reset (retour à _start)
#    3. Cherche le marqueur dans la SDRAM, décale de 32 octets, "Jump\n", saut
# ============================================================================

    .section .text.boot
    .global _start

# ---- Constantes ----
.equ SDRAM_BASE,      0x10000000
.equ LOAD_SIZE_SD,    0x00200000       # 2 Mo depuis SD
.equ LOAD_SECTORS,    4096
.equ LOAD_SIZE_UART,  0x00010000       # 64 Ko depuis UART
.equ MARKER_LEN,      32

# ---- UART système @ 0x2000_0300 (460800 bauds) ----
.equ UART_DATA,       0x20000300
.equ UART_STAT,       0x20000304
# STAT: bit0 = rx_valid, bit1 = tx_busy

# ---- SD card @ 0x2000_0200 ----
.equ SD_CTRL,         0x20000200
.equ SD_STAT,         0x20000204
.equ SD_ADDR,         0x20000208
.equ SD_LEN,          0x20000210
.equ SD_DST,          0x20000214

# ---- GPIO pour reset (KEY[0] est le reset hardware, on simule un reset logiciel) ----
.equ GPIO_OUT,        0x20000000

# ---- HMI 7-segments @ 0x2000_0000 (REG_HEX, 32 bits : HEX0=bits[7:0] .. HEX7=bits[31:24]) ----
.equ HEX_BASE,        0x20000000

# ---- Marqueur ----
.section .rodata
.align 2
marker:
    .ascii "###RISCV_STARTUP_BOOT_ENTRY###=>"
    .byte 0, 0

.section .rodata
.align 2
str_riscv:  .ascii "RiscV\n"
str_sdcard: .ascii "SDCard\n"
str_sdram:  .ascii "SDRAM\n"
str_jump:   .ascii "Jump\n"
str_prog:   .ascii "PROG?\n"
str_uart_ok: .ascii "UART\n"
str_camtest: .ascii "CamTest\n"
str_starting: .ascii "Starting"
    .byte 0
str_testtag: .ascii "T=12345678"
    .byte 0
str_cam: .ascii "CAP"
    .byte 0
str_la: .ascii "LA"
    .byte 0
str_shw: .ascii "St"
    .byte 0

# ---- Police 8x8 minimale pour affichage VGA (chiffres hex 0-9, A-F) ----
# Chaque glyphe = 8 octets, bit 7 = pixel gauche
.section .rodata
.align 2
font_hex:
font_0: .byte 0x3C,0x66,0x6E,0x76,0x66,0x66,0x3C,0x00
font_1: .byte 0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00
font_2: .byte 0x3C,0x66,0x06,0x0C,0x30,0x60,0x7E,0x00
font_3: .byte 0x3C,0x66,0x06,0x1C,0x06,0x66,0x3C,0x00
font_4: .byte 0x0C,0x1C,0x3C,0x6C,0x7E,0x0C,0x0C,0x00
font_5: .byte 0x7E,0x60,0x7C,0x06,0x06,0x66,0x3C,0x00
font_6: .byte 0x3C,0x66,0x60,0x7C,0x66,0x66,0x3C,0x00
font_7: .byte 0x7E,0x06,0x0C,0x18,0x30,0x30,0x30,0x00
font_8: .byte 0x3C,0x66,0x66,0x3C,0x66,0x66,0x3C,0x00
font_9: .byte 0x3C,0x66,0x66,0x3E,0x06,0x66,0x3C,0x00
font_A: .byte 0x3C,0x66,0x66,0x7E,0x66,0x66,0x66,0x00
font_B: .byte 0x7C,0x66,0x66,0x7C,0x66,0x66,0x7C,0x00
font_C: .byte 0x3C,0x66,0x60,0x60,0x60,0x66,0x3C,0x00
font_D: .byte 0x78,0x6C,0x66,0x66,0x66,0x6C,0x78,0x00
font_E: .byte 0x7E,0x60,0x60,0x78,0x60,0x60,0x7E,0x00
font_F: .byte 0x7E,0x60,0x60,0x78,0x60,0x60,0x60,0x00
font_S: .byte 0x3C,0x66,0x60,0x3C,0x06,0x66,0x3C,0x00
font_t: .byte 0x18,0x3C,0x18,0x18,0x18,0x18,0x1C,0x00
font_a: .byte 0x00,0x3C,0x06,0x3E,0x66,0x66,0x3E,0x00
font_r: .byte 0x00,0x6C,0x76,0x60,0x60,0x60,0x60,0x00
font_i: .byte 0x18,0x00,0x38,0x18,0x18,0x18,0x3C,0x00
font_n: .byte 0x00,0x6C,0x76,0x66,0x66,0x66,0x00,0x00
font_g: .byte 0x00,0x3E,0x66,0x66,0x3E,0x06,0x3C,0x00
font_sp: .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
font_eq: .byte 0x00,0x00,0x00,0x7E,0x00,0x7E,0x00,0x00
font_T:  .byte 0x7E,0x18,0x18,0x18,0x18,0x18,0x18,0x00
font_P:  .byte 0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00
font_V:  .byte 0x66,0x66,0x66,0x66,0x66,0x3C,0x18,0x00
font_K:  .byte 0x66,0x6C,0x78,0x70,0x78,0x6C,0x66,0x00
font_L:  .byte 0x60,0x60,0x60,0x60,0x60,0x60,0x7E,0x00
font_p:  .byte 0x00,0x7C,0x66,0x66,0x7C,0x60,0x60,0x00

# Table d'index étendu: 0-9, A-F, puis S,t,a,r,i,n,g à indices 17-23
.section .rodata
.align 2
# Indexation utilisée par vga_putchar : 0-9 chiffres, 10-15 = A-F, 16 = espace, 17-23 = S,t,a,r,i,n,g
font_lut:
    .word font_0, font_1, font_2, font_3, font_4, font_5, font_6, font_7
    .word font_8, font_9, font_A, font_B, font_C, font_D, font_E, font_F
    .word font_sp
    .word font_S, font_t, font_a, font_r, font_i, font_n, font_g
    .word font_eq
    .word font_T, font_P, font_V, font_K, font_p, font_L

# LUT masques 4 pixels (nibble n -> mot 32 bits) : octet 0 (pixel x) = bit 3 de n,
# octet 3 (pixel x+3) = bit 0 de n. Utilisée par vga_putchar rapide (2 sw/ligne).
mask4_lut:
    .word 0x00000000, 0xFF000000, 0x00FF0000, 0xFFFF0000
    .word 0x0000FF00, 0xFF00FF00, 0x00FFFF00, 0xFFFFFF00
    .word 0x000000FF, 0xFF0000FF, 0x00FF00FF, 0xFFFF00FF
    .word 0x0000FFFF, 0xFF00FFFF, 0x00FFFFFF, 0xFFFFFFFF

# Palette voies analyseur logique : 4 couleurs alternées de ligne en ligne.
# Bandes en blanc donc le noir est visible.
la_col: .word 0x03, 0xE0, 0x1C, 0x00               # 8bpp RRRGGGBB : bleu, rouge, vert, noir

# Noms des 16 voies (mode réel D5M, LA_TESTMODE 0) pour la liste en haut à droite.
# Glyphe dispo uniquement : 0-9 A-F S t a r i n g = T P V K p L
la_names:
    .word la_n0, la_n1, la_n2, la_n3, la_n4, la_n5, la_n6, la_n7
    .word la_n8, la_n9, la_nA, la_nB, la_nC, la_nD, la_nE, la_nF
la_n0:  .asciz "0p"    # pixel_valid (ccd_capture)
la_n1:  .asciz "1P"    # PIXLCLK
la_n2:  .asciz "2L"    # LVAL
la_n3:  .asciz "3F"    # FVAL (trigger)
la_n4:  .asciz "4S"    # STROBE
la_n5:  .asciz "5t"    # frame_start
la_n6:  .asciz "6g"    # frame_end (end)
la_n7:  .asciz "7V"    # fb_valid
la_n8:  .asciz "8r"    # SDRAM req
la_n9:  .asciz "9K"    # SCLK (clock SCCB)
la_nA:  .asciz "AD"    # SDATA
la_nB:  .asciz "BK"    # KEY[1]
la_nC:  .asciz "Ci"    # bit 12 : in_frame
la_nD:  .asciz "Dt"    # bit 13 : y_cnt[0]
la_nE:  .asciz "E8"    # bit 14 : x_cnt[15]
la_nF:  .asciz "FL"    # bit 15 : line_start (pulse)


    .section .text.boot

# ============================================================================
#  _start
# ============================================================================
_start:
    li   sp, 0x00007FF0      # stack dans la BRAM 32k (haut), pas en SDRAM
    .option push
    .option norelax
    la   gp, __global_pointer$
    .option pop

    # ---- "RiscV" : CPU démarre en ROM ----
    li   a0, 1                  # Étape 1 : RiscV démarré
    call hex_show
    # Test VGA : fond noir plein écran + "Starting" en vert ligne 0
    li   a0, 0                  # noir
    call vga_clear_screen
    li   a0, 2                  # étape 2 : clear screen terminé
    call hex_show
    call delay_1s
    # Vérif: lire SRAM[0] après clear → doit être 0. Affiche sur HEX0-3 temporairement
    li   t0, 0x50000000
    lw   t1, 0(t0)
    li   t0, HEX_BASE
    sw   t1, 0(t0)              # HEX = valeur lue (0 si OK)
    li   a0, 0                  # col 0
    li   a1, 0                  # line 0
    call vga_clear_line
    li   a0, 0                  # col 0
    li   a1, 0                  # line 0
    la   a2, str_starting       # chaîne
    li   a3, 0x1C               # vert 8bpp (GGG=111)
    call vga_puts

    # ---- Auto-test caméra prioritaire : SW[2]=1 OU KEY[1] enfoncée ----
    li   t0, 0x20000010        # REG_SW
    lw   t1, 0(t0)
    andi t1, t1, 4             # bit2 = SW[2]
    bnez t1, autotest_camera
    li   t0, 0x2000000C        # REG_KEY
    lw   t1, 0(t0)
    andi t1, t1, 2             # bit1 = KEY[1] (actif bas)
    beqz t1, autotest_camera   # KEY[1] enfoncée → auto-test
    # ---- Analyseur logique : SW[3]=1 OU KEY[2] enfoncée au boot ----
    li   t0, 0x20000010        # REG_SW
    lw   t1, 0(t0)
    andi t1, t1, 8             # bit3 = SW[3]
    bnez t1, la_demo           # SW[3]=1 → analyseur logique
    li   t0, 0x2000000C        # REG_KEY
    lw   t1, 0(t0)
    andi t1, t1, 4             # bit2 = KEY[2] (actif bas)
    beqz t1, la_demo           # KEY[2] enfoncée → analyseur logique
    # Test affichage hors auto-test : ligne 2 via vga_puts (connu bon), ligne 3 via vga_tag_hex8
    li   a0, 0
    li   a1, 2
    la   a2, str_testtag
    li   a3, 0xFF
    call vga_puts
    li   a0, 3
    li   a1, 'T'
    li   a2, 0x12345678
    call vga_tag_hex8
    li   a0, 3
    call hex_show              # HEX=3 si tag_hex8 a retourné
    # ligne 4 : putchar seul ("A=")
    li   a0, 0; li   a1, 4; li   a2, 'A'; li   a3, 0xFF
    call vga_putchar
    li   a0, 1; li   a1, 4; li   a2, '='; li   a3, 0xFF
    call vga_putchar
    li   a0, 4
    call hex_show              # HEX=4 si putchar a retourné
    # ligne 5 : puthex8 seul
    li   a0, 0; li   a1, 5; li   a2, 0x12345678; li   a3, 0x1C
    call vga_puthex8
    li   a0, 5
    call hex_show              # HEX=5 si puthex8 a retourné
    # ligne 6 : clear_line en rouge (barre rouge si OK)
    li   a0, 6; li   a1, 0xE0
    call vga_clear_line
    li   a0, 6
    call hex_show              # HEX=6 si clear_line a retourné
    # NE PAS restaurer hex_show(1) — on veut voir la valeur SRAM lue sur HEX
    call delay_1s              # attendre 1 seconde
    la   a0, str_riscv
    call uart_puts

    # ---- Test mémoire BRAM (interne) ----
    call test_bram              # a0 = 0 si OK, 1 si erreur
    beqz a0, mem_bram_ok
    li   a0, 0xE              # Erreur BRAM → affiche 'E'
    call hex_show
    call delay_1s
    j    boot_error
mem_bram_ok:

    # ---- Test mémoire SRAM (0x5000_0000) ----
    call test_sram              # a0 = 0 si OK, 1 si erreur
    beqz a0, mem_sram_ok
    li   a0, 0xA              # Erreur SRAM → affiche 'A'
    call hex_show
    call delay_1s
    j    boot_error
mem_sram_ok:

    # ---- Test mémoire SDRAM (0x1000_0000) ----
    call test_sdram             # a0 = 0 si OK, 1 si erreur, t2 = valeur lue
    beqz a0, mem_sdram_ok
    # Erreur SDRAM : afficher la valeur lue (t2) sur HEX0-3 au lieu de 'D'
    li   t6, HEX_BASE
    sw   t2, 0(t6)              # HEX0-3 = valeur lue, HEX4-7 = 0
    call delay_1s
    li   a0, 0xD              # Puis afficher 'D'
    call hex_show
    call delay_1s
    # SDRAM en erreur → on continue quand même (peut-être pas encore initialisée)
mem_sdram_ok:

    # (test auto-test déjà fait en début de boot — on arrive ici si non déclenché)
    j    no_autotest

no_autotest:

    # ---- Tentative SD card (si SW[0]=1) ----
    li   t0, 0x20000010        # REG_SW dans hmi_periph
    lw   t1, 0(t0)
    andi t1, t1, 1             # SW[0]
    beqz t1, boot_no_sd        # SW[0]=0 → pas de SD, mode UART direct

    call sd_init
    # sd_init retourne a0 = 1 si OK, 0 si pas de carte
    beqz a0, boot_no_sd        # pas de SD → fallback UART

    # ---- SD OK ----
    li   a0, 2                  # Étape 2 : Chargement SDCard
    call hex_show
    call delay_1s              # attendre 1 seconde
    la   a0, str_sdcard
    call uart_puts

    li   a0, 0
    li   a1, LOAD_SECTORS
    li   a2, SDRAM_BASE
    call sd_read_sectors

    la   a0, str_sdram
    call uart_puts

    # Aller à la recherche du marqueur (mode SD)
    j    find_and_jump

# ============================================================================
#  Pas de SD card → fallback UART "PROG?" avec timeout 2s → flash
# ============================================================================
boot_no_sd:
    li   a0, 3                  # Étape 3 : Chargement par UART
    call hex_show
    call delay_1s              # attendre 1 seconde
    la   a0, str_prog           # "PROG?\n"
    call uart_puts

    # Attendre le 1er octet sur UART avec timeout 2 secondes
    call uart_getc_timeout      # a0 = octet reçu, ou 0 si timeout
    li   t0, '#'
    beq  a0, t0, boot_uart_prog # si '#' → mode programmation UART

    # Timeout ou mauvais octet → essayer la flash (étape 4)
    j    boot_flash

# ============================================================================
#  Fallback flash : chercher le marqueur en flash, copier → SDRAM, jump
# ============================================================================
.equ FLASH_BASE, 0x60000000
boot_flash:
    li   a0, 4                  # Étape 4 : Chargement Flash
    call hex_show
    call delay_1s

    # Chercher le marqueur en flash (0x6000_0000 .. 0x6000_FFFF, 64 Ko)
    li   a0, FLASH_BASE
    li   a1, FLASH_BASE + 0x10000 - MARKER_LEN
    la   a2, marker
    call find_marker
    beqz a0, boot_flash_fail    # marqueur non trouvé en flash

    # Marqueur trouvé à l'adresse a0 en flash → copier 64 Ko → SDRAM
    li   a1, MARKER_LEN
    add  a1, a0, a1             # src = marker_end (flash)
    li   a2, SDRAM_BASE         # dst = SDRAM
    li   a4, LOAD_SIZE_UART     # 64 Ko
    mv   a0, a2                 # dst
    call flash_to_sdram         # copier flash → SDRAM

    la   a0, str_jump
    call uart_puts

    li   a0, 5                  # Étape 5 : Jump to application
    call hex_show
    call delay_1s

    li   a0, SDRAM_BASE
    jr   a0                     # SAUT !

boot_flash_fail:
    # Pas de marqueur en flash non plus → reset
    j    _start

# ============================================================================
#  uart_getc_timeout() → a0 = octet reçu, ou 0 si timeout 2s
# ============================================================================
uart_getc_timeout:
    li   t0, UART_STAT
    li   t1, 8333334            # ~2 secondes à 50 MHz (100M cycles / 12 cycles/iter)
uart_to_loop:
    beqz t1, uart_to_fail
    lw   t2, 0(t0)
    andi t2, t2, 1              # bit0 = rx_valid
    bnez t2, uart_to_got
    addi t1, t1, -1
    j    uart_to_loop
uart_to_got:
    li   t0, UART_DATA
    lw   a0, 0(t0)
    andi a0, a0, 0xFF
    ret
uart_to_fail:
    li   a0, 0
    ret

# ============================================================================
#  flash_to_sdram(a0=dst, a1=src_flash, a4=len) — copie flash → SDRAM
# ============================================================================
flash_to_sdram:
    beqz a4, f2s_done
    li   t0, 0
f2s_loop:
    bge  t0, a4, f2s_done
    add  t1, a1, t0             # src flash
    lw   t3, 0(t1)              # lit mot 32 bits en flash
    add  t2, a0, t0             # dst SDRAM
    sw   t3, 0(t2)              # écrit en SDRAM
    addi t0, t0, 4
    j    f2s_loop
f2s_done:
    ret

# ============================================================================
#  Mode programmation UART : recevoir marqueur + 64 Ko → SDRAM
# ============================================================================
boot_uart_prog:
    # Le 1er octet était '#', on cherche le marqueur complet
    # "###RISCV_STARTUP_BOOT_ENTRY###=>" (32 octets)
    # Le '#' reçu est le 1er caractère du marqueur
    la   t1, marker             # ptr marqueur en ROM
    li   t2, 1                  # on a déjà reçu le 1er octet (index 1)
    li   t3, SDRAM_BASE         # destination SDRAM
    # Stocker le '#' reçu en SDRAM
    sb   a0, 0(t3)

boot_uart_marker_loop:
    li   t4, MARKER_LEN
    bge  t2, t4, boot_uart_marker_done
    call uart_getc              # a0 = octet suivant
    sb   a0, 0(t3)              # stocker en SDRAM
    addi t3, t3, 1
    addi t2, t2, 1
    j    boot_uart_marker_loop

boot_uart_marker_done:
    # Marqueur complet reçu en SDRAM — maintenant recevoir 64 Ko
    la   a0, str_uart_ok         # "UART\n" (optionnel)
    call uart_puts

    li   t0, SDRAM_BASE + MARKER_LEN   # destination après marqueur
    li   t1, LOAD_SIZE_UART             # 64 Ko
    addi t1, t1, -1
boot_uart_data_loop:
    bltz t1, boot_uart_data_done
    call uart_getc              # a0 = octet
    sb   a0, 0(t0)
    addi t0, t0, 1
    addi t1, t1, -1
    j    boot_uart_data_loop

boot_uart_data_done:
    # 64 Ko reçus en SDRAM après le marqueur
    la   a0, str_sdram           # "SDRAM\n"
    call uart_puts
    # Aller chercher le marqueur et sauter (même code que SD)
    j    find_and_jump

# ============================================================================
#  Recherche du marqueur en SDRAM + décalage + jump
# ============================================================================
find_and_jump:
    li   a0, SDRAM_BASE
    li   a1, SDRAM_BASE + LOAD_SIZE_SD - MARKER_LEN
    la   a2, marker
    call find_marker
    beqz a0, boot_error

    # memmove(SDRAM_BASE, marker+32, remaining)
    li   a1, MARKER_LEN
    add  a1, a0, a1
    li   a2, SDRAM_BASE
    sub  a3, a0, a2
    li   a4, LOAD_SIZE_SD
    sub  a4, a4, a3
    li   a5, MARKER_LEN
    sub  a4, a4, a5
    mv   a0, a2
    call memmove_fwd

    la   a0, str_jump           # "Jump\n"
    call uart_puts

    li   a0, 5                  # Étape 5 : Jump to application
    call hex_show
    call delay_1s              # attendre 1 seconde

    li   a0, SDRAM_BASE
    jr   a0                     # SAUT !

boot_error:
3:  j    3b

# ============================================================================
#  uart_puts(a0 = ptr) — envoie chaîne sur UART système
# ============================================================================
uart_puts:
    mv   t0, a0
uart_puts_loop:
    lbu  t1, 0(t0)
    beqz t1, uart_puts_done
    # attendre !tx_busy
    li   t2, UART_STAT
1:  lw   t3, 0(t2)
    andi t3, t3, 2
    bnez t3, 1b
    li   t2, UART_DATA
    sw   t1, 0(t2)
    addi t0, t0, 1
    j    uart_puts_loop
uart_puts_done:
    ret

# ============================================================================
#  uart_getc() → a0 = octet reçu (bloquant)
# ============================================================================
uart_getc:
    li   t0, UART_STAT
1:  lw   t1, 0(t0)
    andi t1, t1, 1          # bit0 = rx_valid
    beqz t1, 1b             # attendre réception
    li   t0, UART_DATA
    lw   a0, 0(t0)          # lire (clear rx_valid)
    andi a0, a0, 0xFF
    ret

# ============================================================================
#  sd_init() → a0 = 1 si SD OK, 0 sinon
# ============================================================================
sd_init:
    li   t5, SD_ADDR
    li   t6, SD_CTRL
    li   t0, 0
    sw   t0, 0(t5)          # SD_ADDR = 0
    li   t0, 1
    sw   t0, 0(t6)          # SD_CTRL = 1 (start init)
    # attendre fin avec timeout (~100ms)
    li   t1, 5000000
sd_init_wait:
    beqz t1, sd_init_fail
    li   t5, SD_STAT
    lw   t2, 0(t5)
    andi t2, t2, 1          # bit0 = busy
    beqz t2, sd_init_check_err   # plus busy → vérifier erreur
    addi t1, t1, -1
    j    sd_init_wait
sd_init_check_err:
    li   t5, SD_STAT
    lw   t2, 0(t5)
    andi t2, t2, 4          # bit2 = error (pas de carte)
    bnez t2, sd_init_fail
sd_init_ok:
    li   a0, 1
    ret
sd_init_fail:
    li   a0, 0
    ret

# ============================================================================
#  sd_read_sectors(a0=sect, a1=count, a2=dst)
# ============================================================================
sd_read_sectors:
    mv   t0, a0             # secteur
    mv   t1, a1             # count
    mv   t2, a2             # dst
    li   t5, SD_ADDR
    li   t6, SD_CTRL
sd_rloop:
    beqz t1, sd_rdone
    sw   t0, 0(t5)              # SD_ADDR = secteur
    li   t3, 512
    li   t4, SD_LEN
    sw   t3, 0(t4)              # SD_LEN = 512
    li   t4, SD_DST
    sw   t2, 0(t4)              # SD_DST = dst
    li   t3, 1
    sw   t3, 0(t6)              # SD_CTRL = 1 (start)
2:  li   t4, SD_STAT
    lw   t4, 0(t4)
    andi t4, t4, 1
    bnez t4, 2b
    addi t0, t0, 1
    addi t2, t2, 512
    addi t1, t1, -1
    j    sd_rloop
sd_rdone:
    ret

# ============================================================================
#  find_marker(a0=start, a1=end, a2=marker) → a0
# ============================================================================
find_marker:
    mv   t0, a0
fm_loop:
    bgtu t0, a1, fm_notfound
    mv   t2, a2
    li   t3, 0
    li   t4, 32
fm_cmp:
    bge  t3, t4, fm_found
    lbu  t5, 0(t0)
    lbu  t6, 0(t2)
    bne  t5, t6, fm_next
    addi t0, t0, 1
    addi t2, t2, 1
    addi t3, t3, 1
    j    fm_cmp
fm_next:
    addi t0, t0, 1
    j    fm_loop
fm_found:
    li   t1, 32
    sub  a0, t0, t1
    ret
fm_notfound:
    li   a0, 0
    ret

# ============================================================================
#  memmove_fwd(a0=dst, a1=src, a4=len)
# ============================================================================
memmove_fwd:
    beqz a4, mm_done
    li   t0, 0
mm_loop:
    bge  t0, a4, mm_done
    add  t1, a1, t0
    add  t2, a0, t0
    lw   t3, 0(t1)
    sw   t3, 0(t2)
    addi t0, t0, 4
    j    mm_loop
mm_done:
    ret

# ============================================================================
#  hex_show(a0 = valeur 0-15) — affiche sur HEX0 (bits [7:0] de REG_HEX)
# ============================================================================
hex_show:
    li   t0, HEX_BASE
    sw   a0, 0(t0)          # écrit la valeur sur le registre HEX (HEX0)
    ret

# ============================================================================
#  delay_1s() — attend ~1 seconde (50 MHz, ~12 cycles/iteration à cause du bus)
#  Chaque instruction passe par le bus_arbiter (IDLE→REQ→WAIT→DONE = 4 cycles)
#  Boucle = beqz(4) + addi(4) + j(4) = 12 cycles → 50M/12 ≈ 4,17M iterations
# ============================================================================
.equ CPU_FREQ_HZ, 4166667    # 50 MHz / 12 cycles par iteration
delay_1s:
    li   t0, CPU_FREQ_HZ
delay_1s_loop:
    beqz t0, delay_1s_done
    addi t0, t0, -1
    j    delay_1s_loop
delay_1s_done:
    ret

# ============================================================================
#  test_bram() — teste la BRAM interne (0x0000_1000 .. 0x0000_7000)
#  Écrit un pattern, relit, vérifie. Retourne a0 = 0 si OK, 1 si erreur.
# ============================================================================
.equ TEST_PATTERN, 0xA5A5A5A5
test_bram:
    li   t0, 0x00001000        # adresse de test (loin du code)
    li   t1, TEST_PATTERN
    sw   t1, 0(t0)
    lw   t2, 0(t0)
    bne  t1, t2, test_bram_err
    li   a0, 0
    ret
test_bram_err:
    li   a0, 1
    ret

# ============================================================================
#  test_sram() — teste la SRAM externe (0x5000_0000)
#  Retourne a0 = 0 si OK, 1 si erreur.
# ============================================================================
.equ SRAM_BASE, 0x50000000
test_sram:
    li   t0, SRAM_BASE
    li   t1, TEST_PATTERN
    sw   t1, 0(t0)             # écrit 16 bits bas
    li   t5, 1000              # délai pour laisser la SRAM finir l'écriture
1:  addi t5, t5, -1
    bnez t5, 1b
    lw   t2, 0(t0)             # relit
    li   t4, 0xFFFF
    and  t2, t2, t4           # masque 16 bits
    li   t3, 0xA5A5
    bne  t2, t3, test_sram_err
    li   a0, 0
    ret
test_sram_err:
    li   a0, 1
    ret

# ============================================================================
#  test_sdram() — teste la SDRAM externe (0x1000_0000)
#  Retourne a0 = 0 si OK, 1 si erreur.
#  Debug : affiche la valeur lue sur HEX0-HEX7 (32 bits)
# ============================================================================
test_sdram:
    li   t0, SDRAM_BASE
    li   t1, TEST_PATTERN
    sw   t1, 0(t0)
    li   t5, 10000             # délai pour le contrôleur SDRAM (100 MHz, CDC)
1:  addi t5, t5, -1
    bnez t5, 1b
    lw   t2, 0(t0)
    # Debug : écrire la valeur lue t2 sur le registre HEX (32 bits → HEX0-HEX3)
    li   t6, HEX_BASE
    sw   t2, 0(t6)
    bne  t1, t2, test_sdram_err
    li   a0, 0
    ret
test_sdram_err:
    li   a0, 1
    ret

# ---- vga_tag_hex8(a0=line, a1=tag, a2=value) — col 0 ----
vga_tag_hex8:
    addi sp, sp, -8
    sw   ra, 0(sp)
    li   a3, 0                # col 0
    call vga_tag_hex8c
    lw   ra, 0(sp)
    addi sp, sp, 8
    ret

# ---- vga_tag_hex8c(a0=line, a1=tag, a2=value, a3=col) — affiche "X=vvvvvvvv" via vga_puts ----
vga_tag_hex8c:
    addi sp, sp, -24
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    mv   s0, a0              # line
    addi t0, sp, 8           # buf = sp+8 (ne pas écraser ra@0 et s0@4)
    sb   a1, 0(t0)           # buf[0] = tag
    li   t1, '='
    sb   t1, 1(t0)           # buf[1] = '='
    li   t2, 8                # 8 chiffres hex
    mv   t3, a2              # value
vga_th_loop:
    addi t2, t2, -1
    slli t4, t2, 2
    srl  t5, t3, t4
    andi t5, t5, 0xF
    li   t6, 10
    blt  t5, t6, vga_th_dig
    addi t5, t5, 55          # 'A'-10
    j    vga_th_store
vga_th_dig:
    addi t5, t5, 48          # '0'
vga_th_store:
    li   t6, 9
    sub  t6, t6, t2          # index = 9 - t2  (t2=7 → buf[2] = MSB)
    add  t6, t0, t6
    sb   t5, 0(t6)           # buf[2..9], MSB en premier
    bnez t2, vga_th_loop
    sb   zero, 10(t0)        # NUL
    # vga_puts(a0=col, a1=line, a2=buf, a3=blanc) — col vient de a3 sauvé? non : a3=col en entrée, mais a3 a été écrasé?
    # a3 (col) est conservé : on ne l'a pas modifié depuis l'entrée. Mais sb/li utilisent t regs, a3 intact.
    mv   a2, t0
    mv   a1, s0
    # a0 = col (a3 en entrée) → on doit déplacer : sauver col dans s1? frame pleine. Utilisons t0? non, buf.
    # Solution : col passé dans a3, on le remet dans a0 ici (a3 sera écrasé par la couleur après)
    mv   t1, a3              # col
    li   a3, 0xFF            # blanc 8bpp
    mv   a0, t1
    call vga_puts
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    addi sp, sp, 24
    ret

# ============================================================================
#  la_demo — Analyseur logique 16 voies (KEY[2] enfoncée au boot)
#  Acquisition (trigger = LA_TRIG_BIT de la_config.v : FVAL bit3 en mode réel) puis tracé VGA :
#  16 voies, y = 80 + b*16, couleurs alternées bleu/rouge/vert/jaune,
#  numéro de voie en début et fin de ligne. Monocoup : KEY[2] = nouvelle acquisition.
# ============================================================================
.equ LA_CTRL,  0x20000900
.equ LA_STAT,  0x20000904
.equ LA_COUNT, 0x20000908
.equ LA_TRIG,  0x2000090C
.equ LA_IDX,   0x20000910
.equ LA_DATA,  0x20000914
.equ LA_DEPTH, 1024

la_demo:
    addi sp, sp, -32
    sw   s0, 0(sp)
    sw   s1, 4(sp)
    sw   s3, 8(sp)
    sw   s4, 12(sp)
    sw   s5, 16(sp)
    sw   s6, 20(sp)
    sw   s7, 24(sp)
    li   a0, 0xB
    call hex_show             # HEX=B : mode analyseur logique
    # Arme la capture caméra (start_capture) pour que la voie 7V (fb_valid) soit visible
    li   t0, 0x20000700       # REG_CAM_CTRL
    li   t1, 1
    sw   t1, 0(t0)
    # Arme le moteur de capture en mode CONTINU (start|sw_trig = 0x03) pour voir
    # 8r (sdram_req) à chaque trame (le CPU n'utilise pas la SDRAM en mode LA)
    li   t0, 0x20000820       # CAM_ENG_CTRL
    li   t1, 0x03
    sw   t1, 0(t0)
la_loop:
    # efface les 3 lignes de texte
    li   a0, 0
la_clr_txt:
    li   a1, 0
    call vga_clear_line
    addi a0, a0, 1
    li   t0, 3
    bltu a0, t0, la_clr_txt
    # remplissage rapide (sw directs) de la zone chronogramme : y 80..335, BLANC
    # 8 bpp : adresse = 0x50000000 + 80*640 = 0x5000C800, nb mots = 256*160 = 40960
    li   t0, 0x5000C800
    li   t1, 40960
    li   t2, -1               # 0xFFFFFFFF = 4 pixels blancs 8 bpp
la_fill:
    beqz t1, la_fill_done
    sw   t2, 0(t0)
    addi t0, t0, 4
    addi t1, t1, -1
    j    la_fill
la_fill_done:
    # séparateurs noirs 1 px entre les bandes : y = 95,111,...,319 ; 320 mots (640 px) chacun
    li   t1, 95               # y
la_sep_loop:
    li   t3, 320
    bgeu t1, t3, la_sep_done  # tant que y < 320
    li   t0, 0x50000000
    li   t3, 640
    mul  t3, t1, t3
    add  t0, t0, t3           # adresse ligne y (8 bpp : 640 octets/ligne)
    li   t3, 160              # 160 mots = 640 px noirs
la_sep_row:
    beqz t3, la_sep_next
    sw   zero, 0(t0)
    addi t0, t0, 4
    addi t3, t3, -1
    j    la_sep_row
la_sep_next:
    addi t1, t1, 16
    j    la_sep_loop
la_sep_done:
    # titre
    li   a0, 0
    li   a1, 0
    la   a2, str_la
    li   a3, 0x1C
    call vga_puts
    # liste des voies en haut à droite : 2 colonnes (0-7 / 8-F), lignes 0..7, blanc
    li   s7, 0
la_names_loop:
    li   t0, 16
    bgeu s7, t0, la_names_done
    andi a1, s7, 7            # ligne = b mod 8
    li   a0, 54               # colonne 54 (voies 0-7) ou 66 (voies 8-F)
    li   t2, 8
    bltu s7, t2, la_n_col
    li   a0, 66
la_n_col:
    la   t0, la_names
    slli t1, s7, 2
    add  t0, t0, t1
    lw   a2, 0(t0)            # chaîne "<num><nom>"
    li   a3, 0xFF             # blanc sur fond noir (8 bpp)
    call vga_puts
    addi s7, s7, 1
    j    la_names_loop
la_names_done:
    # arme l'analyseur avec le trigger configuré dans la_config.v (défaut), puis CTRL=1
    li   t0, LA_TRIG
    lw   t1, 0(t0)            # TRIG est relisable : trigger par défaut du hardware
    sw   t1, 0(t0)
    li   t0, LA_CTRL
    li   t1, 1
    sw   t1, 0(t0)
    li   a0, 1
    call hex_show             # HEX=1 : armé
    # attendre done (STATUS bit2), timeout ~5s
    li   t3, 5000000
la_wait:
    beqz t3, la_render
    li   t0, LA_STAT
    lw   t1, 0(t0)
    andi t1, t1, 4
    bnez t1, la_render
    addi t3, t3, -1
    j    la_wait
la_render:
    li   a0, 2
    call hex_show             # HEX=2 : done (ou timeout)
    li   t0, LA_COUNT
    lw   s4, 0(t0)            # s4 = nombre d'échantillons
    li   t0, HEX_BASE
    sw   s4, 0(t0)            # HEX = count (16 bits bas sur HEX0-3)
    li   a0, 1
    li   a1, 'N'
    mv   a2, s4
    call vga_tag_hex8
    li   t0, LA_STAT
    lw   a2, 0(t0)
    li   a0, 2
    li   a1, 'S'
    call vga_tag_hex8
    li   a0, 3
    call hex_show             # HEX=3 : avant tracé
    # bordure 1 px de la zone chronogramme (x 0..639, y 78 et y 336)
    li   s5, 0
la_border_x:
    li   t0, 640
    bgeu s5, t0, la_border_done
    mv   a0, s5
    li   a1, 78
    li   a2, 0xFF
    call vga_plot
    mv   a0, s5
    li   a1, 336
    li   a2, 0xFF
    call vga_plot
    addi s5, s5, 1
    j    la_border_x
la_border_done:
    li   s5, 78
la_border_y:
    li   t0, 337
    bgeu s5, t0, la_border_done2
    li   a0, 0
    mv   a1, s5
    li   a2, 0xFF
    call vga_plot
    li   a0, 639
    mv   a1, s5
    li   a2, 0xFF
    call vga_plot
    addi s5, s5, 1
    j    la_border_y
la_border_done2:
    # tracé par colonne : x = 8..631 (marges pour les étiquettes 0..7 et 632..639)
    # i = (x-8)*1024/624 : 1024 échantillons sur 624 px ≈ 1,64 échantillon/px (monotone, i = 0..1022)
    # voie b : y_base = 80 + b*16, fond BLANC ; niveau haut = 1 px en y_base+2,
    # niveau bas = 1 px en y_base+10, front = ligne verticale 1 px ;
    # couleur de la voie = palette[b mod 4] : bleu, rouge, vert, noir
    li   s4, LA_DEPTH         # s4 = profondeur (count max)
    li   s5, 8                # x
    li   s3, 0                # échantillon précédent
la_plot_loop:
    li   t0, 632
    bgeu s5, t0, la_done_plot
    li   t1, LA_DEPTH
    addi t2, s5, -8
    mul  t1, t2, t1
    li   t2, 624
    divu t1, t1, t2           # t1 = i = (x-8)*1024/624
    li   t0, LA_IDX
    sw   t1, 0(t0)
    li   t0, LA_DATA
    lw   s6, 0(t0)            # échantillon courant (16 bits)
    li   s7, 0                # b
la_bit_loop:
    li   t3, 16
    bgeu s7, t3, la_next_sample
    andi t3, s7, 3            # indice couleur = b mod 4
    slli t3, t3, 2
    la   t0, la_col
    add  t0, t0, t3
    lw   s0, 0(t0)            # s0 = couleur de la voie (haut / bas / fronts)
    srl  t4, s6, s7
    andi t4, t4, 1            # bit b courant
    mv   s1, t4               # sauvegardé (t4 est écrasé par vga_plot)
    li   a1, 80
    li   t6, 16
    mul  t6, s7, t6
    add  a1, a1, t6           # y_base = 80 + b*16
    beqz t4, la_low
    addi a1, a1, 2            # niveau haut : y_base+2
    mv   a2, s0
    j    la_do_plot
la_low:
    addi a1, a1, 10           # niveau bas : y_base+10
    mv   a2, s0               # même couleur que le niveau haut
la_do_plot:
    mv   a0, s5
    call vga_plot             # 1 seul pixel (haut : y_base+2, bas : y_base+10)
    # front vertical si le bit a changé (toute la hauteur de la voie)
    # t4/t5 ayant été écrasés par vga_plot, on recalcule le bit précédent depuis s3
    srl  t5, s3, s7
    andi t5, t5, 1            # bit b précédent
    beq  s1, t5, la_no_edge
    li   a1, 80
    li   t6, 16
    mul  t6, s7, t6
    add  a1, a1, t6
    addi a1, a1, 2           # y haut de la voie
la_edge_loop:
    li   t6, 80
    li   t0, 16
    mul  t0, s7, t0
    add  t6, t6, t0
    addi t6, t6, 11          # y bas du front = y_base+10 (point bas), tracé jusqu'à y_base+10 inclus
    bgeu a1, t6, la_no_edge
    mv   a0, s5
    mv   a2, s0
    call vga_plot
    addi a1, a1, 1
    j    la_edge_loop
la_no_edge:
    addi s7, s7, 1
    j    la_bit_loop
la_next_sample:
    mv   s3, s6
    addi s5, s5, 1
    j    la_plot_loop
la_done_plot:
    li   a0, 4
    call hex_show             # HEX=4 : tracé terminé
    # étiquettes de voies : numéro (0-F) en début ET fin de chaque ligne, noir sur bande blanche
    # décalées de +4 px vers le bas pour centrer dans la bande (points bas à y_base+10)
    li   s7, 0                # b
la_label_loop:
    li   t0, 16
    bgeu s7, t0, la_labels_done
    li   s6, 80
    li   t6, 16
    mul  t6, s7, t6
    add  s6, s6, t6
    addi s6, s6, 4            # y = 80 + 16b + 4 (s6 conservé : la_num_char clobber a1)
    mv   a2, s7               # index glyphe = b (0..15 = chiffres/hex)
    li   a3, 0x0000           # noir, fond blanc conservé
    li   a0, 0                # début de ligne (x = 0..7)
    mv   a1, s6
    call la_num_char
    li   a0, 632              # fin de ligne (x = 632..639)
    mv   a1, s6
    call la_num_char
    addi s7, s7, 1
    j    la_label_loop
la_labels_done:
    # mode monocoup : attendre un nouvel appui sur KEY[2] (front descendant bit2)
    li   t0, 0x2000000C
la_wait_release:
    lw   t1, 0(t0)
    andi t1, t1, 4
    beqz t1, la_wait_release  # KEY[2] encore enfoncée → attendre le relâchement
la_wait_press:
    lw   t1, 0(t0)
    andi t1, t1, 4
    bnez t1, la_wait_press    # relâchée → attendre un nouvel appui
    j    la_idle             # appui KEY[2] détecté → boucle d'attente (KEY[2]=LA, KEY[3]=capture)

# ---- Boucle d'attente : KEY[2] = nouvelle acquisition LA, KEY[3] = trigger capture caméra ----
la_idle:
    li   t0, 0x2000000C        # REG_KEY
    lw   t1, 0(t0)
    andi t2, t1, 4            # bit2 = KEY[2]
    beqz t2, la_loop           # KEY[2] enfoncée → nouvelle acquisition LA
    andi t2, t1, 8             # bit3 = KEY[3] (actif bas)
    bnez t2, la_idle           # pas enfoncée → continuer à attendre
    # KEY[3] enfoncée → attendre le relâchement
la_key3_rel:
    lw   t1, 0(t0)
    andi t2, t1, 8
    beqz t2, la_key3_rel
    # déclencher une capture single-shot
    li   t0, 0x20000820        # CAM_ENG_CTRL
    li   t1, 0x10
    sw   t1, 0(t0)
    li   t1, 0x13              # start|single|sw_trig
    sw   t1, 0(t0)
    j    la_idle
    lw   s0, 0(sp)
    lw   s1, 4(sp)
    lw   s3, 8(sp)
    lw   s4, 12(sp)
    lw   s5, 16(sp)
    lw   s6, 20(sp)
    lw   s7, 24(sp)
    addi sp, sp, 32
    j    no_autotest

# ============================================================================
#  autotest_camera — Auto-test caméra (déclenché par KEY[1] enfoncé au boot)
#  Boucle: capture image → compte pixels gris > 128 → affiche HEX0-3
#  jusqu'à relâchement de KEY[1]. Papier noir/blanc devant caméra = test rapide.
# ============================================================================
.equ CAM_ENG_BASE,   0x20000800
.equ CAM_ENG_CTRL,   0x20000820
.equ CAM_ENG_STATUS, 0x20000824
.equ CAM_ENG_WIDTH,  0x20000828
.equ CAM_ENG_HEIGHT, 0x2000082C
.equ CAM_ENG_BUF0,   0x20000830
.equ CAM_ENG_BUF1,   0x20000834
.equ CAM_ENG_TIMER,  0x20000838
.equ CAM_ENG_FCNT,   0x2000083C
.equ REG_KEY,        0x2000000C
.equ CAM_W,          640
.equ CAM_H,          480
.equ CAMW,           640    # résolution capteur (sortie 640x480, 1:1 avec le VGA)
.equ CAMH,           480
.equ NOISE_THR,      128

autotest_camera:
    li   a0, 0xC              # affiche 'C' = Camera test
    call hex_show
    call delay_1s
    la   a0, str_camtest
    call uart_puts

    # ---- Init SCCB (config OV5640 via I2C) ----
    li   t0, 0x20000740       # CAM I2C CTRL
    li   t1, 1                # start init
    sw   t1, 0(t0)
    # Attendre init_done (timeout ~2s)
    li   t0, 0x2000074C       # CAM I2C STATUS
    li   t3, 7000000          # ~2s (7M × 15 cycles / 50MHz)
autotest_i2c_wait:
    beqz t3, autotest_i2c_done
    lw   t1, 0(t0)
    andi t1, t1, 2            # bit1 = done
    bnez t1, autotest_i2c_done
    addi t3, t3, -1
    j    autotest_i2c_wait
autotest_i2c_done:
    # (stage SCCB done — pas d'affichage intermédiaire)

    # ---- Activer start_capture du d5m_controller (0x20000700 bit0) ----
    li   t0, 0x20000700       # REG_CAM_CTRL
    li   t1, 1                # bit0 = start_capture
    sw   t1, 0(t0)
    # Configurer width/height du d5m_controller aussi (1280x960)
    li   t0, 0x20000708       # REG_CAM_WIDTH
    li   t1, CAMW
    sw   t1, 0(t0)
    li   t0, 0x2000070C       # REG_CAM_HEIGHT
    li   t1, CAMH
    sw   t1, 0(t0)

    # ---- Init moteur caméra ----
    li   t0, CAM_ENG_WIDTH
    li   t1, CAMW
    sw   t1, 0(t0)
    li   t0, CAM_ENG_HEIGHT
    li   t1, CAMH
    sw   t1, 0(t0)
    li   t0, CAM_ENG_BUF0
    li   t1, SDRAM_BASE
    sw   t1, 0(t0)
    # BUF1 = SDRAM_BASE + 1280*960*2 octets (2 pixels RGB565 par mot 32 bits)
    li   t0, CAM_ENG_BUF1
    li   t1, CAMW
    li   t2, CAMH
    mul  t1, t1, t2
    slli t1, t1, 1            # *2 octets
    li   t2, SDRAM_BASE
    add  t1, t1, t2
    sw   t1, 0(t0)
    li   t0, CAM_ENG_TIMER
    sw   zero, 0(t0)
    # CTRL = start | single_shot (0x11) : une trame par trigger, le CPU lit
    # le buffer entre deux captures (la caméra a priorité SDRAM pendant la capture)
    li   t0, CAM_ENG_CTRL
    li   t1, 0x10             # desarmé : pas de transfert caméra pendant le test motif
    sw   t1, 0(t0)

    # Attendre que la caméra produise des trames (init OV5640 ~10ms après reset)
    call delay_1s
    # Marqueur : ligne 7 "CAM" (rows 56-63, hors zone copie qui démarre row 64)
    li   a0, 0
    li   a1, 7
    la   a2, str_cam
    li   a3, 0xFF
    call vga_puts
    li   a0, 7
    call hex_show              # HEX=7 si CAP affiché

    # Debug: pix_count (HEX4-7, 0x20000720) + first_pixel (HEX0-3, 0x20000724)
    li   t0, 0x20000720
    lw   t1, 0(t0)
    li   t0, 0x20000724
    lw   t2, 0(t0)
    slli t1, t1, 16
    slli t2, t2, 16; srli t2, t2, 16
    or   t1, t1, t2
    li   t0, HEX_BASE
    sw   t1, 0(t0)
    call delay_1s
    li   t0, 0x20000720
    lw   t1, 0(t0)
    li   t0, 0x20000724
    lw   t2, 0(t0)
    slli t1, t1, 16
    slli t2, t2, 16; srli t2, t2, 16
    or   t1, t1, t2
    li   t0, HEX_BASE
    sw   t1, 0(t0)

    # ---- TEST : pré-remplissage de BUF0 UNE SEULE FOIS avec un motif connu ----
    # bandes verticales blanc/rouge (64 px) + bandes horizontales bleues
    # de largeurs variables (lignes 80-92, 200-230, 400-444).
    li   t0, SDRAM_BASE
    li   t1, 0                 # row
autotest_fill_row:
    li   t2, CAMH              # 480 lignes
    bge  t1, t2, autotest_loop
    li   t3, 0                 # index mot dans la ligne
autotest_fill_col:
    li   t2, CAMW/2            # 320 mots par ligne
    bge  t3, t2, autotest_fill_row_next
    # diagonales vertes : (ligne + col_mot) mod 64 < 6
    add  t4, t1, t3
    andi t4, t4, 63
    li   t6, 6
    blt  t4, t6, fill_green
    li   t5, 0                 # flag bleu
    li   t6, 80
    blt  t1, t6, fill_chk2
    li   t6, 93
    bge  t1, t6, fill_chk2
    li   t5, 1
fill_chk2:
    li   t6, 200
    blt  t1, t6, fill_chk3
    li   t6, 231
    bge  t1, t6, fill_chk3
    li   t5, 1
fill_chk3:
    li   t6, 400
    blt  t1, t6, fill_chk_bd
    li   t6, 445
    bge  t1, t6, fill_chk_bd
    li   t5, 1
fill_chk_bd:
    bnez t5, fill_blue
    srli t4, t3, 5
    andi t4, t4, 1
    beqz t4, fill_white
    li   t4, 0xF800            # rouge
    j    fill_go
fill_blue:
    li   t4, 0x001F            # bleu
    j    fill_go
fill_green:
    li   t4, 0x07E0            # vert
    j    fill_go
fill_white:
    li   t4, 0xFFFF            # blanc
fill_go:
    slli t4, t4, 16
    or   t4, t4, t4
    sw   t4, 0(t0)
    addi t0, t0, 4
    addi t3, t3, 1
    j    autotest_fill_col
autotest_fill_row_next:
    addi t1, t1, 1
    j    autotest_fill_row

autotest_loop:
    # ---- Vérifier sortie auto-test : SW[2]=0 ET KEY[1] relâchée ----
    li   t0, 0x20000010        # REG_SW
    lw   t1, 0(t0)
    andi t1, t1, 4             # bit2 = SW[2]
    bnez t1, autotest_stay     # SW[2]=1 → rester
    li   t0, 0x2000000C        # REG_KEY
    lw   t1, 0(t0)
    andi t1, t1, 2             # bit1 = KEY[1] (actif bas)
    beqz t1, autotest_stay     # KEY[1] enfoncée → rester
    j    autotest_done         # les deux relâchés → fin
autotest_stay:

    # ---- TEST : BUF0 pré-rempli UNE SEULE FOIS avant la boucle (voir autotest_fill_once).
    # La boucle ne fait plus que compter + copier SDRAM→SRAM. ----
    li   s5, SDRAM_BASE       # buffer "caméra" = BUF0 pré-rempli
    j    autotest_count_pixels

autotest_count_pixels:
    # Tags S= et F= affichés TÔT (avant count/copie) pour debug même si blocage ensuite
    li   a0, 1
    li   a1, 'S'
    li   t0, CAM_ENG_STATUS
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 2
    li   a1, 'F'
    li   t0, CAM_ENG_FCNT
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 0xA
    call hex_show             # HEX=A : comptage pixels

    # ---- Compter pixels gris > 128 dans le dernier buffer écrit (s5), sous-échantillonné 4x ----
    # SDRAM : 2 pixels RGB565 par mot 32 bits (pair en [31:16], impair en [15:0])
    mv   t0, s5                # adresse du dernier buffer écrit
    li   t1, 120              # lignes (sous-échantillonné 4x)
    li   t3, 0                # compteur bruit
autotest_cy:
    beqz t1, autotest_count_done
    li   t2, 160              # colonnes (sous-échantillonné 4x)
autotest_cx:
    beqz t2, autotest_cy_next
    lw   t4, 0(t0)            # mot = 2 pixels caméra ; on prend le pixel pair [15:0]
    slli a0, t4, 16; srli a0, a0, 16
    call rgb565_gray
    li   t5, NOISE_THR
    bgtu a0, t5, autotest_noise
    j    autotest_cx_next
autotest_noise:
    addi t3, t3, 1
autotest_cx_next:
    addi t0, t0, 16           # 4 mots caméra lus (8 pixels) → sous-échantillonnage 4x
    addi t2, t2, -1
    j    autotest_cx
autotest_cy_next:
    li   t6, 3840
    add  t0, t0, t6           # saute 3 lignes caméra (3*640 px = 3840 octets)
    addi t1, t1, -1
    j    autotest_cy
autotest_count_done:
    li   a0, 0xC
    call hex_show             # HEX=C : comptage terminé

autotest_disp:
    # Désarme le moteur pendant la copie → plus de cam_req, le CPU lit la SDRAM librement
    li   t0, CAM_ENG_CTRL
    li   t1, 0x10             # single_shot, start=0 → désarmé
    sw   t1, 0(t0)
    li   a0, 0xB
    call hex_show             # HEX=B : copie SDRAM→SRAM en cours
    mv   s4, t3              # sauvegarde du count (la copie clobbera t3)
    li   t0, HEX_BASE
    sw   s5, 0(t0)            # HEX = adresse du buffer lu (s5)
    # ---- Copier SDRAM → SRAM (frame buffer VGA) 1:1 ----
    # Capteur 640x480 (2 pixels RGB565 par mot 32 bits) = VGA 640x480 (1 px/mot 16 bits)
    # → un mot caméra 32 bits = exactement un mot SRAM 32 bits (2 pixels VGA) : memcpy direct.
    # On saute les 72 premières lignes (zone texte 9 lignes x 8 px) des deux côtés.
    # Source fixée sur BUF0 pour le debug (s5 = dernier buffer écrit sinon).
    li   t0, SDRAM_BASE
    li   t1, 72
    li   t2, CAMW
    mul  t1, t1, t2
    slli t1, t1, 1            # 72*640*2 octets jusqu'à la ligne caméra 72
    add  t0, t0, t1
    li   t1, 0x50000000
    li   t3, 72
    li   t4, CAM_W
    mul  t3, t3, t4           # dst offset = 72*640 octets (8 bpp : 640 octets/ligne)
    add  t1, t1, t3
    li   t5, CAMH - 72         # 408 lignes à copier (lignes 72..479)
autotest_copy_y:
    beqz t5, autotest_show
    li   t2, 160              # 160 mots 32 bits par ligne (640 pixels 8 bpp)
autotest_copy_x:
    beqz t2, autotest_copy_y_next
    # TEST : motif direct en SRAM (pas de lecture SDRAM) — géométrie 8 bpp
    # t5 = ligne restante (408..1), t2 = mots restants dans la ligne (160..1)
    # ligne image = 408 - t5 + 72 ; col mot = 160 - t2
    li   t3, 408
    sub  t3, t3, t5           # ligne courante 0..407
    addi t3, t3, 72           # ligne camera équivalente 72..479
    li   t4, 160
    sub  t4, t4, t2           # index mot dans la ligne 0..159
    # diagonales vertes : (ligne + col_mot) mod 64 < 6
    add  a4, t3, t4
    andi a4, a4, 63
    li   t6, 6
    blt  a4, t6, fgreen
    li   t6, 0                # bleu ?
    # bandes bleues : lignes 80-92, 200-230, 400-444
    li   a4, 80
    blt  t3, a4, fb2
    li   a4, 93
    bge  t3, a4, fb2
    li   t6, 1
fb2:
    li   a4, 200
    blt  t3, a4, fb3
    li   a4, 231
    bge  t3, a4, fb3
    li   t6, 1
fb3:
    li   a4, 400
    blt  t3, a4, fbd
    li   a4, 445
    bge  t3, a4, fbd
    li   t6, 1
fbd:
    bnez t6, fblue
    srli a4, t4, 4             # bandes verticales 64 px = 16 mots de 4 px
    andi a4, a4, 1
    beqz a4, fwhite
    li   a4, 0xE0             # rouge 8bpp
    j    fgo
fblue:
    li   a4, 0x03             # bleu 8bpp
    j    fgo
fgreen:
    li   a4, 0x1C             # vert 8bpp
    j    fgo
fwhite:
    li   a4, 0xFF             # blanc 8bpp
fgo:
    andi a4, a4, 0xFF
    slli t3, a4, 8
    or   a4, a4, t3
    slli t3, a4, 16
    or   t3, a4, t3           # {c,c,c,c} = 4 pixels identiques
    sw   t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, -1
    j    autotest_copy_x
autotest_copy_y_next:
    addi t5, t5, -1
    j    autotest_copy_y

autotest_show:
    # Marqueur "SHW" ligne 7 : prouve que autotest_show est atteint
    li   a0, 0
    li   a1, 7
    la   a2, str_shw
    li   a3, 0xE0
    call vga_puts
    li   a0, 8
    call hex_show              # HEX=8 si autotest_show atteint (écrasé ensuite par count)
    # HEX = {fcnt[15:0] en HEX4-7, count[15:0] en HEX0-3}
    li   t0, CAM_ENG_FCNT
    lw   t5, 0(t0)
    slli t5, t5, 16
    li   t6, 0xFFFF
    and   t6, s4, t6          # s4 = count (sauvé avant la copie)
    or   t5, t5, t6
    li   t0, HEX_BASE
    sw   t5, 0(t0)

    # ---- Colonne gauche (col 0) ----
    li   a0, 0
    li   a1, 'C'
    mv   a2, s4
    call vga_tag_hex8
    li   a0, 1
    li   a1, 'F'
    li   t0, CAM_ENG_FCNT
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 2
    li   a1, 'n'
    li   t0, 0x20000730
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 3
    li   a1, 'K'
    li   t0, 0x20000728
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 4
    li   a1, 'V'
    li   t0, 0x2000072C
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 5
    li   a1, 'S'
    li   t0, CAM_ENG_STATUS
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 6
    li   a1, '0'
    li   t0, SDRAM_BASE
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 8
    li   a1, '4'
    li   t0, 0x20000838
    lw   a2, 0(t0)
    call vga_tag_hex8
    li   a0, 7
    li   a1, 'L'
    li   t0, 0x2000073C
    lw   a2, 0(t0)
    call vga_tag_hex8
    # ---- Colonne droite (col 12) ----
    li   a0, 0
    li   a1, 'P'
    li   t0, 0x20000720
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 1
    li   a1, 'p'
    li   t0, 0x20000724
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 2
    li   a1, '1'
    li   t0, SDRAM_BASE
    lw   a2, 4(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 3
    li   a1, '2'
    li   t0, SDRAM_BASE
    addi t0, t0, 0x400
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 4
    li   a1, '3'
    li   t0, SDRAM_BASE
    li   t1, 0x8000
    add  t0, t0, t1
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    # ---- readback SRAM (destination de la copie) : comparaison avec la source ----
    li   a0, 9
    li   a1, 'd'              # mot SRAM destination ligne 72, début
    li   t0, 0x50016800
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 10
    li   a1, 'e'              # mot SRAM destination +0x400
    li   t0, 0x50016C00
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 11
    li   a1, 'f'              # mot SDRAM source de la copie (BUF0 + 0x16800)
    li   t0, 0x10016800
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 12
    li   a1, 'g'              # mot SDRAM source +0x400
    li   t0, 0x10016C00
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 5
    li   a1, 'r'
    li   t0, CAM_ENG_CTRL
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 6
    li   a1, 'i'
    li   t0, 0x2000074C
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    li   a0, 7
    li   a1, 'E'
    li   t0, 0x20000740
    lw   a2, 0(t0)
    li   a3, 12
    call vga_tag_hex8c
    # ---- Troisième colonne (col 24) ----
    li   a0, 0
    li   a1, '5'
    li   t0, 0x2000071C
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 1
    li   a1, '6'
    li   t0, 0x20000718
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 2
    li   a1, '7'
    li   t0, 0x20000700
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 3
    li   a1, '8'
    li   t0, 0x20000828
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 4
    li   a1, '9'
    li   t0, 0x20000830
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 5
    li   a1, 'A'
    li   t0, 0x20000834
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 6
    li   a1, 'B'
    li   t0, 0x20000734
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 7
    li   a1, 'C'
    li   t0, 0x20000738
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c
    li   a0, 8
    li   a1, 'b'
    li   t0, 0x20000744
    lw   a2, 0(t0)
    li   a3, 24
    call vga_tag_hex8c

    j    autotest_loop

autotest_done:
    # KEY[1] relâchée → retour au boot normal
    li   a0, 0
    call hex_show
    j    no_autotest

# ============================================================================
#  rgb565_gray(a0 = pixel RGB565) → a0 = gray 8 bits
#  Y = (77*R8 + 150*G8 + 29*B8) >> 8
# ============================================================================
rgb565_gray:
    # R5 = (a0 >> 11) & 0x1F
    srli t6, a0, 11
    andi t6, t6, 0x1F
    # G6 = (a0 >> 5) & 0x3F
    srli a1, a0, 5
    andi a1, a1, 0x3F
    # B5 = a0 & 0x1F
    andi a2, a0, 0x1F
    # R8 = (R5 << 3) | (R5 >> 2)
    slli t6, t6, 3
    srli a3, a0, 11
    andi a3, a3, 0x1F
    srli a3, a3, 2
    or   t6, t6, a3
    # G8 = (G6 << 2) | (G6 >> 4)
    slli a1, a1, 2
    srli a3, a0, 5
    andi a3, a3, 0x3F
    srli a3, a3, 4
    or   a1, a1, a3
    # B8 = (B5 << 3) | (B5 >> 2)
    slli a2, a2, 3
    andi a3, a0, 0x1F
    srli a3, a3, 2
    or   a2, a2, a3
    # Y = (77*R8 + 150*G8 + 29*B8) >> 8
    li   a3, 77
    mul  t6, t6, a3
    li   a3, 150
    mul  a1, a1, a3
    add  t6, t6, a1
    li   a3, 29
    mul  a2, a2, a3
    add  t6, t6, a2
    srli a0, t6, 8
    ret

# ============================================================================
# ============================================================================
#  routines VGA texte — affichage de valeurs sur l'écran VGA
#  Frame buffer SRAM @ 0x5000_0000, 640x480, 8 bpp (1 octet = 1 pixel RRRGGGBB ou gris)
#  4 pixels par mot 32 bits CPU : pixel x%4=0 en [7:0], 1 en [15:8], 2 en [23:16], 3 en [31:24]
# ============================================================================
.equ VGA_FB,     0x50000000
.equ VGA_W,      640
.equ TXT_WHITE,  0xFF
.equ TXT_GREEN,  0x1C
.equ TXT_RED,    0xE0

# ---- vga_plot(a0=x, a1=y, a2=color8) — trace 1 pixel 8 bpp (RMW sur mot 32 bits) ----
vga_plot:
    li   t0, VGA_W
    mul  t1, a1, t0          # y*640
    add  t1, t1, a0          # offset octet = y*640 + x
    li   t2, 0xFFFFFFFC
    and  t3, t1, t2
    li   t0, VGA_FB
    add  t3, t3, t0          # word addr
    lw   t4, 0(t3)
    andi t5, t1, 3
    slli t5, t5, 3           # shift = (x%4)*8
    li   t6, 0xFF
    sll  t6, t6, t5          # mask = 0xFF << shift
    not  t6, t6              # ~mask
    and  t4, t4, t6
    andi a2, a2, 0xFF
    sll  a2, a2, t5
    or   t4, t4, a2
    sw   t4, 0(t3)
    ret

# ---- vga_w4(a0=adresse mot 32 bits, a1=valeur) — pose 4 octets d'un coup, SANS read ----
#  Sert pour les polices (2 mots = 8 px) et les traits horizontaux alignés 4 px.
vga_w4:
    sw   a1, 0(a0)
    ret

# ---- la_num_char(a0=x px, a1=y px, a2=index font_lut 0..15, a3=color) — 8x8 px ----
#  Ne touche PAS au fond (contrairement à vga_putchar) : pour étiquettes sur bande blanche.
#  Clobber t0-t6, utilise/sauvegarde s0-s2.
la_num_char:
    addi sp, sp, -32
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    sw   s1, 8(sp)
    sw   s2, 12(sp)
    mv   s0, a0              # x px
    mv   s1, a1              # y px
    la   t0, font_lut
    slli t1, a2, 2
    add  t0, t0, t1
    lw   s2, 0(t0)           # glyph ptr
    li   t3, 0               # dy
la_nc_row:
    li   t4, 8
    bgeu t3, t4, la_nc_done
    add  t5, s2, t3
    lbu  t5, 0(t5)           # bits de la ligne
    li   t4, 0               # dx
la_nc_col:
    li   t6, 8
    bgeu t4, t6, la_nc_nrow
    li   t6, 7
    sub  t6, t6, t4
    srl  t6, t5, t6
    andi t6, t6, 1
    beqz t6, la_nc_skip
    add  a0, s0, t4          # x px
    add  a1, s1, t3          # y px
    mv   a2, a3
    sw   t3, 16(sp)
    sw   t4, 20(sp)
    sw   t5, 24(sp)
    call vga_plot
    lw   t3, 16(sp)
    lw   t4, 20(sp)
    lw   t5, 24(sp)
la_nc_skip:
    addi t4, t4, 1
    j    la_nc_col
la_nc_nrow:
    addi t3, t3, 1
    j    la_nc_row
la_nc_done:
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    lw   s2, 12(sp)
    addi sp, sp, 32
    ret

# ---- vga_putchar(a0=col, a1=line, a2=ascii, a3=color8) — 8x8 pixels, RAPIDE ----
#  2 écritures 32 bits par ligne de glyphe (8 px = 2 mots), sans read préalable.
#  Utilise s0-s3, sauvegarde sur stack.
vga_putchar:
    addi sp, sp, -32
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    sw   s1, 8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    mv   s0, a0              # col
    mv   s1, a1              # line
    mv   s2, a3              # color
    # ascii → index font_lut
    li   t0, '='
    beq  a2, t0, vga_c_eq
    li   t0, '0'
    bltu a2, t0, vga_c_sp
    li   t0, '9'
    ble  a2, t0, vga_c_num
    li   t0, 'A'
    bltu a2, t0, vga_c_sp
    li   t0, 'F'
    ble  a2, t0, vga_c_hex
    li   t0, 'a'
    bltu a2, t0, vga_c_upper    # 'G'..'Z' → majuscules dédiées
    li   t0, 'f'
    ble  a2, t0, vga_c_hexl
    li   t0, 't'
    beq  a2, t0, vga_c_t
    li   t0, 'a'
    beq  a2, t0, vga_c_a
    li   t0, 'r'
    beq  a2, t0, vga_c_r
    li   t0, 'i'
    beq  a2, t0, vga_c_i
    li   t0, 'n'
    beq  a2, t0, vga_c_n
    li   t0, 'g'
    beq  a2, t0, vga_c_g
    li   t0, 'p'
    beq  a2, t0, vga_c_p
    j    vga_c_sp
vga_c_upper:
    li   t0, 'S'
    beq  a2, t0, vga_c_S
    li   t0, 'T'
    beq  a2, t0, vga_c_T
    li   t0, 'P'
    beq  a2, t0, vga_c_P
    li   t0, 'V'
    beq  a2, t0, vga_c_V
    li   t0, 'K'
    beq  a2, t0, vga_c_K
    li   t0, 'L'
    beq  a2, t0, vga_c_L
    li   t0, '='
    beq  a2, t0, vga_c_eq
    j    vga_c_sp
vga_c_num:  li t0,'0'; sub a2,a2,t0; j vga_c_lut
vga_c_hex:  li t0,'A'; sub a2,a2,t0; addi a2,a2,10; j vga_c_lut
vga_c_hexl: li t0,'a'; sub a2,a2,t0; addi a2,a2,10; j vga_c_lut
vga_c_sp:   li a2, 16; j vga_c_lut
vga_c_S:    li a2, 17; j vga_c_lut
vga_c_t:    li a2, 18; j vga_c_lut
vga_c_a:    li a2, 19; j vga_c_lut
vga_c_r:    li a2, 20; j vga_c_lut
vga_c_i:    li a2, 21; j vga_c_lut
vga_c_n:    li a2, 22; j vga_c_lut
vga_c_g:    li a2, 23; j vga_c_lut
vga_c_eq:   li a2, 24; j vga_c_lut
vga_c_T:    li a2, 25; j vga_c_lut
vga_c_P:    li a2, 26; j vga_c_lut
vga_c_V:    li a2, 27; j vga_c_lut
vga_c_K:    li a2, 28; j vga_c_lut
vga_c_p:    li a2, 29; j vga_c_lut
vga_c_L:    li a2, 30; j vga_c_lut
vga_c_lut:
    # Rendu rapide 8 bpp : pour chaque ligne du glyphe (8 px = 8 octets),
    # 2 écritures 32 bits sans read : w = mask4_lut[nibble] & fgword (bg=0).
    # col*8 est multiple de 8 -> word addr alignée : base = VGA_FB/4 + line*1280 + col*2.
    la   t0, font_lut
    slli t1, a2, 2
    add  t0, t0, t1
    lw   s3, 0(t0)           # s3 = glyph ptr
    andi s2, s2, 0xFF        # s2 = fg
    slli t0, s2, 8
    or   s2, s2, t0
    slli t0, s2, 16
    or   s2, s2, t0          # s2 = fgword {fg,fg,fg,fg}
    li   t0, 0x14000000      # VGA_FB >> 2
    li   t1, 1280
    mul  t1, s1, t1          # line*1280
    slli s0, s0, 1           # col*2
    add  s0, s0, t1
    add  s0, s0, t0          # s0 = word addr de base
    li   t2, 0               # row
vga_c8_row:
    li   t0, 8
    bgeu t2, t0, vga_c8_done
    lbu  t1, 0(s3)           # bits = glyph[row]
    addi s3, s3, 1
    srli t3, t1, 4           # nibble haut = pixels x..x+3
    andi t4, t1, 15          # nibble bas  = pixels x+4..x+7
    la   t0, mask4_lut
    slli t3, t3, 2
    add  t0, t0, t3
    lw   t5, 0(t0)
    and  t5, t5, s2          # w0 = mask & fgword
    sw   t5, 0(s0)           # 1er mot 32 bits (4 octets, sans read)
    la   t0, mask4_lut
    slli t4, t4, 2
    add  t0, t0, t4
    lw   t5, 0(t0)
    and  t5, t5, s2          # w1
    sw   t5, 4(s0)           # 2e mot 32 bits
    addi s0, s0, 160         # ligne suivante : +640 octets = +160 mots
    addi t2, t2, 1
    j    vga_c8_row
vga_c8_done:
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    addi sp, sp, 32
    ret

# ---- vga_puthex8(a0=col, a1=line, a2=value, a3=color) — 8 chiffres hex ----
vga_puthex8:
    addi sp, sp, -32
    sw   ra, 0(sp)
    sw   s0, 4(sp)           # col courant
    sw   s1, 8(sp)           # value
    sw   s2, 12(sp)          # line
    sw   s3, 16(sp)          # color
    mv   s0, a0
    mv   s1, a2
    mv   s2, a1
    mv   s3, a3
    li   t0, 8               # digit counter
vga_ph_loop:
    addi t1, t0, -1
    slli t1, t1, 2           # shift = (t0-1)*4
    srl  a2, s1, t1
    andi a2, a2, 0xF
    li   t3, 10
    blt  a2, t3, vga_ph_dig
    addi a2, a2, 55          # 'A'-10
    j    vga_ph_put
vga_ph_dig:
    addi a2, a2, 48          # '0'
vga_ph_put:
    mv   a0, s0              # col
    mv   a1, s2              # line
    mv   a3, s3              # color
    call vga_putchar
    addi s0, s0, 1           # col suivante
    addi t0, t0, -1
    bnez t0, vga_ph_loop
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    addi sp, sp, 32
    ret

# ---- vga_puts(a0=col, a1=line, a2=str_ptr, a3=color) — affiche une chaîne ----
vga_puts:
    addi sp, sp, -24
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    sw   s1, 8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    mv   s0, a0              # col
    mv   s1, a1              # line
    mv   s2, a2              # str ptr
    mv   s3, a3              # color
vga_ps_loop:
    lbu  a2, 0(s2)
    beqz a2, vga_ps_done
    mv   a0, s0
    mv   a1, s1
    mv   a3, s3
    call vga_putchar
    addi s0, s0, 1
    addi s2, s2, 1
    j    vga_ps_loop
vga_ps_done:
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    addi sp, sp, 24
    ret

# ---- vga_clear_screen(a0=color8) — remplit tout le frame buffer 8 bpp (76800 mots 32 bits) ----
vga_clear_screen:
    li   t0, VGA_FB
    li   t1, 76800           # 640*480/4 mots 32 bits (4 pixels 8 bpp par mot)
    andi a0, a0, 0xFF
    slli t3, a0, 8
    or   a0, a0, t3          # {c,c} en [15:0]
    slli t3, a0, 16
    or   t3, a0, t3          # {c,c,c,c} = 4 pixels identiques
vga_cls_loop:
    beqz t1, vga_cls_done
    sw   t3, 0(t0)
    addi t0, t0, 4
    addi t1, t1, -1
    j    vga_cls_loop
vga_cls_done:
    ret

# ---- vga_clear_line(a0=line, a1=color) — efface une ligne de texte (80 chars) ----
vga_clear_line:
    addi sp, sp, -16
    sw   ra, 0(sp)
    sw   s0, 4(sp)
    sw   s1, 8(sp)
    mv   s0, a0              # line
    mv   s1, a1              # color
    li   t0, 0               # col
vga_cl_loop:
    li   a2, ' '
    mv   a0, t0
    mv   a1, s0
    mv   a3, s1
    call vga_putchar
    addi t0, t0, 1
    li   t1, 80
    blt  t0, t1, vga_cl_loop
    lw   ra, 0(sp)
    lw   s0, 4(sp)
    lw   s1, 8(sp)
    addi sp, sp, 16
    ret
