# Benchmark helper for branch opt/10-main-dualbus-16g (Windows PowerShell)
[CmdletBinding()]
param(
    [string]$Model = ".\models\Mistral-5-Nano-Preview-MXFP4.basalt",
    [string]$Bench = ".\bin\basalt-bench.exe",
    [ValidateSet("std", "ctx400k", "hostkv", "deep", "all")]
    [string]$Mode = "all",
    [int]$PoolWorkers = 0,
    [int]$VramReserveMib = 512
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outDir = ".\bench-results\opt10_$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$extra = @()
if ($PoolWorkers -gt 0) { $extra += @("--pool-workers", "$PoolWorkers") }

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
if ($Mode -eq "hostkv") {
    $hk = @("--gpu", "0", "--kv", "fp8", "--kv-resident", "host", "--vram-reserve-mib", "$VramReserveMib", "--checkpoint-pool-mib", "1024", "--kv-pool", "on") + $extra
    Invoke-BenchRun "ctx400k_hostkv" (@("--seed", "1", "-r", "3", "-p", "1024,16384,65536", "-t", "conv,struct,prose", "--", "--max-context", "409600") + $hk)
}
if ($Mode -eq "deep") {
    Invoke-BenchRun "deep_pp256k" (@("--seed", "1", "-r", "1", "-p", "262144", "-t", "conv", "--", "--max-context", "409600") + $common)
}

Write-Host "完成，日志在 $outDir。" -ForegroundColor Green
