# ============================================================================
#  test_minimal.S — Test minimal : affiche 1 sur HEX0, boucle infinie
#  Compile avec le meme linker.ld que le bootloader
# ============================================================================
    .section .text.boot
    .global _start
_start:
    li   sp, 0x00007FF0
    li   a0, 1
    call hex_show
    li   a0, 2
    call hex_show
3:  j    3b

    .section .text
hex_show:
    li   t0, 0x20000000
    sw   a0, 0(t0)
    ret
