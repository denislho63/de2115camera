/* ============================================================================
 *  linker.ld — Script de linkage pour le bootloader DE2-115 RISC-V
 *  Code en BRAM 32 Ko @ 0x0000_0000, données en BRAM/SDRAM
 * ==========================================================================*/
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    BRAM (rwx) : ORIGIN = 0x00000000, LENGTH = 32K
    SDRAM (rwx) : ORIGIN = 0x10000000, LENGTH = 16M
}

SECTIONS
{
    .text : {
        *(.text.boot)
        *(.text*)
    } > BRAM

    .rodata : {
        *(.rodata*)
        *(.srodata*)
    } > BRAM

    .data : {
        __global_pointer$ = . + 0x800;
        *(.data*)
        *(.sdata*)
    } > BRAM

    .bss : {
        *(.bss*)
        *(.sbss*)
        *(COMMON)
    } > BRAM

    . = ALIGN(4);
    _stack_top = ORIGIN(BRAM) + LENGTH(BRAM) - 16;  /* 0x00007FF0 — stack en BRAM */
    _end = .;
}
