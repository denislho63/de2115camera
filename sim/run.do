vlib work
vlog -timescale 1ns/1ps tb_vga.v ../hw/sram/sram_interface.v ../hw/vga/vga_controller.v
vsim -t ps work.tb_vga
run -all
quit
