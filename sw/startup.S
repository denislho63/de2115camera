# ============================================================================
#  startup.S — Entrée minimale du bootloader (BRAM 32 Ko @ 0x0)
#  - pose la stack en haut de la BRAM (0x7FF0)
#  - initialise gp
#  - appelle boot_main() (bootloader.c)
# ============================================================================
    .section .text.boot
    .global _start
_start:
    li   sp, 0x00007FF0
    .option push
    .option norelax
    la   gp, __global_pointer$
    .option pop
    call boot_main
3:  j    3b
