# ---------------------------------------------------------------------------
# Compile and run the VHDL image filter testbenches with ModelSim/QuestaSim.
# Usage (from anywhere):
#   powershell -ExecutionPolicy Bypass -File scripts\run_sim.ps1
# ---------------------------------------------------------------------------

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root      = Split-Path -Parent $scriptDir
$simDir    = Join-Path $root "sim"
$resDir    = Join-Path $root "results"

New-Item -ItemType Directory -Force -Path $simDir | Out-Null
New-Item -ItemType Directory -Force -Path $resDir | Out-Null

# Locate ModelSim / QuestaSim tools.
$vsimCmd = Get-Command vsim -ErrorAction SilentlyContinue
if ($vsimCmd) {
    $modelsim = Split-Path -Parent $vsimCmd.Source
} elseif (Test-Path "C:\modeltech64_2020.4\win64\vsim.exe") {
    $modelsim = "C:\modeltech64_2020.4\win64"
} else {
    throw "ModelSim/QuestaSim (vsim) was not found. Install it or add it to PATH."
}

$vlib = Join-Path $modelsim "vlib.exe"
$vcom = Join-Path $modelsim "vcom.exe"
$vsim = Join-Path $modelsim "vsim.exe"

Write-Host "ModelSim tools: $modelsim"
Write-Host "Repository root: $root"

Push-Location $simDir
try {
    # Fresh working library.
    if (Test-Path "work") { Remove-Item -Recurse -Force "work" }
    & $vlib work | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "vlib failed" }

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

    Write-Host "Compiling VHDL sources..."
    & $vcom -2008 @sources
    if ($LASTEXITCODE -ne 0) { throw "vcom compilation failed" }

    function Invoke-SimTest {
        param(
            [string]$Top,
            [string]$LogFile
        )
        Write-Host ""
        Write-Host "=== Running $Top ==="
        $output = & $vsim -c -do "run -all; quit -f" $Top 2>&1 | Out-String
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

    $smallPass = Invoke-SimTest -Top "work.tb_small"  -LogFile "tb_small_log.txt"
    $qqvgaPass = Invoke-SimTest -Top "work.tb_qqvga"  -LogFile "tb_qqvga_log.txt"
    $featureSmallPass = Invoke-SimTest -Top "work.tb_features_small"  -LogFile "tb_features_small_log.txt"
    $featureQqvgaPass = Invoke-SimTest -Top "work.tb_features_qqvga"  -LogFile "tb_features_qqvga_log.txt"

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
