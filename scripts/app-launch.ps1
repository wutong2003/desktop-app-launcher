[CmdletBinding()]
param(
    [ValidateSet('start', 'inspect', 'status', 'close', 'restart')]
    [string]$Action = 'start',

    [string]$AppPath,

    [string]$Name,

    [string]$Arguments,

    [string]$ProcessName,

    [string]$WindowTitlePattern,

    [string]$WorkingDirectory,

    [ValidateRange(5, 600)]
    [int]$TimeoutSeconds = 180
)

$ErrorActionPreference = 'Stop'
if ($Action -eq 'status') {
    $Action = 'inspect'
}
$script:ReportedApp = if ([string]::IsNullOrEmpty($AppPath)) { $Name } else { $AppPath }
$script:IndexPath = Join-Path $env:LOCALAPPDATA 'codex-app-launcher\app-index.json'
$script:IndexBuilder = Join-Path $PSScriptRoot 'build-app-index.ps1'
$script:ProfilesPath = Join-Path $env:LOCALAPPDATA 'codex-app-launcher\profiles.local.json'
$script:RelatedProcessIds = @{}
$script:TransientLogs = @()
$scriptClock = [System.Diagnostics.Stopwatch]::StartNew()
$scriptStartedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')

$script:InteropDll = Join-Path $env:LOCALAPPDATA 'codex-app-launcher\DesktopInterop.dll'
$script:InteropEnsurer = Join-Path $PSScriptRoot 'ensure-interop.ps1'

function Write-Result {
    param(
        [string]$Status,
        [int]$ExitCode,
        [System.Collections.IDictionary]$Fields
    )

    $payload = [ordered]@{
        schema_version = 1
        status = $Status
        exit = $ExitCode
        app = $script:ReportedApp
    }

    foreach ($key in $Fields.Keys) {
        $payload[$key] = $Fields[$key]
    }

    $statusDefaults = switch ($Status) {
        'started' { @{ retryable = $false; suggested_action = 'none' } }
        'activated' { @{ retryable = $false; suggested_action = 'none' } }
        'window_found' { @{ retryable = $false; suggested_action = 'none' } }
        'restarted' { @{ retryable = $false; suggested_action = 'none' } }
        'running' { @{ retryable = $false; suggested_action = 'none' } }
        'not_running' { @{ retryable = $false; suggested_action = 'none' } }
        'closed' { @{ retryable = $false; suggested_action = 'none' } }
        'close_requested' { @{ retryable = $false; suggested_action = 'none' } }
        'still_starting' { @{ retryable = $true; suggested_action = 'wait_longer_once' } }
        'not_found' { @{ retryable = $false; suggested_action = 'report_to_user' } }
        'not_found_in_index' { @{ retryable = $true; suggested_action = 'rebuild_index' } }
        'sandbox_desktop' { @{ retryable = $true; suggested_action = 'rerun_escalated' } }
        'elevation_cancelled' { @{ retryable = $false; suggested_action = 'report_to_user' } }
        'ambiguous_name' { @{ retryable = $false; suggested_action = 'ask_user' } }
        'unsupported_app' { @{ retryable = $false; suggested_action = 'open_native_method' } }
        'index_corrupt' { @{ retryable = $true; suggested_action = 'rebuild_index' } }
        'setup_required' { @{ retryable = $true; suggested_action = 'run_doctor' } }
        'close_unavailable' { @{ retryable = $false; suggested_action = 'report_to_user' } }
        default { @{ retryable = $false; suggested_action = 'report_to_user' } }
    }
    if (-not $payload.Contains('retryable')) {
        $payload['retryable'] = $statusDefaults['retryable']
    }
    if (-not $payload.Contains('suggested_action')) {
        $payload['suggested_action'] = $statusDefaults['suggested_action']
    }
    if (-not $payload.Contains('next_steps')) {
        $payload['next_steps'] = @()
    }

    $payload | ConvertTo-Json -Compress
    foreach ($logPath in @($script:TransientLogs)) {
        if ($logPath -and (Test-Path -LiteralPath $logPath)) {
            Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
        }
    }
    exit $ExitCode
}

if (-not ('Codex.DesktopWindow' -as [type])) {
    try {
        & $script:InteropEnsurer -Quiet
        Add-Type -Path $script:InteropDll
    } catch {
        try {
            & $script:InteropEnsurer -Force -Quiet
            Add-Type -Path $script:InteropDll
        } catch {
            Write-Result -Status 'setup_required' -ExitCode 4 -Fields @{
                message = "DesktopInterop.dll could not be built or loaded: $($_.Exception.Message)"
                next_steps = @('Run scripts\doctor.ps1', 'Run scripts\ensure-interop.ps1')
            }
        }
    }
}

function Resolve-AppTarget {
    param(
        [string]$Path,
        [string]$RequestedArguments,
        [string]$RequestedWorkingDirectory
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Application path was not found: $Path"
    }

    $resolvedPath = (Resolve-Path -LiteralPath $Path).Path
    $targetPath = $resolvedPath
    $finalArguments = $RequestedArguments
    $finalWorkingDirectory = $RequestedWorkingDirectory

    if ([System.IO.Path]::GetExtension($resolvedPath).ToLowerInvariant() -eq '.lnk') {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($resolvedPath)
        if ([string]::IsNullOrEmpty($shortcut.TargetPath)) {
            throw "Shortcut does not resolve to a target path: $resolvedPath"
        }

        $targetPath = $shortcut.TargetPath
        if ([string]::IsNullOrEmpty($finalArguments)) {
            $finalArguments = $shortcut.Arguments
        }
        if ([string]::IsNullOrEmpty($finalWorkingDirectory)) {
            $finalWorkingDirectory = $shortcut.WorkingDirectory
        }
    }

    if (-not (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
        throw "Resolved target was not found: $targetPath"
    }

    $targetPath = (Resolve-Path -LiteralPath $targetPath).Path
    if ([System.IO.Path]::GetExtension($targetPath).ToLowerInvariant() -ne '.exe') {
        throw "Only .exe targets are supported; resolved target is: $targetPath"
    }

    if ([string]::IsNullOrEmpty($finalWorkingDirectory)) {
        $finalWorkingDirectory = [System.IO.Path]::GetDirectoryName($targetPath)
    }

    return [PSCustomObject]@{
        TargetPath = $targetPath
        Arguments = $finalArguments
        WorkingDirectory = $finalWorkingDirectory
    }
}

function Test-BroadInstallDirectory {
    param([string]$TargetDirectory)

    $systemRoot = [System.IO.Path]::GetFullPath($env:SystemRoot).TrimEnd('\') + '\'
    $isBroadTargetDirectory = $targetDirectory.StartsWith(
        $systemRoot,
        [System.StringComparison]::OrdinalIgnoreCase
    )
    if (-not $isBroadTargetDirectory) {
        foreach ($broadRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA, $env:APPDATA, $env:USERPROFILE)) {
            if ([string]::IsNullOrEmpty($broadRoot)) {
                continue
            }
            $normalizedRoot = [System.IO.Path]::GetFullPath($broadRoot).TrimEnd('\') + '\'
            if ([string]::Equals($targetDirectory, $normalizedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                $isBroadTargetDirectory = $true
                break
            }
        }
    }
    return $isBroadTargetDirectory
}

function Update-RelatedProcesses {
    param([string]$TargetDirectory)

    try {
        foreach ($processId in @([Codex.DesktopWindow]::GetProcessIdsUnderDirectory($TargetDirectory))) {
            if ($processId -gt 0) {
                $script:RelatedProcessIds[$processId] = $true
            }
        }
    } catch {
        # Name-prefix matching and explicit -ProcessName remain available.
    }
}

function Get-AppProcesses {
    param(
        [string]$TargetExePath,
        [string]$RequestedProcessName
    )

    $primary = New-Object System.Collections.ArrayList
    $secondary = New-Object System.Collections.ArrayList

    if (-not [string]::IsNullOrEmpty($RequestedProcessName)) {
        $requestedLeaf = [System.IO.Path]::GetFileNameWithoutExtension($RequestedProcessName)
        $escapedLeaf = [System.Management.Automation.WildcardPattern]::Escape($requestedLeaf)
        foreach ($process in @(Get-Process -Name $escapedLeaf -ErrorAction SilentlyContinue)) {
            [void]$primary.Add($process)
        }

        return [PSCustomObject]@{
            Primary = $primary.ToArray()
            Secondary = $secondary.ToArray()
        }
    }

    $leafName = [System.IO.Path]::GetFileNameWithoutExtension($TargetExePath)
    $fullTargetPath = [System.IO.Path]::GetFullPath($TargetExePath)
    $targetDirectory = [System.IO.Path]::GetDirectoryName($fullTargetPath).TrimEnd('\') + '\'
    $primaryIds = @{}
    $secondaryIds = @{}

    $escapedPrefix = [System.Management.Automation.WildcardPattern]::Escape($leafName) + '*'
    foreach ($process in @(Get-Process -Name $escapedPrefix -ErrorAction SilentlyContinue)) {

        $processPath = $null
        try {
            $processPath = $process.Path
        } catch {
            $processPath = $null
        }

        if ($processPath) {
            $fullProcessPath = [System.IO.Path]::GetFullPath($processPath)
            if ([string]::Equals(
                $fullProcessPath,
                $fullTargetPath,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                if (-not $primaryIds.ContainsKey($process.Id)) {
                    $primaryIds[$process.Id] = $true
                    [void]$primary.Add($process)
                }
            } elseif ($fullProcessPath.StartsWith(
                $targetDirectory,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                # Two-stage launchers often place the real app in a versioned
                # subdirectory, for example Launcher.exe -> QwenWorkCN.exe.
                if (-not $secondaryIds.ContainsKey($process.Id)) {
                    $secondaryIds[$process.Id] = $true
                    [void]$secondary.Add($process)
                }
            }
        } elseif ($process.ProcessName -eq $leafName) {
            # Preserve the no-duplicate guarantee when a process path is unreadable.
            if (-not $primaryIds.ContainsKey($process.Id)) {
                $primaryIds[$process.Id] = $true
                [void]$primary.Add($process)
            }
        }
    }

    foreach ($relatedPid in @($script:RelatedProcessIds.Keys)) {
        if ($primaryIds.ContainsKey($relatedPid) -or $secondaryIds.ContainsKey($relatedPid)) {
            continue
        }
        $relatedProcess = Get-Process -Id $relatedPid -ErrorAction SilentlyContinue
        if ($relatedProcess) {
            $secondaryIds[$relatedPid] = $true
            [void]$secondary.Add($relatedProcess)
        }
    }

    return [PSCustomObject]@{
        Primary = $primary.ToArray()
        Secondary = $secondary.ToArray()
    }
}

function Find-ProcessWindow {
    param([System.Diagnostics.Process[]]$Processes)

    foreach ($process in $Processes) {
        try {
            if ($process.HasExited) {
                continue
            }
        } catch {
            continue
        }

        $handle = [Codex.DesktopWindow]::FindWindow($process.Id, $WindowTitlePattern)
        if ($handle -ne [IntPtr]::Zero) {
            return [PSCustomObject]@{
                Process = $process
                Handle = $handle
                Title = [Codex.DesktopWindow]::GetTitle($handle)
            }
        }
    }

    return $null
}

function Get-BoundedLogTail {
    param(
        [string]$Path,
        [int]$MaxBytes = 8192
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    $stream = $null
    $reader = $null
    try {
        $stream = [System.IO.File]::Open(
            $Path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite
        )
        if ($stream.Length -gt $MaxBytes) {
            [void]$stream.Seek(-$MaxBytes, [System.IO.SeekOrigin]::End)
        }
        $reader = New-Object System.IO.StreamReader($stream)
        return $reader.ReadToEnd()
    } catch {
        return $null
    } finally {
        if ($reader) {
            $reader.Dispose()
        } elseif ($stream) {
            $stream.Dispose()
        }
    }
}

function Read-AppIndex {
    param([string]$IndexPath)

    if (-not (Test-Path -LiteralPath $IndexPath)) {
        return $null
    }

    $raw = [System.IO.File]::ReadAllText($IndexPath, [System.Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

function Get-AppProfile {
    param(
        [string]$ExePath,
        [string]$AppName
    )

    if (-not (Test-Path -LiteralPath $script:ProfilesPath)) {
        return $null
    }

    try {
        $raw = [System.IO.File]::ReadAllText($script:ProfilesPath, [System.Text.Encoding]::UTF8)
        $data = $raw | ConvertFrom-Json
    } catch {
        return $null
    }

    $profiles = @($data.profiles)
    foreach ($profile in $profiles) {
        if ($profile.path -and [string]::Equals(
            [string]$profile.path,
            $ExePath,
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            return $profile
        }
    }

    if (-not [string]::IsNullOrEmpty($AppName)) {
        foreach ($profile in $profiles) {
            if ($profile.name -and [string]::Equals(
                [string]$profile.name,
                $AppName,
                [System.StringComparison]::OrdinalIgnoreCase
            )) {
                return $profile
            }
        }
    }

    return $null
}

function Find-AppByName {
    param(
        [string]$Name,
        [string]$IndexPath
    )

    $index = Read-AppIndex -IndexPath $IndexPath
    if (-not $index) {
        return $null
    }

    $needle = $Name.Trim()
    if ([string]::IsNullOrEmpty($needle)) {
        return $null
    }

    $apps = @($index.apps)
    $matches = @($apps | Where-Object {
        [string]::Equals($_.name, $needle, [System.StringComparison]::OrdinalIgnoreCase)
    })
    if ($matches.Count -eq 0) {
        $matches = @($apps | Where-Object {
            $_.name.StartsWith($needle, [System.StringComparison]::OrdinalIgnoreCase)
        })
    }
    if ($matches.Count -eq 0) {
        $matches = @($apps | Where-Object {
            $_.name.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
        })
    }

    if ($matches.Count -eq 1) {
        return $matches[0]
    }
    if ($matches.Count -gt 1) {
        $candidates = ($matches | ForEach-Object { "$($_.name) -> $($_.path)" }) -join '; '
        throw "Ambiguous application name '$Name'. Candidates: $candidates"
    }

    $startApps = @($index.start_apps)
    $startMatches = @($startApps | Where-Object {
        [string]::Equals($_.name, $needle, [System.StringComparison]::OrdinalIgnoreCase)
    })
    if ($startMatches.Count -eq 0) {
        $startMatches = @($startApps | Where-Object {
            $_.name.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
        })
    }
    if ($startMatches.Count -gt 0) {
        $ids = ($startMatches | ForEach-Object { "$($_.name): $($_.app_id)" }) -join '; '
        throw "No direct .exe entry for '$Name'. Start app entry found ($ids). This launcher cannot track its window; use an app-specific method or pass -AppPath if known."
    }

    return $null
}

function Build-AppIndex {
    if (-not (Test-Path -LiteralPath $script:IndexBuilder)) {
        throw "App index builder was not found: $($script:IndexBuilder)"
    }

    & $script:IndexBuilder -IndexPath $script:IndexPath -Quiet | Out-Null
    if (-not (Test-Path -LiteralPath $script:IndexPath)) {
        throw "App index was not created: $($script:IndexPath)"
    }
}

function Build-IndexOrThrow {
    if (-not (Test-Path -LiteralPath $script:IndexBuilder)) {
        throw "App index builder was not found: $($script:IndexBuilder)"
    }
    & $script:IndexBuilder -IndexPath $script:IndexPath -Quiet | Out-Null
    if (-not (Test-Path -LiteralPath $script:IndexPath)) {
        throw "App index was not created: $($script:IndexPath)"
    }
}

$indexEntry = $null
if ([string]::IsNullOrEmpty($AppPath)) {
    if ([string]::IsNullOrEmpty($Name)) {
        Write-Result -Status 'error' -ExitCode 2 -Fields @{
            message = 'Provide -AppPath or -Name.'
            suggested_action = 'report_to_user'
        }
    }

    $indexBuilt = $false
    if (-not (Test-Path -LiteralPath $script:IndexPath)) {
        try {
            Build-IndexOrThrow
            $indexBuilt = $true
        } catch {
            Write-Result -Status 'setup_required' -ExitCode 4 -Fields @{
                message = "App index could not be built: $($_.Exception.Message)"
                next_steps = @('Run scripts\doctor.ps1', 'Run scripts\build-app-index.ps1')
            }
        }
    }

    $lookup = $null
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $lookupError = $null
        try {
            $lookup = Find-AppByName -Name $Name -IndexPath $script:IndexPath
        } catch {
            $lookupError = $_
        }
        if ($lookup) {
            break
        }

        if ($lookupError) {
            $lookupMessage = $lookupError.Exception.Message
            if ($lookupMessage -like 'Ambiguous*') {
                Write-Result -Status 'ambiguous_name' -ExitCode 2 -Fields @{
                    requested_name = $Name
                    message = $lookupMessage
                    suggested_action = 'ask_user'
                }
            }
            if ($lookupMessage -like 'No direct .exe entry*') {
                Write-Result -Status 'unsupported_app' -ExitCode 2 -Fields @{
                    requested_name = $Name
                    message = $lookupMessage
                    suggested_action = 'open_native_method'
                }
            }
            if (-not $indexBuilt) {
                try {
                    Build-IndexOrThrow
                    $indexBuilt = $true
                    continue
                } catch {
                    Write-Result -Status 'setup_required' -ExitCode 4 -Fields @{
                        message = "App index repair failed: $($_.Exception.Message)"
                        next_steps = @('Run scripts\doctor.ps1')
                    }
                }
            }
            Write-Result -Status 'index_corrupt' -ExitCode 2 -Fields @{
                requested_name = $Name
                index_path = $script:IndexPath
                retryable = $false
                suggested_action = 'report_to_user'
                message = "App index could not be read after one rebuild: $lookupMessage"
            }
        }

        if (-not $indexBuilt) {
            try {
                Build-IndexOrThrow
                $indexBuilt = $true
                continue
            } catch {
                Write-Result -Status 'setup_required' -ExitCode 4 -Fields @{
                    message = "App index could not be built: $($_.Exception.Message)"
                    next_steps = @('Run scripts\doctor.ps1')
                }
            }
        }
        break
    }

    if (-not $lookup) {
        Write-Result -Status 'not_found_in_index' -ExitCode 1 -Fields @{
            requested_name = $Name
            index_path = $script:IndexPath
            retryable = $false
            suggested_action = 'report_to_user'
            message = 'No matching launchable application was found after one index rebuild. Use -AppPath or check whether the app is installed.'
        }
    }

    $indexEntry = $lookup
    $AppPath = $lookup.path
    if ([string]::IsNullOrEmpty($Arguments)) {
        $Arguments = $lookup.arguments
    }
    if ([string]::IsNullOrEmpty($WorkingDirectory)) {
        $WorkingDirectory = $lookup.working_directory
    }
    $script:ReportedApp = $AppPath
}

try {
    $target = Resolve-AppTarget -Path $AppPath -RequestedArguments $Arguments -RequestedWorkingDirectory $WorkingDirectory
} catch {
    Write-Result -Status 'error' -ExitCode 2 -Fields @{
        message = $_.Exception.Message
    }
}

$script:ReportedApp = $target.TargetPath

$profile = Get-AppProfile -ExePath $target.TargetPath -AppName $Name
if ($profile) {
    if ([string]::IsNullOrEmpty($ProcessName) -and $profile.process_name) {
        $ProcessName = [string]$profile.process_name
    }
    if ([string]::IsNullOrEmpty($WindowTitlePattern) -and $profile.window_title_pattern) {
        $WindowTitlePattern = [string]$profile.window_title_pattern
    }
}

$requiresElevation = $false
if ($profile -and $profile.requires_elevation) {
    $requiresElevation = $true
} elseif ($indexEntry -and ($indexEntry.PSObject.Properties.Name -contains 'requires_elevation')) {
    $useCachedElevation = $false
    try {
        if (
            ($indexEntry.PSObject.Properties.Name -contains 'file_size') -and
            ($indexEntry.PSObject.Properties.Name -contains 'last_write_time_utc')
        ) {
            $fileInfo = New-Object System.IO.FileInfo($target.TargetPath)
            if (
                $fileInfo.Length -eq [int64]$indexEntry.file_size -and
                $fileInfo.LastWriteTimeUtc.ToString('o') -eq [string]$indexEntry.last_write_time_utc
            ) {
                $useCachedElevation = $true
            }
        }
    } catch {
        $useCachedElevation = $false
    }
    if ($useCachedElevation) {
        $requiresElevation = [bool]$indexEntry.requires_elevation
    } else {
        try {
            $requiresElevation = [bool][Codex.DesktopWindow]::GetRequiresElevation($target.TargetPath)
        } catch {
            $requiresElevation = $false
        }
    }
} else {
    try {
        $requiresElevation = [bool][Codex.DesktopWindow]::GetRequiresElevation($target.TargetPath)
    } catch {
        $requiresElevation = $false
    }
}

if (-not [string]::IsNullOrEmpty($WindowTitlePattern)) {
    try {
        [void](New-Object System.Text.RegularExpressions.Regex($WindowTitlePattern))
    } catch {
        Write-Result -Status 'error' -ExitCode 2 -Fields @{
            message = "Invalid -WindowTitlePattern: $($_.Exception.Message)"
        }
    }
}

$desktopName = [Codex.DesktopWindow]::GetCurrentDesktopName()
$sandboxPrefix = if ([string]::IsNullOrEmpty($env:DESKTOP_APP_LAUNCHER_SANDBOX_PREFIX)) {
    'CodexSandboxDesktop-'
} else {
    $env:DESKTOP_APP_LAUNCHER_SANDBOX_PREFIX
}
if ($desktopName -like ($sandboxPrefix + '*')) {
    Write-Result -Status 'sandbox_desktop' -ExitCode 3 -Fields @{
        desktop = $desktopName
        message = 'This process is on a sandbox desktop and cannot see or activate the user desktop. Re-run with escalated permissions.'
    }
}

$initMs = $scriptClock.ElapsedMilliseconds
$launched = $false
$launchTimeMs = $null
$launchCallMs = $null
$prelaunchMs = $null
$windowFoundMs = $null
$windowFoundAt = $null
$activationMs = $null
$activatedAt = $null
$processStartedAt = $null
$targetDirectory = [System.IO.Path]::GetDirectoryName($target.TargetPath).TrimEnd('\') + '\'
$isBroadTargetDirectory = Test-BroadInstallDirectory -TargetDirectory $targetDirectory
$appProcesses = Get-AppProcesses -TargetExePath $target.TargetPath -RequestedProcessName $ProcessName

if (
    [string]::IsNullOrEmpty($ProcessName) -and
    -not $isBroadTargetDirectory -and
    ($appProcesses.Primary.Length + $appProcesses.Secondary.Length) -eq 0
) {
    Update-RelatedProcesses -TargetDirectory $targetDirectory
    $appProcesses = Get-AppProcesses -TargetExePath $target.TargetPath -RequestedProcessName $ProcessName
}

if ($Action -eq 'inspect') {
    $allProcesses = @($appProcesses.Primary) + @($appProcesses.Secondary)
    if ($allProcesses.Count -eq 0) {
        Write-Result -Status 'not_running' -ExitCode 0 -Fields @{
            action = 'inspect'
            running = $false
            has_window = $false
            requires_elevation = $requiresElevation
            profile_applied = [bool]$profile
            total_elapsed_ms = $scriptClock.ElapsedMilliseconds
        }
    }

    $inspectWindow = Find-ProcessWindow -Processes $appProcesses.Primary
    if (-not $inspectWindow) {
        $inspectWindow = Find-ProcessWindow -Processes $appProcesses.Secondary
    }
    $inspectProcess = if ($inspectWindow) { $inspectWindow.Process } else { $allProcesses[0] }
    $inspectFields = @{
        action = 'inspect'
        running = $true
        has_window = [bool]$inspectWindow
        pid = $inspectProcess.Id
        matched_process = $inspectProcess.ProcessName
        requires_elevation = $requiresElevation
        profile_applied = [bool]$profile
        total_elapsed_ms = $scriptClock.ElapsedMilliseconds
    }
    if ($inspectWindow) {
        $inspectFields['window_handle'] = ('0x{0:X}' -f $inspectWindow.Handle.ToInt64())
        $inspectFields['window_title'] = $inspectWindow.Title
    }
    Write-Result -Status 'running' -ExitCode 0 -Fields $inspectFields
}

$restartRequested = $Action -eq 'restart'
if ($Action -eq 'close' -or $Action -eq 'restart') {
    $allProcesses = @($appProcesses.Primary) + @($appProcesses.Secondary)
    if ($allProcesses.Count -eq 0) {
        if (-not $restartRequested) {
            Write-Result -Status 'not_running' -ExitCode 0 -Fields @{
                action = 'close'
                running = $false
                closed = $false
                total_elapsed_ms = $scriptClock.ElapsedMilliseconds
            }
        }
    } else {
        $closeSignalSent = $false
        foreach ($candidateProcess in $allProcesses) {
            $candidateWindow = Find-ProcessWindow -Processes @($candidateProcess)
            if ($candidateWindow) {
                if ([Codex.DesktopWindow]::RequestClose($candidateWindow.Handle)) {
                    $closeSignalSent = $true
                }
            }
        }
        if (-not $closeSignalSent) {
            Write-Result -Status 'close_unavailable' -ExitCode 1 -Fields @{
                action = $Action
                running = $true
                closed = $false
                message = 'No visible window was found to close gracefully; processes were left running.'
            }
        }

        $graceDeadline = $scriptClock.ElapsedMilliseconds + 5000
        $remaining = $allProcesses.Count
        do {
            Start-Sleep -Milliseconds 250
            $appProcesses = Get-AppProcesses -TargetExePath $target.TargetPath -RequestedProcessName $ProcessName
            $remaining = $appProcesses.Primary.Length + $appProcesses.Secondary.Length
        } while ($remaining -gt 0 -and $scriptClock.ElapsedMilliseconds -lt $graceDeadline)

        if ($remaining -gt 0) {
            Write-Result -Status 'close_requested' -ExitCode 0 -Fields @{
                action = $Action
                running = $true
                closed = $false
                remaining_processes = $remaining
                message = 'Close signal was sent; processes are still running (may be tray/background). No force kill was performed.'
            }
        }

        if (-not $restartRequested) {
            Write-Result -Status 'closed' -ExitCode 0 -Fields @{
                action = 'close'
                running = $false
                closed = $true
                total_elapsed_ms = $scriptClock.ElapsedMilliseconds
            }
        }
    }
}

if (($appProcesses.Primary.Length + $appProcesses.Secondary.Length) -eq 0) {
    $stdoutLog = $null
    $stderrLog = $null
    $startParameters = @{
        FilePath = $target.TargetPath
        WorkingDirectory = $target.WorkingDirectory
    }

    if ($requiresElevation) {
        $startParameters['Verb'] = 'RunAs'
    } else {
        $logLeaf = [System.IO.Path]::GetFileNameWithoutExtension($target.TargetPath)
        $safeLeaf = ($logLeaf -replace '[^A-Za-z0-9._-]', '_')
        if ([string]::IsNullOrEmpty($safeLeaf)) {
            $safeLeaf = 'app'
        }

        $logDirectory = Join-Path (Join-Path $env:TEMP 'codex-app-launcher') $safeLeaf
        if (-not (Test-Path -LiteralPath $logDirectory)) {
            New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
        }
        # We only reach the launch path when no matching instance is running;
        # leftover per-call logs from earlier runs can therefore be cleaned now.
        Get-ChildItem -LiteralPath $logDirectory -File -ErrorAction SilentlyContinue |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }

        $runId = [System.Guid]::NewGuid().ToString('N')
        $stdoutLog = Join-Path $logDirectory ("stdout-$runId.log")
        $stderrLog = Join-Path $logDirectory ("stderr-$runId.log")
        $script:TransientLogs = @($stdoutLog, $stderrLog)
        $startParameters['RedirectStandardOutput'] = $stdoutLog
        $startParameters['RedirectStandardError'] = $stderrLog
    }

    if (-not [string]::IsNullOrEmpty($target.Arguments)) {
        $startParameters['ArgumentList'] = $target.Arguments
    }

    $launchCallStartMs = $scriptClock.ElapsedMilliseconds
    $prelaunchMs = $launchCallStartMs - $initMs
    try {
        Start-Process @startParameters | Out-Null
    } catch {
        $firstLaunchError = $_
        $firstMessage = $firstLaunchError.Exception.Message
        $isElevationError = $firstMessage -match 'requires elevation|要求提升|需要提升|特权'
        if (-not $requiresElevation -and $isElevationError) {
            $requiresElevation = $true
            $elevatedParameters = @{
                FilePath = $target.TargetPath
                WorkingDirectory = $target.WorkingDirectory
                Verb = 'RunAs'
            }
            if (-not [string]::IsNullOrEmpty($target.Arguments)) {
                $elevatedParameters['ArgumentList'] = $target.Arguments
            }
            try {
                Start-Process @elevatedParameters | Out-Null
            } catch {
                $elevationMessage = $_.Exception.Message
                $elevationStatus = if ($elevationMessage -match 'canceled|cancelled|取消|1223') { 'elevation_cancelled' } else { 'error' }
                Write-Result -Status $elevationStatus -ExitCode 2 -Fields @{
                    requires_elevation = $true
                    message = "Elevation launch failed: $elevationMessage"
                }
            }
        } else {
            Write-Result -Status 'error' -ExitCode 2 -Fields @{
                requires_elevation = $requiresElevation
                message = "Failed to start application: $firstMessage"
            }
        }
    }

    $launched = $true
    $launchTimeMs = $scriptClock.ElapsedMilliseconds
    $launchCallMs = $launchTimeMs - $launchCallStartMs
}

$deadline = $scriptClock.ElapsedMilliseconds + ($TimeoutSeconds * 1000)
$windowMatch = $null
$directoryScanDelays = @(1500, 4500, 10000)
$directoryScanIndex = 0

while ($scriptClock.ElapsedMilliseconds -lt $deadline) {
    $appProcesses = Get-AppProcesses -TargetExePath $target.TargetPath -RequestedProcessName $ProcessName
    $windowMatch = Find-ProcessWindow -Processes $appProcesses.Primary
    if (-not $windowMatch) {
        $windowMatch = Find-ProcessWindow -Processes $appProcesses.Secondary
    }
    if ($windowMatch) {
        $windowFoundMs = $scriptClock.ElapsedMilliseconds
        $windowFoundAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
        break
    }

    if (
        [string]::IsNullOrEmpty($ProcessName) -and
        -not $isBroadTargetDirectory -and
        $appProcesses.Secondary.Length -eq 0 -and
        $appProcesses.Primary.Length -le 1 -and
        $directoryScanIndex -lt $directoryScanDelays.Count -and
        $scriptClock.ElapsedMilliseconds -ge $directoryScanDelays[$directoryScanIndex]
    ) {
        Update-RelatedProcesses -TargetDirectory $targetDirectory
        $directoryScanIndex++
    }

    Start-Sleep -Milliseconds 250
}

if (-not $windowMatch) {
    $logTail = $null
    if ($launched -and $stderrLog) {
        $logTail = Get-BoundedLogTail -Path $stderrLog
    }

    $hasProcess = ($appProcesses.Primary.Length + $appProcesses.Secondary.Length) -gt 0
    $status = if ($hasProcess) { 'still_starting' } else { 'not_found' }
    Write-Result -Status $status -ExitCode 1 -Fields @{
        action = $Action
        launched = $launched
        script_started_at = $scriptStartedAt
        init_ms = $initMs
        prelaunch_ms = $prelaunchMs
        launch_call_ms = $launchCallMs
        launch_time_ms = $launchTimeMs
        requires_elevation = $requiresElevation
        profile_applied = [bool]$profile
        total_elapsed_ms = $scriptClock.ElapsedMilliseconds
        timeout_seconds = $TimeoutSeconds
        window_title_pattern = $WindowTitlePattern
        log_tail = $logTail
        message = 'The application did not expose a matching visible window before the timeout. The process was left running.'
    }
}

$activationStartedMs = $scriptClock.ElapsedMilliseconds
$activated = [Codex.DesktopWindow]::Activate($windowMatch.Handle)
$activationEndedMs = $scriptClock.ElapsedMilliseconds
$activationMs = $activationEndedMs - $activationStartedMs
$activatedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
$status = if ($restartRequested) {
    'restarted'
} elseif ($launched) {
    'started'
} elseif ($activated) {
    'activated'
} else {
    'window_found'
}
$waitStartMs = if ($launched) { $launchTimeMs } else { 0 }
$windowWaitMs = $windowFoundMs - $waitStartMs

try {
    $processStartedAt = $windowMatch.Process.StartTime.ToString('yyyy-MM-dd HH:mm:ss.fff')
} catch {
    $processStartedAt = $null
}

Write-Result -Status $status -ExitCode 0 -Fields @{
    action = $Action
    launched = $launched
    activated = $activated
    script_started_at = $scriptStartedAt
    process_started_at = $processStartedAt
    window_found_at = $windowFoundAt
    activated_at = $activatedAt
    init_ms = $initMs
    prelaunch_ms = $prelaunchMs
    launch_call_ms = $launchCallMs
    window_wait_ms = $windowWaitMs
    activation_ms = $activationMs
    requires_elevation = $requiresElevation
    profile_applied = [bool]$profile
    pid = $windowMatch.Process.Id
    matched_process = $windowMatch.Process.ProcessName
    window_handle = ('0x{0:X}' -f $windowMatch.Handle.ToInt64())
    window_title = $windowMatch.Title
    launch_time_ms = $launchTimeMs
    total_elapsed_ms = $scriptClock.ElapsedMilliseconds
    timeout_seconds = $TimeoutSeconds
}
