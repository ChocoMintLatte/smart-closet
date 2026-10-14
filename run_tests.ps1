param(
    [string]$FlutterCommand = 'flutter',
    [string]$PythonCommand = ''
)
$ErrorActionPreference = 'Stop'
$runnerOriginalPath = $env:PATH
$runnerOriginalEncoding = $env:PYTHONIOENCODING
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
    # Resolve per-user installations without hard-coding a developer's name.
    $runnerGitDir = Join-Path $env:LOCALAPPDATA 'Programs/Git/cmd'
    $runnerFlutterDir = Join-Path $env:USERPROFILE 'flutter/bin'
    $env:PATH = "$runnerGitDir;$runnerFlutterDir;$env:PATH"
    $env:PYTHONIOENCODING = 'utf-8'
    if (-not $PythonCommand) {
        $PythonCommand = Join-Path $PSScriptRoot 'backend/.venv/Scripts/python.exe'
        if (-not (Test-Path -LiteralPath $PythonCommand)) { $PythonCommand = 'python' }
    }
    $backend = Join-Path $PSScriptRoot 'backend'
    $mobile = Join-Path $PSScriptRoot 'mobile'
    Invoke-Check 'Backend tests' $backend { & $PythonCommand -m pytest tests/ -q --tb=short }
    Invoke-Check 'SQL schema simulation (temporary DB)' $PSScriptRoot {
        & $PythonCommand (Join-Path $PSScriptRoot 'scripts/verify_local_db.py')
    }
    Invoke-Check 'SQL CRUD simulation (temporary DB)' $PSScriptRoot {
        & $PythonCommand (Join-Path $PSScriptRoot 'scripts/verify_week3_crud.py')
    }
    Invoke-Check 'Flutter static analysis' $mobile { & $FlutterCommand analyze --no-pub }
    Invoke-Check 'Flutter tests (real DAO, files, provider and widgets)' $mobile { & $FlutterCommand test --no-pub }
} finally {
    $env:PATH = $runnerOriginalPath
    $env:PYTHONIOENCODING = $runnerOriginalEncoding
}

if ($failures.Count -gt 0) {
    Write-Host "`nFailed checks: $($failures -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "`nAll checks passed." -ForegroundColor Green
exit 0
