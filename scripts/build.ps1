[CmdletBinding()]
param([string]$Maven, [switch]$SkipUi)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Maven) {
    $cmd = Get-Command mvn.cmd -ErrorAction SilentlyContinue
    if ($cmd) {
        $Maven = $cmd.Source
    } else {
        $Maven = Get-ChildItem -Path "$env:APPDATA\JetBrains\IntelliJIdea*\plugins\maven\lib\maven3\bin\mvn.cmd" -File -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
}
if (-not $Maven) { throw 'Specify -Maven with the full path to mvn.cmd.' }
Push-Location -LiteralPath $root
try {
    & $Maven -B -ntp package
    if ($LASTEXITCODE -ne 0) { throw 'Backend build failed.' }
    if (-not $SkipUi) {
        Set-Location -LiteralPath (Join-Path $root 'ruoyi-ui')
        npm.cmd ci --registry=https://registry.npmjs.org/ --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed.' }
        npm.cmd run build:prod
        if ($LASTEXITCODE -ne 0) { throw 'UI build failed.' }
    }
} finally {
    Pop-Location
}
