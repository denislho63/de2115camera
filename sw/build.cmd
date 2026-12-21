@echo off
REM ============================================================================
REM  build.cmd — Compilation du bootloader RISC-V (C) pour DE2-115
REM  Usage : build.cmd  (depuis cmd.exe Windows, aucune dependance Git Bash)
REM  Sources : startup.S + bootloader.c + autotest.c + hal\font8x8.c + hal\dma.c  ->  firmware.elf, firmware.bin, ..\hw\boot_b0..3.hex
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

echo [1/4] Compilation bootloader C (startup.S + bootloader.c + autotest.c + hal\font8x8.c + hal\dma.c) ...
riscv-none-elf-gcc -march=rv32im -mabi=ilp32 -Os -g -nostdlib -ffunction-sections -fdata-sections -Wl,--gc-sections -T linker.ld startup.S bootloader.c autotest.c hal\font8x8.c hal\dma.c -o firmware.elf
if errorlevel 1 ( echo ERREUR compilation ! & exit /b 1 )

echo [2/4] Generation firmware.bin ...
riscv-none-elf-objcopy -O binary firmware.elf firmware.bin
if errorlevel 1 ( echo ERREUR objcopy ! & exit /b 1 )

for %%F in (firmware.bin) do set BINSIZE=%%~zF
echo       firmware.bin = %BINSIZE% octets

echo [3/4] Conversion en boot_b0..3.hex (8192 mots x 4 bancs) ...
powershell -ExecutionPolicy Bypass -File "%SRCDIR%bin2hex.ps1" -BinFile "firmware.bin" -HwDir "%HWDIR%"

echo [4/4] Desassemblage des premieres instructions ...
riscv-none-elf-objdump -d firmware.elf > "%TEMP%\disasm.txt"
findstr /N "<_start>:" "%TEMP%\disasm.txt"
powershell -Command "Get-Content '%TEMP%\disasm.txt' | Select-Object -Skip 5 -First 10"

echo ============================================
echo  OK ! Fichiers generes :
echo    sw\firmware.elf   (debug GDB)
echo    sw\firmware.bin   (%BINSIZE% octets)
echo    hw\boot_b0..3.hex (BRAM 32k initialisee)
echo  Recompiler Quartus pour mettre a jour le .sof
echo ============================================
