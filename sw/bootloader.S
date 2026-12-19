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

    # ---- SW[2]=1 ou KEY[1] enfoncée → auto-test caméra (bypass SD/UART/Flash) ----
    li   t0, 0x20000010        # REG_SW
    lw   t1, 0(t0)
    andi t1, t1, 4             # bit2 = SW[2]
    bnez t1, autotest_camera   # SW[2]=1 → auto-test
    li   t0, 0x2000000C        # REG_KEY
    lw   t1, 0(t0)
    andi t1, t1, 2             # bit1 = KEY[1] (actif bas)
    beqz t1, autotest_camera   # KEY[1] enfoncée (bit=0) → auto-test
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

# ============================================================================
#  autotest_camera — Auto-test caméra (déclenché par KEY[1] enfoncé au boot)
#  Boucle: capture image → compte pixels gris > 128 → affiche HEX0-3
#  jusqu'à relâchement de KEY[1]. Papier noir/blanc devant caméra = test rapide.
# ============================================================================
.equ CAM_ENG_BASE,   0x20000720
.equ CAM_ENG_CTRL,   0x20000720
.equ CAM_ENG_STATUS, 0x20000724
.equ CAM_ENG_WIDTH,  0x20000728
.equ CAM_ENG_HEIGHT, 0x2000072C
.equ CAM_ENG_BUF0,   0x20000730
.equ CAM_ENG_BUF1,   0x20000734
.equ CAM_ENG_TIMER,  0x20000738
.equ CAM_ENG_FCNT,   0x2000073C
.equ REG_KEY,        0x2000000C
.equ CAM_W,          640
.equ CAM_H,          480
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
    # Configurer width/height du d5m_controller aussi
    li   t0, 0x20000708       # REG_CAM_WIDTH
    li   t1, CAM_W
    sw   t1, 0(t0)
    li   t0, 0x2000070C       # REG_CAM_HEIGHT
    li   t1, CAM_H
    sw   t1, 0(t0)

    # ---- Init moteur caméra ----
    li   t0, CAM_ENG_WIDTH
    li   t1, CAM_W
    sw   t1, 0(t0)
    li   t0, CAM_ENG_HEIGHT
    li   t1, CAM_H
    sw   t1, 0(t0)
    li   t0, CAM_ENG_BUF0
    li   t1, SDRAM_BASE
    sw   t1, 0(t0)
    # BUF1 = SDRAM_BASE + W*H*2
    li   t0, CAM_ENG_BUF1
    li   t1, CAM_W
    li   t2, CAM_H
    mul  t1, t1, t2
    slli t1, t1, 1            # *2 octets
    li   t2, SDRAM_BASE
    add  t1, t1, t2
    sw   t1, 0(t0)
    li   t0, CAM_ENG_TIMER
    sw   zero, 0(t0)
    # CTRL = start | single (bit0 | bit4 = 0x11)
    li   t0, CAM_ENG_CTRL
    li   t1, 0x11
    sw   t1, 0(t0)

    # Attendre que la caméra produise des trames (init OV5640 ~10ms après reset)
    call delay_1s

    # Debug: afficher line_cnt (HEX4-5) + frame_cnt d5m (HEX6-7) — si >0, la caméra envoie des signaux
    li   t0, 0x2000071C       # REG_CAM_FRAME_CNT (d5m_controller)
    lw   t1, 0(t0)
    slli t1, t1, 16           # frame_cnt dans HEX6-7
    li   t0, 0x20000718       # REG_CAM_LINE_CNT
    lw   t2, 0(t0)
    slli t2, t2, 16; srli t2, t2, 16   # 16 bits
    or   t1, t1, t2
    li   t0, HEX_BASE
    sw   t1, 0(t0)
    call delay_1s
    # relire pour voir si ça bouge
    li   t0, 0x2000071C
    lw   t1, 0(t0)
    slli t1, t1, 16
    li   t0, 0x20000718
    lw   t2, 0(t0)
    slli t2, t2, 16; srli t2, t2, 16
    or   t1, t1, t2
    li   t0, HEX_BASE
    sw   t1, 0(t0)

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

    # ---- Déclencher capture : d'abord désarme (0x10), puis arme+trigger (0x13) ----
    li   t0, CAM_ENG_CTRL
    li   t1, 0x10             # single, start=0 → désarme
    sw   t1, 0(t0)
    li   t1, 0x13             # start|single|sw_trig → arme + déclenche
    sw   t1, 0(t0)

    # ---- Attendre frame_done (STATUS bit2=done, sticky) ----
    li   t0, CAM_ENG_STATUS
    li   t3, 4000000          # timeout ~1s
autotest_wait:
    beqz t3, autotest_count_pixels   # timeout → compter quand même
    lw   t1, 0(t0)
    andi t2, t1, 4            # bit2 = done (sticky)
    addi t3, t3, -1
    beqz t2, autotest_wait    # pas encore done → attendre
    # done vu → compter

autotest_count_pixels:

    # ---- Compter pixels gris > 128 dans BUF0 (1 pixel par mot 32 bits, bits[15:0]) ----
    li   t0, SDRAM_BASE       # adresse buffer
    li   t1, CAM_W
    li   t2, CAM_H
    mul  t1, t1, t2           # total pixels = total mots
    li   t3, 0                # compteur bruit
autotest_count:
    beqz t1, autotest_disp
    lw   t4, 0(t0)            # mot 32 bits = 1 pixel RGB565 en [15:0]
    slli a0, t4, 16; srli a0, a0, 16   # extraire 16 bits bas
    call rgb565_gray
    li   t5, NOISE_THR
    bgtu a0, t5, autotest_noise
    j    autotest_next
autotest_noise:
    addi t3, t3, 1
autotest_next:
    addi t0, t0, 4
    addi t1, t1, -1
    j    autotest_count

autotest_disp:
    # HEX0-3 = compteur pixels bruyants, HEX4-7 = frame counter
    li   t0, CAM_ENG_FCNT
    lw   t5, 0(t0)            # frame_cnt
    slli t5, t5, 16           # dans HEX4-7
    slli t3, t3, 16; srli t3, t3, 16   # compteur 16 bits dans HEX0-3
    or   t3, t3, t5
    li   t0, HEX_BASE
    sw   t3, 0(t0)

    # ---- Copier le buffer SDRAM → SRAM (frame buffer VGA) ----
    # SDRAM: 1 pixel RGB565 par mot 32 bits (bits[15:0])
    # SRAM VGA: 2 pixels RGB565 par mot 32 bits (frame buffer 16 bits/mot)
    # → lit 2 mots SDRAM, écrit 1 mot SRAM = {pix1, pix0}
    li   t0, SDRAM_BASE       # src SDRAM (BUF0)
    li   t1, 0x50000000       # dst SRAM (VGA frame buffer)
    li   t2, CAM_W
    li   t3, CAM_H
    mul  t2, t2, t3
    srli t2, t2, 1            # nombre de mots SRAM (2 pixels par mot)
autotest_copy:
    beqz t2, autotest_loop
    lw   t3, 0(t0)            # pixel 0 (bits[15:0])
    slli t3, t3, 16; srli t3, t3, 16
    lw   t4, 4(t0)            # pixel 1 (bits[15:0])
    slli t4, t4, 16; srli t4, t4, 16
    slli t4, t4, 16           # pixel 1 dans [31:16]
    or   t3, t3, t4           # {pix1, pix0}
    sw   t3, 0(t1)
    addi t0, t0, 8            # 2 mots SDRAM lus
    addi t1, t1, 4            # 1 mot SRAM écrit
    addi t2, t2, -1
    j    autotest_copy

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
