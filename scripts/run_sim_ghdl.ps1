# ---------------------------------------------------------------------------
# Compile and run the VHDL image filter testbenches with GHDL (free simulator).
# Usage (from anywhere):
#   powershell -ExecutionPolicy Bypass -File scripts\run_sim_ghdl.ps1
# ---------------------------------------------------------------------------

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root      = Split-Path -Parent $scriptDir
$simDir    = Join-Path $root "sim"
$resDir    = Join-Path $root "results"

New-Item -ItemType Directory -Force -Path $simDir | Out-Null
New-Item -ItemType Directory -Force -Path $resDir | Out-Null

# Locate GHDL: PATH first, then the winget package location.
$ghdlCmd = Get-Command ghdl -ErrorAction SilentlyContinue
if ($ghdlCmd) {
    $ghdl = $ghdlCmd.Source
} else {
    $wingetGhdl = Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" `
        -Recurse -Filter "ghdl.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($wingetGhdl) {
        $ghdl = $wingetGhdl.FullName
    } else {
        throw "GHDL was not found. Install it (e.g. 'winget install ghdl.ghdl.ucrt64.mcode') or add it to PATH."
    }
}

Write-Host "GHDL: $ghdl"
Write-Host "Repository root: $root"

Push-Location $simDir
try {
    if (Test-Path "ghdlwork") { Remove-Item -Recurse -Force "ghdlwork" }
    New-Item -ItemType Directory -Force -Path "ghdlwork" | Out-Null

    $sources = @(
        "..\src\image_filter_pkg.vhd",
        "..\src\RAM_64Kx8.vhd",
        "..\src\ROM_64x9.vhd",
        "..\src\MAC.vhd",
        "..\src\Image_filter.vhd",
        "..\tb\tb_pkg.vhd",
        "..\tb\tb_Image_filter.vhd",
        "..\tb\tb_small.vhd",
        "..\tb\tb_qqvga.vhd",
        "..\tb\tb_features.vhd",
        "..\tb\tb_features_small.vhd",
        "..\tb\tb_features_qqvga.vhd"
    )

    Write-Host "Analyzing VHDL sources..."
    & $ghdl -a --std=08 --workdir=ghdlwork @sources
    if ($LASTEXITCODE -ne 0) { throw "GHDL analysis failed" }

    function Invoke-GhdlTest {
        param(
            [string]$Top,
            [string]$LogFile
        )
        Write-Host ""
        Write-Host "=== Running $Top ==="
        & $ghdl -e --std=08 --workdir=ghdlwork $Top
        if ($LASTEXITCODE -ne 0) { throw "GHDL elaboration failed for $Top" }

        $output = & $ghdl -r --std=08 --workdir=ghdlwork $Top 2>&1 | Out-String
        $exitCode = $LASTEXITCODE
        $output | Out-File -FilePath (Join-Path $resDir $LogFile) -Encoding utf8
        Write-Host $output
        if (($output -match "TEST PASSED") -and ($exitCode -eq 0)) {
            Write-Host "PASS: $Top"
            return $true
        } else {
            Write-Host "FAIL: $Top (exit code $exitCode, no passing marker)"
            return $false
        }
    }

    $smallPass = Invoke-GhdlTest -Top "tb_small" -LogFile "tb_small_log.txt"
    $qqvgaPass = Invoke-GhdlTest -Top "tb_qqvga" -LogFile "tb_qqvga_log.txt"
    $featureSmallPass = Invoke-GhdlTest -Top "tb_features_small" -LogFile "tb_features_small_log.txt"
    $featureQqvgaPass = Invoke-GhdlTest -Top "tb_features_qqvga" -LogFile "tb_features_qqvga_log.txt"

    Write-Host ""
    if ($smallPass -and $qqvgaPass -and $featureSmallPass -and $featureQqvgaPass) {
        Write-Host "ALL TESTS PASSED"
        exit 0
    } else {
        Write-Host "ONE OR MORE TESTS FAILED"
        exit 1
    }
}
finally {
    Pop-Location
}
