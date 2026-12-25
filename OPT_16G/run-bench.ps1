# Benchmark helper for branch opt/4-longctx-kvhost (Windows PowerShell)
# 用法：
#   .\OPT_16G\run-bench.ps1 -Mode std       # 只跑 59,375 上下文标准可比测试
#   .\OPT_16G\run-bench.ps1 -Mode ctx400k   # 只跑 409,600 上下文测试
#   .\OPT_16G\run-bench.ps1 -Mode all       # 两者都跑（默认）
#   .\OPT_16G\run-bench.ps1 -Mode deep      # 测 262,144 token 长 prompt prefill
[CmdletBinding()]
param(
    [string]$Model = ".\models\Mistral-5-Nano-Preview-MXFP4.basalt",
    [string]$Bench = ".\bin\basalt-bench.exe",
    [ValidateSet("std", "ctx400k", "deep", "all")]
    [string]$Mode = "all",
    [int]$PoolWorkers = 0,
    [int]$VramReserveMib = 512,
    [string]$KV_RESIDENT = "host"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outDir = ".\bench-results\opt4_$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$extra = @()
if ($PoolWorkers -gt 0) { $extra += @("--pool-workers", "$PoolWorkers") }
if ($KV_RESIDENT -eq "host") {{ $extra += @("--kv-resident", "host") }}

function Invoke-BenchRun {
    param([string]$Tag, [string[]]$RunArgs)
    $log = Join-Path $outDir "$Tag.log"
    Write-Host "=== Running $Tag ===" -ForegroundColor Cyan
    & $Bench --engine .\bin\basalt.exe --model $Model @RunArgs 2>&1 | Tee-Object -FilePath $log
}

$common = @("--gpu", "0", "--kv", "int8", "--vram-reserve-mib", "$VramReserveMib", "--checkpoint-pool-mib", "1024", "--kv-pool", "on") + $extra

if ($Mode -eq "std" -or $Mode -eq "all") {
    Invoke-BenchRun "std_ctx59375" (@("--seed", "1", "-r", "3", "-p", "16384,65536", "-t", "conv,struct,prose", "--", "--max-context", "59375") + $common)
}
if ($Mode -eq "ctx400k" -or $Mode -eq "all") {
    Invoke-BenchRun "ctx400k" (@("--seed", "1", "-r", "3", "-p", "1024,16384,65536", "-t", "conv,struct,prose", "--", "--max-context", "409600") + $common)
}
if ($Mode -eq "deep") {
    Invoke-BenchRun "deep_pp256k" (@("--seed", "1", "-r", "1", "-p", "262144", "-t", "conv", "--", "--max-context", "409600") + $common)
}

Write-Host "完成，日志在 $outDir。请把结果填入 OPT_16G/BENCHMARKS.md。" -ForegroundColor Green
