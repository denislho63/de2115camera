@echo off
REM ============================================================================
REM  build.cmd — Compilation du bootloader RISC-V pour DE2-115
REM  Usage : build.cmd
REM  Génère : firmware.elf, firmware.bin, et ../hw/boot_b0..3.hex
REM ============================================================================
setlocal enabledelayedexpansion

set "TOOLCHAIN=C:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin"
set "PATH=%TOOLCHAIN%;%PATH%"
set "SRCDIR=%~dp0"
set "HWDIR=%SRCDIR%..\hw"

echo ============================================
echo  Build bootloader RISC-V DE2-115
echo ============================================

cd /d "%SRCDIR%"

echo [1/4] Compilation bootloader.S ...
riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -O2 -g -nostdlib -T linker.ld bootloader.S -o firmware.elf
if errorlevel 1 ( echo ERREUR compilation ! & exit /b 1 )

echo [2/4] Génération firmware.bin ...
riscv-none-elf-objcopy -O binary firmware.elf firmware.bin
if errorlevel 1 ( echo ERREUR objcopy ! & exit /b 1 )

for %%F in (firmware.bin) do set BINSIZE=%%~zF
echo       firmware.bin = %BINSIZE% octets

echo [3/4] Conversion en boot_b0..3.hex (8192 mots x 4 bancs) ...
od -An -tx1 -v firmware.bin | tr -s " " "\n" | grep -v "^$" > "%TEMP%\bytes.txt"

awk "BEGIN { while ((getline line < \"%TEMP%\\bytes.txt\") > 0) b[n++] = strtonum(\"0x\" line); for (i=n; i<32768; i++) b[i]=0; for (bc=0; bc<4; bc++) { fn = \"%HWDIR%\\boot_b\" bc \".hex\"; for (m=0; m<8192; m++) { w = b[m*4] + b[m*4+1]*256 + b[m*4+2]*65536 + b[m*4+3]*16777216; printf \"%%02X\\n\", int(w/(256^bc))%%256 > fn; } close(fn); } }"

echo [4/4] Affichage des premiers mots ...
riscv-none-elf-objdump -d firmware.elf | findstr /N "<_start>" | head -1
riscv-none-elf-objdump -d firmware.elf | head -12

echo ============================================
echo  OK ! Fichiers generes :
echo    sw\firmware.elf   (debug GDB)
echo    sw\firmware.bin   (%BINSIZE% octets)
echo    hw\boot_b0..3.hex (BRAM 32k initialisee)
echo  Recompiler Quartus pour mettre a jour le .sof
echo ============================================
