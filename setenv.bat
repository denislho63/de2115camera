set PATH=C:\intelFPGA_lite\20.1\quartus\bin64;;c:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin;c:\WinPython\WPy64-31241\python-3.12.4.amd64;%PATH%
echo cd hw
echo quartus_map --read_settings_files=on --write_settings_files=off DE2115camera -c DE2115camera
echo cd sw
echo riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -O2 -nostdlib -T linker.ld bootloader.S -o firmware.elf
echo riscv-none-elf-objcopy -O binary firmware.elf firmware.bin


vibe --trust

