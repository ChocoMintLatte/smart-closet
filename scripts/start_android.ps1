param(
    [string]$AvdName = 'SmartCloset_API_30_x64',
    [switch]$RunApp,
    [switch]$Visible
)
. (Join-Path $PSScriptRoot 'android_env.ps1')
$adb = Join-Path $env:ANDROID_HOME 'platform-tools/adb.exe'
$emulator = Join-Path $env:ANDROID_HOME 'emulator/emulator.exe'
$project = Split-Path $PSScriptRoot -Parent
$serial = $null
& $adb start-server
foreach ($line in (& $adb devices)) {
    if ($line -match '^(emulator-\d+)\s+device$') {
        $candidate = $Matches[1]
        $runningName = & $adb -s $candidate emu avd name
        if ($runningName -contains $AvdName) { $serial = $candidate; break }
    }
}
if (-not $serial) {
    $arguments = @('-avd', $AvdName, '-no-snapshot-load', '-no-boot-anim')
    if (-not $Visible) { $arguments += '-no-window' }
    $logDir = Join-Path $env:TEMP 'smart-closet-avd'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $windowStyle = if ($Visible) { 'Normal' } else { 'Hidden' }
    $process = Start-Process -FilePath $emulator -ArgumentList $arguments -WindowStyle $windowStyle -PassThru `
        -RedirectStandardOutput (Join-Path $logDir 'emulator.stdout.log') `
        -RedirectStandardError (Join-Path $logDir 'emulator.stderr.log')
    $deadline = (Get-Date).AddMinutes(4)
    do {
        foreach ($line in (& $adb devices)) {
            if ($line -match '^(emulator-\d+)\s+device$') {
                $candidate = $Matches[1]
                if ((& $adb -s $candidate emu avd name) -contains $AvdName) { $serial = $candidate; break }
            }
        }
        if ($serial) { break }
        if ($process.HasExited) { throw "Emulator exited. Check $logDir" }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
}
if (-not $serial) { throw 'AVD did not connect to ADB within four minutes.' }
$deadline = (Get-Date).AddMinutes(4)
do {
    $boot = (& $adb -s $serial shell getprop sys.boot_completed 2>$null | Out-String).Trim()
    if ($boot -eq '1') { break }
    Start-Sleep -Seconds 2
} while ((Get-Date) -lt $deadline)
if ($boot -ne '1') { throw 'Android boot did not complete within four minutes.' }
Write-Host "AVD ready: $AvdName ($serial)" -ForegroundColor Green
if ($RunApp) {
    Push-Location (Join-Path $project 'mobile')
    try {
        & flutter run -d $serial
        if ($LASTEXITCODE -ne 0) { throw 'flutter run failed.' }
    } finally { Pop-Location }
}
