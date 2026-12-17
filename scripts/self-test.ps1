[CmdletBinding()]
param(
    [string]$Name,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$localRoot = Join-Path $env:LOCALAPPDATA 'codex-app-launcher'
$indexPath = Join-Path $localRoot 'app-index.json'
$dllPath = Join-Path $localRoot 'DesktopInterop.dll'
$ensurer = Join-Path $PSScriptRoot 'ensure-interop.ps1'
$indexBuilder = Join-Path $PSScriptRoot 'build-app-index.ps1'

if (-not (Test-Path -LiteralPath $dllPath)) {
    & $ensurer -Quiet
}
if (-not ('Codex.DesktopWindow' -as [type])) {
    Add-Type -Path $dllPath
}

$indexExists = Test-Path -LiteralPath $indexPath
$indexCount = 0
$nameMatches = @()
$errorMessage = $null

try {
    if (-not $indexExists) {
        & $indexBuilder -Quiet | Out-Null
        $indexExists = Test-Path -LiteralPath $indexPath
    }
    if ($indexExists) {
        $index = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $apps = @($index.apps)
        $indexCount = $apps.Count
        if (-not [string]::IsNullOrEmpty($Name)) {
            $needle = $Name.Trim()
            $exact = @($apps | Where-Object { [string]::Equals($_.name, $needle, [System.StringComparison]::OrdinalIgnoreCase) })
            if ($exact.Count -gt 0) {
                $nameMatches = @($exact | ForEach-Object { $_.path })
            } else {
                $nameMatches = @($apps | Where-Object { $_.name.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 } | ForEach-Object { $_.name + ' -> ' + $_.path })
            }
        }
    }
} catch {
    $errorMessage = $_.Exception.Message
}

$helperOk = $false
try {
    [void][Codex.DesktopWindow]::GetCurrentDesktopName()
    $helperOk = $true
} catch {
    $errorMessage = $_.Exception.Message
}

$passed = $indexExists -and $indexCount -gt 0 -and $helperOk -and (-not $errorMessage)
$result = [ordered]@{
    schema_version = 1
    status = if ($passed) { 'pass' } else { 'fail' }
    index_exists = $indexExists
    app_count = $indexCount
    helper_loaded = $helperOk
    requested_name = $Name
    name_matches = @($nameMatches)
    suggested_action = if ($passed) { 'none' } else { 'run doctor.ps1 and inspect message' }
    message = $errorMessage
}

if (-not $Quiet) {
    $result | ConvertTo-Json -Depth 5 -Compress
}
if ($passed) { exit 0 } else { exit 2 }
