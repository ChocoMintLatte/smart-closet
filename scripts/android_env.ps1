# Dot-source this file to configure Android tooling for the current shell only.
$ErrorActionPreference = 'Stop'
$env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA 'Android/Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$toolchainsDir = Join-Path $env:LOCALAPPDATA 'SmartCloset/toolchains'
$androidJdk = $null
if (Test-Path -LiteralPath $toolchainsDir) {
    $androidJdk = Get-ChildItem $toolchainsDir -Directory -Filter 'jdk-21*' |
        Sort-Object Name -Descending | Select-Object -First 1
}
if (-not $androidJdk) {
    $fallbackJdkDir = Join-Path $env:USERPROFILE 'jdk-17'
    if (Test-Path -LiteralPath $fallbackJdkDir) {
        $androidJdk = Get-ChildItem $fallbackJdkDir -Directory -Filter 'jdk-17*' |
            Sort-Object Name -Descending | Select-Object -First 1
    }
}
if (-not $androidJdk) { throw 'Smart Closet JDK (21 or fallback 17) installation was not found.' }
$env:JAVA_HOME = $androidJdk.FullName
$androidPaths = @(
    (Join-Path $env:JAVA_HOME 'bin'),
    (Join-Path $env:ANDROID_HOME 'platform-tools'),
    (Join-Path $env:ANDROID_HOME 'emulator'),
    (Join-Path $env:ANDROID_HOME 'cmdline-tools/latest/bin'),
    (Join-Path $env:USERPROFILE 'flutter/bin'),
    (Join-Path $env:LOCALAPPDATA 'Programs/Git/cmd')
)
$env:PATH = ($androidPaths -join ';') + ';' + $env:PATH
