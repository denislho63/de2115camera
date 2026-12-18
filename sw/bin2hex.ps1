# ============================================================================
#  bin2hex.ps1 — Convertit firmware.bin en boot_b0..3.hex (4 bancs 8 bits)
#  Usage : powershell -File bin2hex.ps1 <firmware.bin> <hwdir>
# ============================================================================
param(
    [string]$BinFile = "firmware.bin",
    [string]$HwDir = "..\hw"
)

$bin = [System.IO.File]::ReadAllBytes($BinFile)
Write-Host "  firmware.bin = $($bin.Length) octets"

for ($bc = 0; $bc -lt 4; $bc++) {
    $lines = New-Object System.Collections.Generic.List[string]
    for ($m = 0; $m -lt 8192; $m++) {
        $o0 = if ($m*4+0 -lt $bin.Length) { $bin[$m*4+0] } else { 0 }
        $o1 = if ($m*4+1 -lt $bin.Length) { $bin[$m*4+1] } else { 0 }
        $o2 = if ($m*4+2 -lt $bin.Length) { $bin[$m*4+2] } else { 0 }
        $o3 = if ($m*4+3 -lt $bin.Length) { $bin[$m*4+3] } else { 0 }
        $w = $o0 + $o1*256 + $o2*65536 + $o3*16777216
        $byte = [int]([math]::Floor($w / [math]::Pow(256, $bc)) % 256)
        $lines.Add(('{0:X2}' -f $byte))
    }
    $outFile = Join-Path $HwDir "boot_b$bc.hex"
    [System.IO.File]::WriteAllLines($outFile, $lines)
}
Write-Host "  boot_b0..3.hex generes (8192 lignes chacun) dans $HwDir"
