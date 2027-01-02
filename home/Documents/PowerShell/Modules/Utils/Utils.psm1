function Test-ProcessElevated {
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Format-Path {
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory, ValueFromPipeline, Position = 0)]
        [string]$Path,

        [Parameter()]
        [switch]$CollapseHome,

        [Parameter()]
        [switch]$ForwardSlash
    )

    begin {
        $normalizedHome = [IO.Path]::GetFullPath($HOME).TrimEnd('\')
        $homePattern = '^' + [regex]::Escape($normalizedHome) + '(?=$|\\)'
    }

    process {
        $result = [Environment]::ExpandEnvironmentVariables($Path).Trim().Trim('"')
        $result = $result -replace '^~(?=$|[\\/])', $normalizedHome

        try {
            if ([IO.Path]::IsPathRooted($result)) {
                $result = [IO.Path]::GetFullPath($result)
            }
        }
        catch {}

        $result = $result.Replace('/', '\')
        if ($result -notmatch '^[a-zA-Z]:\\$') {
            $result = $result.TrimEnd('\')
        }

        if ($CollapseHome) { $result = $result -replace $homePattern, '~' }
        if ($ForwardSlash) { $result = $result.Replace('\', '/') }
        return $result
    }
}

function Restore-EnvPath {
    [CmdletBinding()]
    param ()

    # https://superuser.com/q/867728/1042970
    # Windows is crazy; it prepends system path to user path; which results in
    # system applications taking precedence over user applications.
    $env:PATH = @(
        [Environment]::GetEnvironmentVariable('Path', 'User')
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
    ) -join ';'
}

function Add-EnvPath {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter()]
        [ValidateSet('User', 'Machine')]
        [string]$Scope = 'User'
    )

    $fullPath = Format-Path $Path
    $displayPath = Format-Path $fullPath -CollapseHome -ForwardSlash
    $envPath = [string][Environment]::GetEnvironmentVariable('Path', $Scope)
    $entries = @($envPath -split ';' | Where-Object { $_ } | Format-Path)

    if ($entries -notcontains $fullPath) {
        Write-Green "+ env/PATH ($displayPath)"
        [Environment]::SetEnvironmentVariable('Path', ((@($fullPath) + $entries) -join ';'), $Scope)
        Restore-EnvPath
    }
    else {
        Write-Muted "~ env/PATH ($displayPath)"
    }
}

function Set-EnvVar {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Value,

        [Parameter()]
        [ValidateSet('User', 'Machine')]
        [string]$Scope = 'User'
    )

    $expandedValue = [Environment]::ExpandEnvironmentVariables($Value)
    $currentValue = [Environment]::GetEnvironmentVariable($Name, $Scope)

    if ($currentValue -ceq $expandedValue) {
        Write-Muted "~ env/$Name"
    }
    else {
        if ($null -eq $currentValue) {
            Write-Green "+ env/$Name"
        }
        else {
            Write-Green "^ env/$Name"
        }
        [Environment]::SetEnvironmentVariable($Name, $expandedValue, $Scope)
    }

    Set-Item -Path "Env:$Name" -Value $expandedValue
}

function Invoke-Step {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, Position = 0)]
        [string]$Name,

        [Parameter(Mandatory, Position = 1)]
        [scriptblock]$Action
    )

    Write-Host ''
    Write-Cyan "$([char]0x00BB) $Name"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        & $Action
    }
    catch {
        $sw.Stop()
        $elapsed = if ($sw.Elapsed.TotalMinutes -ge 1) {
            '{0}m {1:0.0}s' -f [math]::Floor($sw.Elapsed.TotalMinutes), ($sw.Elapsed.TotalSeconds % 60)
        }
        else {
            '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        }
        Write-Red "$([char]0x00D7) $Name failed ($elapsed)"
        throw
    }
    $sw.Stop()
    $elapsed = if ($sw.Elapsed.TotalMinutes -ge 1) {
        '{0}m {1:0.0}s' -f [math]::Floor($sw.Elapsed.TotalMinutes), ($sw.Elapsed.TotalSeconds % 60)
    }
    else {
        '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
    }
    Write-Magenta "$([char]0x00AB) Done ($elapsed)"
}

function Write-Blue { Write-Host @args -ForegroundColor Blue }
function Write-Cyan { Write-Host @args -ForegroundColor Cyan }
function Write-Text { Write-Host @args -ForegroundColor Gray }
function Write-Green { Write-Host @args -ForegroundColor Green }
function Write-Magenta { Write-Host @args -ForegroundColor Magenta }
function Write-Red { Write-Host @args -ForegroundColor Red }
function Write-White { Write-Host @args -ForegroundColor White }
function Write-Yellow { Write-Host @args -ForegroundColor Yellow }
function Write-DarkBlue { Write-Host @args -ForegroundColor DarkBlue }
function Write-DarkCyan { Write-Host @args -ForegroundColor DarkCyan }
function Write-Muted { Write-Host @args -ForegroundColor DarkGray }
function Write-DarkGreen { Write-Host @args -ForegroundColor DarkGreen }
function Write-DarkMagenta { Write-Host @args -ForegroundColor DarkMagenta }
function Write-DarkRed { Write-Host @args -ForegroundColor DarkRed }
function Write-DarkYellow { Write-Host @args -ForegroundColor DarkYellow }

function Test-CommandAvailable {
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [string]$Command
    )

    return [bool](Get-Command -Name $Command -ErrorAction SilentlyContinue)
}

function Resolve-Command {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, Position = 0)]
        [string]$Name,

        [Parameter()]
        [Alias('a')]
        [switch]$All
    )

    $commands = Get-Command $Name -All:$All -ErrorAction SilentlyContinue
    if (-not $All) {
        $commands = $commands | Select-Object -First 1
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    foreach ($cmd in $commands) {
        $output = switch ($cmd.CommandType) {
            'Alias' {
                "$($cmd.Name): alias ($($cmd.Definition))"
            }
            { $_ -in @('Function', 'Filter') } {
                "$($cmd.Name): $($cmd.CommandType.ToString().ToLowerInvariant())"
            }
            'Cmdlet' {
                if ($cmd.Source) { "$($cmd.Name): cmdlet ($($cmd.Source))" } else { "$($cmd.Name): cmdlet" }
            }
            { $_ -in @('Application', 'ExternalScript') } {
                $path = Format-Path $cmd.Source -ForwardSlash

                if (($path -match '/mise/shims/') -and (Test-CommandAvailable mise)) {
                    $resolved = & mise which $Name 2>$null
                    if ($LASTEXITCODE -eq 0 -and $resolved) {
                        $path = $resolved
                    }
                }
                elseif ($path -match '/scoop/shims/') {
                    if ($path -match '\.exe$') {
                        $shimFile = $path -replace '\.exe$', '.shim'
                        if ((Test-Path -LiteralPath $shimFile) -and (Get-Content -LiteralPath $shimFile -Raw) -match '(?m)^\s*path\s*=\s*(.+?)\s*$') {
                            $path = $Matches[1]
                        }
                    }
                    elseif (((Get-Content -LiteralPath $path -TotalCount 2 -ErrorAction SilentlyContinue) -join "`n") -match '(?m)^(?:@rem|#)\s+(.+?)\s*$') {
                        $path = $Matches[1]
                    }
                }

                Format-Path $path -CollapseHome -ForwardSlash
            }
        }

        if ($output -and $seen.Add($output)) {
            $output
        }
    }
}

function Test-WslAvailable {
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    if (-not (Test-CommandAvailable wsl)) {
        return $false
    }

    $status = (wsl --status 2>&1 | Out-String) -replace "`0", ''
    return [bool]($status -match 'Default Version:\s+[12]')
}

# https://stackoverflow.com/a/47869761
# https://stackoverflow.com/a/68627581
function Test-RebootPending {
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    # 1. Component Based Servicing (CBS)
    $cbsPending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\PackagesPending')

    # 2. Windows Update & Update Orchestrator
    $wuauPending = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    $orchPending = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Orchestrator\RebootRequired'
    $windowsUpdate = $wuauPending -or $orchPending

    # 3. Windows Installer (MSI) InProgress
    $msiPending = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress'

    # 4. Computer Rename Pending
    $actComp = Get-ItemPropertyValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName' -Name 'ComputerName' -ErrorAction SilentlyContinue
    $pendingComp = Get-ItemPropertyValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -Name 'ComputerName' -ErrorAction SilentlyContinue
    $compRenamePending = [bool]($actComp -and $pendingComp -and ($actComp -ne $pendingComp))

    # 5. PendingFileRenameOperations (Filtered to ignore deletes; source: https://stackoverflow.com/a/68627581)
    $fileRenamePending = $false
    $sessionManager = Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue
    $rawRenameOps = if ($sessionManager) { $sessionManager.GetValue('PendingFileRenameOperations') }
    if ($rawRenameOps) {
        $pairCount = [int]($rawRenameOps.Length / 2)
        for ($i = 0; $i -lt $pairCount; $i++) {
            $destination = $rawRenameOps[$i * 2 + 1]
            if (-not [string]::IsNullOrEmpty($destination)) {
                $fileRenamePending = $true
                break
            }
        }
    }

    return ($cbsPending -or $windowsUpdate -or $msiPending -or $compRenamePending -or $fileRenamePending)
}

function Test-JsonEqual {
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory, Position = 0)]
        [object]$Json1,

        [Parameter(Mandatory, Position = 1)]
        [object]$Json2
    )

    if ($PSVersionTable.PSVersion -lt [Version]'7.2') {
        throw "Test-JsonEqual requires PowerShell 7.2 or higher (current version: $($PSVersionTable.PSVersion))."
    }

    $toJsonString = {
        param($val)
        if ($val -is [string] -and ($val.TrimStart().StartsWith('{') -or $val.TrimStart().StartsWith('['))) {
            return $val
        }
        return ($val | ConvertTo-Json -Depth 10)
    }

    $str1 = & $toJsonString $Json1
    $str2 = & $toJsonString $Json2

    $node1 = [System.Text.Json.Nodes.JsonNode]::Parse($str1)
    $node2 = [System.Text.Json.Nodes.JsonNode]::Parse($str2)

    return [System.Text.Json.Nodes.JsonNode]::DeepEquals($node1, $node2)
}
