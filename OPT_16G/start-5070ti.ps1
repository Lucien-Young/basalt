# Mistral 5 Nano on RTX 5070 Ti 16GB + 96GB RAM + Ryzen 7 9700X
# Branch: opt/4-longctx-kvhost (Windows PowerShell 5.1+ / PowerShell 7+)
# 用法（在仓库根目录运行）：
#   powershell -ExecutionPolicy Bypass -File .\OPT_16G\start-5070ti.ps1
#   .\OPT_16G\start-5070ti.ps1 -Model "你的模型路径.basalt" -PoolWorkers 10
[CmdletBinding()]
param(
    [string]$Model = ".\models\Mistral-5-Nano-Preview-MXFP4.basalt",
    [string]$Bin = ".\bin\basalt.exe",
    [int]$MaxContext = 409600,
    [int]$Spec = 4,
    [string]$KV = "fp8",
    [string]$KVPool = "on",
    [int]$MaxRunning = 1,
    [int]$VramReserveMib = 512,
    [int]$RamReserveMib = 8192,
    [int]$CheckpointPoolMib = 1024,
    [int]$PoolWorkers = 0,
    [int]$Port = 8080,
    [string]$KV_RESIDENT = "host"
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
if ($PoolWorkers -gt 0) {
    $engineArgs += @("--pool-workers", "$PoolWorkers")
}

if ($KV_RESIDENT -eq "host") {
    $engineArgs += @("--kv-resident", "host")
}
# 可选进阶开关（默认关闭，需要时取消注释）：
# $engineArgs += @("--late-edit-checkpoint")
# $engineArgs += @("--vision", "dynamic")
# 故意不加 --expert-cache 数字 / --resident-budget-gib / --mmap-experts / --reproducible（原因见 README）。

if (-not (Test-Path $Bin)) {
    Write-Error "找不到 $Bin，请先编译（见 OPT_16G/README.md）或运行 .\bin\basalt.exe doctor 检查依赖。"
    exit 1
}

Write-Host "=== Starting $Model on branch opt/4-longctx-kvhost ===" -ForegroundColor Cyan
Write-Host "=== 启动后请检查日志：expert homes 的 file 必须为 0；以及是否有 layers not pinned 警告 ===" -ForegroundColor Yellow
& $Bin serve @engineArgs
exit $LASTEXITCODE
