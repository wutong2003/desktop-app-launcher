[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [Parameter(Mandatory = $true)]
    [string]$Path,

    [string]$ProcessName,

    [string]$WindowTitlePattern,

    [switch]$RequiresElevation
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    throw "Application path was not found: $Path"
}
$resolvedPath = (Resolve-Path -LiteralPath $Path).Path

$localRoot = Join-Path $env:LOCALAPPDATA 'codex-app-launcher'
$profilesPath = Join-Path $localRoot 'profiles.local.json'
$backupPath = $profilesPath + '.bak'

if (-not (Test-Path -LiteralPath $localRoot)) {
    New-Item -ItemType Directory -Path $localRoot -Force | Out-Null
}

$profiles = @()
if (Test-Path -LiteralPath $profilesPath) {
    try {
        $existing = [System.IO.File]::ReadAllText($profilesPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $profiles = @($existing.profiles)
    } catch {
        throw "Existing profiles.local.json is not valid JSON: $($_.Exception.Message)"
    }
    Copy-Item -LiteralPath $profilesPath -Destination $backupPath -Force
}

$entry = [ordered]@{
    name = $Name
    path = $resolvedPath
    requires_elevation = [bool]$RequiresElevation
}
if (-not [string]::IsNullOrEmpty($ProcessName)) {
    $entry['process_name'] = $ProcessName
}
if (-not [string]::IsNullOrEmpty($WindowTitlePattern)) {
    $entry['window_title_pattern'] = $WindowTitlePattern
}

$updatedProfiles = @($profiles | Where-Object {
    -not (
        ($_.name -and [string]::Equals([string]$_.name, $Name, [System.StringComparison]::OrdinalIgnoreCase)) -or
        ($_.path -and [string]::Equals([string]$_.path, $resolvedPath, [System.StringComparison]::OrdinalIgnoreCase))
    )
})
$updatedProfiles += [PSCustomObject]$entry

$payload = [ordered]@{
    schema = 1
    profiles = @($updatedProfiles)
}
$json = $payload | ConvertTo-Json -Depth 6
$tempPath = $profilesPath + '.tmp-' + [System.Guid]::NewGuid().ToString('N')
$replaceBackup = $profilesPath + '.replace-' + [System.Guid]::NewGuid().ToString('N')
try {
    [System.IO.File]::WriteAllText($tempPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    [void]([System.IO.File]::ReadAllText($tempPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
    if (Test-Path -LiteralPath $profilesPath) {
        [System.IO.File]::Replace($tempPath, $profilesPath, $replaceBackup)
        if (Test-Path -LiteralPath $replaceBackup) {
            Remove-Item -LiteralPath $replaceBackup -Force -ErrorAction SilentlyContinue
        }
    } else {
        [System.IO.File]::Move($tempPath, $profilesPath)
    }
} finally {
    if (Test-Path -LiteralPath $tempPath) {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $replaceBackup) {
        Remove-Item -LiteralPath $replaceBackup -Force -ErrorAction SilentlyContinue
    }
}

[ordered]@{
    schema_version = 1
    status = 'saved'
    profiles_path = $profilesPath
    backup_path = if (Test-Path -LiteralPath $backupPath) { $backupPath } else { $null }
    profile = $entry
} | ConvertTo-Json -Depth 5 -Compress
