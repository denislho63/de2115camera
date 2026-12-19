    .section .text.boot
    .global _start
_start:
    li   sp, 0x00007FF0
    lui  t0, 0x20000
    li   t1, 4
    sw   t1, 0(t0)
3:  j    3b
