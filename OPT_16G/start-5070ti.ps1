# Mistral 5 Nano on RTX 5070 Ti 16GB + 96GB DDR5 + Ryzen 7 9700X
# Branch: opt/10-main-dualbus-16g (Windows PowerShell 5.1+ / PowerShell 7+)
[CmdletBinding()]
param(
    [string]$Model = ".\models\Mistral-5-Nano-Preview-MXFP4.basalt",
    [string]$Bin = ".\bin\basalt.exe",
    [int]$MaxContext = 409600,
    [int]$Spec = 4,
    [string]$KV = "fp8",
    [string]$KVPool = "on",
    [string]$KvResident = "",
    [int]$MaxRunning = 1,
    [int]$VramReserveMib = 512,
    [int]$RamReserveMib = 8192,
    [int]$CheckpointPoolMib = 1024,
    [int]$PoolWorkers = 0,
    [int]$Port = 8080
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$engineArgs = @(
    $Model,
    "--gpu", "0",
    "--max-context", "$MaxContext",
    "--kv", $KV,
    "--kv-pool", $KVPool,
    "--spec", "$Spec",
    "--max-running", "$MaxRunning",
    "--vram-reserve-mib", "$VramReserveMib",
    "--ram-reserve-mib", "$RamReserveMib",
    "--checkpoint-pool-mib", "$CheckpointPoolMib",
    "--port", "$Port"
)
if ($KvResident -ne "") {
    $engineArgs += @("--kv-resident", $KvResident)
}
if ($PoolWorkers -gt 0) {
    $engineArgs += @("--pool-workers", "$PoolWorkers")
}

if (-not (Test-Path $Bin)) {
    Write-Error "找不到 $Bin，请先编译（见 OPT_16G/README.md）或运行 .\bin\basalt.exe doctor 检查依赖。"
    exit 1
}

Write-Host "=== Starting $Model on branch opt/10-main-dualbus-16g ===" -ForegroundColor Cyan
& $Bin serve @engineArgs
exit $LASTEXITCODE
