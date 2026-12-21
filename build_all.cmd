@echo off
REM ============================================================================
REM  build_all.cmd - Build complet du projet DE2-115 RISC-V
REM                  (firmware PicoRV32 + compilation Quartus + prog carte)
REM
REM  Usage (depuis cmd.exe, n'importe quel repertoire) :
REM    build_all.cmd            -> compile firmware + .sof, NE PROGRAMME PAS
REM    build_all.cmd PROG=1     -> compile + programme la carte (JTAG)
REM    build_all.cmd PROG=0     -> compile seul (explicite)
REM    build_all.cmd /?         -> cette aide
REM
REM  Deroulement :
REM    [1/3] sw\build.cmd        : firmware RISC-V -> hw\boot_b0..3.hex
REM    [2/3] quartus_sh --flow compile DE2115camera  (map+fit+asm, ~2 min)
REM          + copie du .sof a la racine du projet
REM    [3/3] si PROG=1 : quartus_pgm -c "%CABLE%" -m JTAG -o "p;DE2115camera.sof"
REM
REM  Chemins surchargeables via variables d'environnement avant l'appel :
REM    QUARTUS_BIN, TOOLCHAIN, CABLE
REM ============================================================================
setlocal enabledelayedexpansion

REM ---- Chemins (overrides possibles via l'environnement) ----
if not defined QUARTUS_BIN set "QUARTUS_BIN=C:\intelFPGA_lite\20.1\quartus\bin64"
if not defined TOOLCHAIN  set "TOOLCHAIN=C:\de2-115\riscv-toolchain\xpack-riscv-none-elf-gcc-14.2.0-1\bin"
if not defined CABLE      set "CABLE=USB-Blaster"
set "ROOT=%~dp0"

REM ---- Parametre PROG (defaut : 0 = pas de programmation) ----
REM Note : cmd decoupe "PROG=1" en %1=PROG %2=1 car '=' est un separateur.
set "ARG1=%~1"
set "ARG2=%~2"
if /I "%ARG1%"=="/?" goto usage
if /I "%ARG1%"=="-h" goto usage
if /I "%ARG1%"=="HELP" goto usage
set "PROG=0"
if /I "%ARG1%"=="PROG" (
  if /I "%ARG2%"=="1"  set "PROG=1"
  if /I "%ARG2%"=="ON" set "PROG=1"
) else (
  if /I "%ARG1%"=="1"  set "PROG=1"
  if /I "%ARG1%"=="ON" set "PROG=1"
)

echo ============================================
echo  build_all.cmd   PROG=%PROG%
echo  racine   : %ROOT%
echo  Quartus  : %QUARTUS_BIN%
echo  RISC-V   : %TOOLCHAIN%
echo  Cable    : %CABLE%
echo ============================================

REM ---- Verifications preliminaires ----
if not exist "%QUARTUS_BIN%\quartus_sh.exe" (
  echo ERREUR : quartus_sh.exe introuvable dans "%QUARTUS_BIN%"
  echo         [definir la variable d'environnement QUARTUS_BIN ou editar ce script]
  exit /b 1
)
if not exist "%TOOLCHAIN%\riscv-none-elf-gcc.exe" (
  echo ERREUR : riscv-none-elf-gcc.exe introuvable dans "%TOOLCHAIN%"
  echo         [definir TOOLCHAIN ou editar ce script]
  exit /b 1
)
set "PATH=%QUARTUS_BIN%;%TOOLCHAIN%;%PATH%"

REM ---- Etape 1 : firmware RISC-V -> hw\boot_b0..3.hex ----
echo.
echo [1/3] Firmware RISC-V (sw\build.cmd) ...
call "%ROOT%sw\build.cmd"
if errorlevel 1 (
  echo ERREUR : echec du build firmware
  exit /b 1
)

REM ---- Etape 2 : compilation Quartus (map + fit + asm) ----
echo.
echo [2/3] Compilation Quartus DE2115camera (map + fit + asm, ~2 min) ...
cd /d "%ROOT%hw"
quartus_sh --flow compile DE2115camera
if errorlevel 1 (
  echo ERREUR : echec de la compilation Quartus
  exit /b 1
)
if not exist "DE2115camera.sof" (
  echo ERREUR : DE2115camera.sof non genere
  exit /b 1
)
copy /y "DE2115camera.sof" "%ROOT%DE2115camera.sof" >nul
for %%F in ("DE2115camera.sof") do echo       .sof = %%~zF octets, modifie le %%~tF

REM ---- Etape 3 : programmation de la carte si PROG=1 ----
if "%PROG%"=="1" (
  echo.
  echo [3/3] Programmation de la carte - cable %CABLE%, JTAG ...
  quartus_pgm -c "%CABLE%" -m JTAG -o "p;DE2115camera.sof"
  if errorlevel 1 (
    echo ERREUR : echec de la programmation
    exit /b 1
  )
  echo.
  echo ============================================
  echo  TERMINE - carte programmee - PROG=1
  echo  .sof : hw\DE2115camera.sof
  echo ============================================
) else (
  echo.
  echo [3/3] Programmation DESACTIVEE - PROG=0
  echo       Pour programmer ensuite : build_all.cmd PROG=1
  echo ============================================
  echo  TERMINE - .sof pret : hw\DE2115camera.sof
  echo ============================================
)
exit /b 0

:usage
echo.
echo Usage : build_all.cmd [PROG=0^|PROG=1]
echo   PROG=0 (defaut) : compile le firmware RISC-V + le .sof Quartus,
echo                     sans programmer la carte
echo   PROG=1          : idem + programme la carte (JTAG, cable %CABLE%)
echo   Variables d'env optionnelles : QUARTUS_BIN TOOLCHAIN CABLE
echo.
exit /b 0
