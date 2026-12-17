[CmdletBinding()]
param(
    [string]$IndexPath = (Join-Path $env:LOCALAPPDATA 'codex-app-launcher\app-index.json'),

    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$generatedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
$interopEnsurer = Join-Path $PSScriptRoot 'ensure-interop.ps1'
$interopDll = Join-Path $env:LOCALAPPDATA 'codex-app-launcher\DesktopInterop.dll'
& $interopEnsurer -Quiet
if (-not ('Codex.DesktopWindow' -as [type])) {
    Add-Type -Path $interopDll
}
$apps = New-Object System.Collections.ArrayList
$startApps = New-Object System.Collections.ArrayList
$seenApps = @{}
$seenStartApps = @{}
$errors = New-Object System.Collections.ArrayList
$elevationCache = @{}
$previousElevation = @{}

if (Test-Path -LiteralPath $IndexPath) {
    try {
        $previousJson = [System.IO.File]::ReadAllText($IndexPath, [System.Text.Encoding]::UTF8)
        $previousIndex = $previousJson | ConvertFrom-Json
        foreach ($previousApp in @($previousIndex.apps)) {
            if ($previousApp.path -and ($previousApp.PSObject.Properties.Name -contains 'requires_elevation')) {
                $previousElevation[$previousApp.path.ToLowerInvariant()] = [bool]$previousApp.requires_elevation
            }
        }
    } catch {
        $previousElevation = @{}
    }
}

$shortcutRoots = @(
    [PSCustomObject]@{
        Label = 'UserStartMenu'
        Path = [Environment]::GetFolderPath('Programs')
    },
    [PSCustomObject]@{
        Label = 'CommonStartMenu'
        Path = [Environment]::GetFolderPath('CommonPrograms')
    },
    [PSCustomObject]@{
        Label = 'UserDesktop'
        Path = [Environment]::GetFolderPath('Desktop')
    },
    [PSCustomObject]@{
        Label = 'PublicDesktop'
        Path = [Environment]::GetFolderPath('CommonDesktopDirectory')
    }
)

$shell = New-Object -ComObject WScript.Shell

foreach ($root in $shortcutRoots) {
    if (-not (Test-Path -LiteralPath $root.Path)) {
        continue
    }

    foreach ($shortcutFile in @(Get-ChildItem -LiteralPath $root.Path -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) {
        try {
            $shortcut = $shell.CreateShortcut($shortcutFile.FullName)
            $targetPath = $shortcut.TargetPath
            if ([string]::IsNullOrEmpty($targetPath) -or -not (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
                continue
            }
            if ([System.IO.Path]::GetExtension($targetPath).ToLowerInvariant() -ne '.exe') {
                continue
            }

            $name = [System.IO.Path]::GetFileNameWithoutExtension($shortcutFile.Name)
            $key = $name.ToLowerInvariant() + '|' + $targetPath.ToLowerInvariant()
            if ($seenApps.ContainsKey($key)) {
                $existing = $seenApps[$key]
                if ($existing.sources -notcontains $root.Label) {
                    $existing.sources += $root.Label
                }
                continue
            }

            $workingDirectory = $shortcut.WorkingDirectory
            if ([string]::IsNullOrEmpty($workingDirectory)) {
                $workingDirectory = [System.IO.Path]::GetDirectoryName($targetPath)
            }

            $pathKey = $targetPath.ToLowerInvariant()
            if ($previousElevation.ContainsKey($pathKey)) {
                $elevationCache[$pathKey] = $previousElevation[$pathKey]
            } elseif (-not $elevationCache.ContainsKey($pathKey)) {
                $elevationCache[$pathKey] = [bool][Codex.DesktopWindow]::GetRequiresElevation($targetPath)
            }
            $fileInfo = New-Object System.IO.FileInfo($targetPath)

            $entry = [PSCustomObject]@{
                name = $name
                path = $targetPath
                arguments = $shortcut.Arguments
                working_directory = $workingDirectory
                requires_elevation = $elevationCache[$pathKey]
                file_size = $fileInfo.Length
                last_write_time_utc = $fileInfo.LastWriteTimeUtc.ToString('o')
                shortcut = $shortcutFile.FullName
                sources = @($root.Label)
            }
            $seenApps[$key] = $entry
            [void]$apps.Add($entry)
        } catch {
            [void]$errors.Add([PSCustomObject]@{
                path = $shortcutFile.FullName
                message = $_.Exception.Message
            })
        }
    }
}

try {
    foreach ($startApp in @(Get-StartApps -ErrorAction Stop)) {
        if ([string]::IsNullOrEmpty($startApp.Name) -or [string]::IsNullOrEmpty($startApp.AppID)) {
            continue
        }

        $key = $startApp.Name.ToLowerInvariant() + '|' + $startApp.AppID.ToLowerInvariant()
        if ($seenStartApps.ContainsKey($key)) {
            continue
        }

        $entry = [PSCustomObject]@{
            name = $startApp.Name
            app_id = $startApp.AppID
        }
        $seenStartApps[$key] = $entry
        [void]$startApps.Add($entry)
    }
} catch {
    [void]$errors.Add([PSCustomObject]@{
        path = 'Get-StartApps'
        message = $_.Exception.Message
    })
}

$sortedApps = @($apps | Sort-Object name, path)
$sortedStartApps = @($startApps | Sort-Object name, app_id)
$index = [ordered]@{
    schema = 1
    generated_at = $generatedAt
    app_count = $sortedApps.Count
    start_app_count = $sortedStartApps.Count
    apps = $sortedApps
    start_apps = $sortedStartApps
    errors = @($errors.ToArray())
}

$directory = [System.IO.Path]::GetDirectoryName($IndexPath)
if (-not (Test-Path -LiteralPath $directory)) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}

$json = $index | ConvertTo-Json -Depth 6
$tempIndex = $IndexPath + '.tmp-' + [System.Guid]::NewGuid().ToString('N')
$backupIndex = $IndexPath + '.bak-' + [System.Guid]::NewGuid().ToString('N')
try {
    [System.IO.File]::WriteAllText(
        $tempIndex,
        $json,
        (New-Object System.Text.UTF8Encoding($false))
    )
    if (Test-Path -LiteralPath $IndexPath) {
        [System.IO.File]::Replace($tempIndex, $IndexPath, $backupIndex)
        if (Test-Path -LiteralPath $backupIndex) {
            Remove-Item -LiteralPath $backupIndex -Force -ErrorAction SilentlyContinue
        }
    } else {
        [System.IO.File]::Move($tempIndex, $IndexPath)
    }
} finally {
    if (Test-Path -LiteralPath $tempIndex) {
        Remove-Item -LiteralPath $tempIndex -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $backupIndex) {
        Remove-Item -LiteralPath $backupIndex -Force -ErrorAction SilentlyContinue
    }
}

if (-not $Quiet) {
    [ordered]@{
        status = 'built'
        index_path = $IndexPath
        app_count = $sortedApps.Count
        start_app_count = $sortedStartApps.Count
        error_count = $errors.Count
        total_ms = $clock.ElapsedMilliseconds
    } | ConvertTo-Json -Compress
}
