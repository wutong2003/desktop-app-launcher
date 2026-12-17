[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path $env:LOCALAPPDATA 'codex-app-launcher\DesktopInterop.dll'),

    [switch]$Quiet,

    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$sourcePath = Join-Path $PSScriptRoot 'DesktopInterop.cs'

if (-not (Test-Path -LiteralPath $sourcePath)) {
    throw "DesktopInterop source was not found: $sourcePath"
}

$needsBuild = $Force -or -not (Test-Path -LiteralPath $OutputPath)
if (-not $needsBuild) {
    $sourceTime = (Get-Item -LiteralPath $sourcePath).LastWriteTimeUtc
    $outputTime = (Get-Item -LiteralPath $OutputPath).LastWriteTimeUtc
    $needsBuild = $sourceTime -gt $outputTime
}

if ($needsBuild) {
    $frameworkRoot = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319'
    if (-not (Test-Path -LiteralPath (Join-Path $frameworkRoot 'csc.exe'))) {
        $frameworkRoot = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319'
    }

    $csc = Join-Path $frameworkRoot 'csc.exe'
    if (-not (Test-Path -LiteralPath $csc)) {
        throw "csc.exe was not found under the .NET Framework 4 directory."
    }

    $outputDirectory = [System.IO.Path]::GetDirectoryName($OutputPath)
    if (-not (Test-Path -LiteralPath $outputDirectory)) {
        New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    }

    $tempDll = Join-Path $outputDirectory ("DesktopInterop.tmp-{0}.dll" -f [System.Guid]::NewGuid().ToString('N'))
    $backupDll = Join-Path $outputDirectory ("DesktopInterop.bak-{0}.dll" -f [System.Guid]::NewGuid().ToString('N'))
    try {
        & $csc /nologo /target:library /out:$tempDll $sourcePath
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempDll)) {
            throw "Failed to compile DesktopInterop.dll."
        }

        if (Test-Path -LiteralPath $OutputPath) {
            [System.IO.File]::Replace($tempDll, $OutputPath, $backupDll)
            if (Test-Path -LiteralPath $backupDll) {
                Remove-Item -LiteralPath $backupDll -Force -ErrorAction SilentlyContinue
            }
        } else {
            [System.IO.File]::Move($tempDll, $OutputPath)
        }
    } finally {
        if (Test-Path -LiteralPath $tempDll) {
            Remove-Item -LiteralPath $tempDll -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $backupDll) {
            Remove-Item -LiteralPath $backupDll -Force -ErrorAction SilentlyContinue
        }
    }
}

if (-not $Quiet) {
    [ordered]@{
        status = 'ready'
        dll = $OutputPath
        rebuilt = $needsBuild
    } | ConvertTo-Json -Compress
}
