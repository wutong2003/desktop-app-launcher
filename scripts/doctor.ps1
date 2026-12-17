[CmdletBinding()]
param(
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$checks = New-Object System.Collections.ArrayList
$suggestions = New-Object System.Collections.ArrayList

function Add-Check {
    param(
        [string]$Name,
        [bool]$Ok,
        [string]$Detail,
        [string]$SuggestedAction
    )
    [void]$checks.Add([PSCustomObject]@{
        name = $Name
        ok = $Ok
        detail = $Detail
        suggested_action = if ($Ok) { $null } else { $SuggestedAction }
    })
    if (-not $Ok -and $SuggestedAction) {
        if ($suggestions -notcontains $SuggestedAction) {
            [void]$suggestions.Add($SuggestedAction)
        }
    }
}

$isWindows = $env:OS -eq 'Windows_NT'
Add-Check 'os' $isWindows ("Windows=" + $isWindows)
$psOk = $PSVersionTable.PSVersion.Major -ge 5
Add-Check 'powershell' $psOk ("PowerShell=" + $PSVersionTable.PSVersion.ToString()) 'install PowerShell 5.1'

$localRoot = Join-Path $env:LOCALAPPDATA 'codex-app-launcher'
$indexPath = Join-Path $localRoot 'app-index.json'
$dllPath = Join-Path $localRoot 'DesktopInterop.dll'
$profilesPath = Join-Path $localRoot 'profiles.local.json'
$frameworkRoot = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319'
$cscPath = Join-Path $frameworkRoot 'csc.exe'
if (-not (Test-Path -LiteralPath $cscPath)) {
    $frameworkRoot = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319'
    $cscPath = Join-Path $frameworkRoot 'csc.exe'
}

Add-Check 'interop_build_input' ((Test-Path -LiteralPath $dllPath) -or (Test-Path -LiteralPath $cscPath)) ("dll=" + (Test-Path -LiteralPath $dllPath) + " csc=" + (Test-Path -LiteralPath $cscPath)) 'run ensure-interop.ps1'
Add-Check 'app_index' (Test-Path -LiteralPath $indexPath) $indexPath 'run build-app-index.ps1'

$indexCount = 0
if (Test-Path -LiteralPath $indexPath) {
    try {
        $index = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $indexCount = @($index.apps).Count
        Add-Check 'index_parse' ($indexCount -gt 0) ("apps=" + $indexCount) 'rebuild the index'
    } catch {
        Add-Check 'index_parse' $false $_.Exception.Message 'rebuild the index'
    }
}

$profilesOk = $true
$profilesDetail = 'not present (optional)'
if (Test-Path -LiteralPath $profilesPath) {
    try {
        [void]([System.IO.File]::ReadAllText($profilesPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
        $profilesDetail = 'valid'
    } catch {
        $profilesOk = $false
        $profilesDetail = $_.Exception.Message
    }
}
Add-Check 'profiles_local' $profilesOk $profilesDetail 'fix profiles.local.json'

$desktopName = $null
if (Test-Path -LiteralPath $dllPath) {
    try {
        if (-not ('Codex.DesktopWindow' -as [type])) {
            Add-Type -Path $dllPath
        }
        $desktopName = [Codex.DesktopWindow]::GetCurrentDesktopName()
        $sandboxOk = $desktopName -notlike 'CodexSandboxDesktop-*'
        Add-Check 'desktop_access' $sandboxOk ("Desktop=" + $desktopName) 'rerun launcher with escalated permissions'
    } catch {
        Add-Check 'desktop_access' $false $_.Exception.Message 'rebuild DesktopInterop.dll'
    }
} else {
    Add-Check 'desktop_access' $false 'DesktopInterop.dll not built yet' 'run ensure-interop.ps1'
}

$blocked = @($checks | Where-Object { -not $_.ok }).Count -gt 0
$summary = [ordered]@{
    schema_version = 1
    status = if ($blocked) { 'blocked' } else { 'ok' }
    app_count = $indexCount
    checks = @($checks.ToArray())
    suggested_actions = @($suggestions.ToArray())
}

if (-not $Quiet) {
    $summary | ConvertTo-Json -Depth 5 -Compress
}
if ($blocked) { exit 2 } else { exit 0 }
