param(
    [string]$FlutterCommand = 'flutter'
)
$ErrorActionPreference = 'Stop'
$runnerOriginalPath = $env:PATH
$failures = [System.Collections.Generic.List[string]]::new()

function Invoke-Check {
    param([string]$Name, [string]$Directory, [scriptblock]$Action)
    Write-Host "`n[$Name]" -ForegroundColor Cyan
    Push-Location -LiteralPath $Directory
    try {
        & $Action
        if ($LASTEXITCODE -ne 0) { throw "Exit code: $LASTEXITCODE" }
        Write-Host "PASS: $Name" -ForegroundColor Green
    } catch {
        $failures.Add($Name)
        Write-Host "FAIL: $Name - $_" -ForegroundColor Red
    } finally { Pop-Location }
}

try {
    $runnerGitDir = Join-Path $env:LOCALAPPDATA 'Programs/Git/cmd'
    $runnerFlutterDir = Join-Path $env:USERPROFILE 'flutter/bin'
    $env:PATH = "$runnerGitDir;$runnerFlutterDir;$env:PATH"
    $mobile = Join-Path $PSScriptRoot 'mobile'
    Invoke-Check 'Flutter static analysis' $mobile { & $FlutterCommand analyze --no-pub }
    Invoke-Check 'Flutter tests (on-device vision, weather, backup, DAO, recommendation and widgets)' $mobile { & $FlutterCommand test --no-pub }
} finally {
    $env:PATH = $runnerOriginalPath
}

if ($failures.Count -gt 0) {
    Write-Host "`nFailed checks: $($failures -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "`nAll checks passed." -ForegroundColor Green
exit 0
