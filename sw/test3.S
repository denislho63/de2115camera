# Test ultra-minimal compile : juste sw 3 sur HEX
    .section .text.boot
    .global _start
_start:
    lui t0, 0x20000
    li  t1, 3
    sw  t1, 0(t0)
3:  j   3b
