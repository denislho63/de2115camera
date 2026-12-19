    .section .text.boot
    .global _start
_start:
    li   sp, 0x00007FF0
    li   a0, 5
    call hex_show
    li   a0, 6
    call hex_show
3:  j    3b
    .section .text
hex_show:
    lui t0, 0x20000
    sw  a0, 0(t0)
    ret
