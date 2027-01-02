[CmdletBinding()]
param (
    [Parameter()]
    [switch]$SelfExecuted
)

# Configure BOM-less UTF-8 encoding across console streams and pipeline operations
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Console]::OutputEncoding = [System.Console]::InputEncoding = $utf8NoBom

Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/Utils"
Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/Scoop"
Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/WinGet"
Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/VisualStudio"
Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/Bitwarden"
Import-Module -Force "$PSScriptRoot/home/Documents/PowerShell/Modules/WSL"

if ((Test-ProcessElevated) -and (-not $SelfExecuted)) {
    Write-Red 'Cannot be executed from an elevated PowerShell session.'
    exit 1
}

if (($PSEdition -eq 'Core') -and (-not $SelfExecuted)) {
    Write-Red 'Must be executed from Windows PowerShell (powershell.exe) so PowerShell Core (pwsh.exe) can be installed or updated.'
    exit 1
}

if ($PSEdition -ne 'Core') {
    if (-not (Test-ProcessElevated)) {
        # ----------------------------------------------------------------------
        #region 1 Scoop
        # ----------------------------------------------------------------------
        Invoke-Step 'Bootstrap Scoop' {
            if (-not (Test-CommandAvailable scoop)) {
                Invoke-RestMethod -Uri https://get.scoop.sh | Invoke-Expression
            }
            else {
                scoop update | Out-Host
            }

            if ((scoop config scoop_branch) -ne 'develop') {
                $null = scoop config scoop_branch develop
            }

            if ((scoop config aria2-warning-enabled) -ne $false) {
                $null = scoop config aria2-warning-enabled false
            }
        }

        Invoke-Step 'Install pre-requisite Scoop packages' {
            @(
                'main/aria2'
                'main/7zip'
                'main/innounp'
                'main/lessmsi'
                'main/dark'
                'main/winget-ps'
                'main/pwsh'
                'main/gsudo'
                'main/chezmoi'
                'main/bitwarden-cli'
                'main/starship'
                'main/mise'
            ) | Install-ScoopPackage
            Restore-EnvPath
        }
        #endregion

        # ----------------------------------------------------------------------
        #region 2 WinGet
        # ----------------------------------------------------------------------
        Invoke-Step 'Bootstrap WinGet' {
            Import-Module -Force 'Microsoft.WinGet.Client'
            try {
                Assert-WinGetPackageManager -Latest -ErrorAction Stop
            }
            catch {
                Repair-WinGetPackageManager -Latest -Force
                Restore-EnvPath
            }
        }

        Invoke-Step 'Install pre-requisite WinGet packages' {
            @(
                'Bitwarden.Bitwarden'
            ) | Install-WinGetPackage
        }

        Write-Yellow '! Running as administrator; expect a UAC prompt...'
        & gsudo --integrity High powershell.exe -NoProfile -ExecutionPolicy (Get-ExecutionPolicy) -File $PSCommandPath -SelfExecuted
        $gsudoExitCode = $LASTEXITCODE

        if ($gsudoExitCode -notin @(0, 3010)) {
            Write-Red 'Elevated system setup failed.'
            exit 1
        }

        Restore-EnvPath

        if ($gsudoExitCode -eq 3010) {
            Write-Yellow '! A system restart is required to activate Windows Subsystem for Linux before continuing.'
            $restart = Read-Host 'Restart computer now (y/N)? '
            if ($restart -eq 'y') {
                Restart-Computer
            }
            exit 0
        }

        # Re-launch in PowerShell Core to continue execution
        & pwsh -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -SelfExecuted
        exit $LASTEXITCODE
        #endregion
    }
    else {
        # ----------------------------------------------------------------------
        #region 3 System pkgs
        # ----------------------------------------------------------------------
        Invoke-Step 'Install system packages' {
            @(
                'Microsoft.VCRedist.2015+.x64'
                'Microsoft.VCRedist.2015+.x86'
                'Git.Git'
                'Microsoft.VisualStudio.BuildTools'
            ) | Install-WinGetPackage -Global

            @(
                'Microsoft.VisualStudio.Workload.VCTools'
            ) | Install-VisualStudioWorkload -IncludeRecommended
        }

        $pendingReboot = Invoke-Step 'Enable Windows features' {
            $needsReboot = $false
            $features = @(
                'Microsoft-Windows-Subsystem-Linux'
                'VirtualMachinePlatform'
                'HypervisorPlatform'
            )

            foreach ($featureName in $features) {
                $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName
                if ($feature.State -notin @('Enabled', 'EnablePending')) {
                    Write-Green "+ WindowsOptionalFeature/$featureName"
                    $result = Enable-WindowsOptionalFeature -Online -FeatureName $featureName -All -NoRestart
                    if ($result.RestartNeeded) {
                        $needsReboot = $true
                    }
                }
                else {
                    Write-Muted "~ WindowsOptionalFeature/$featureName"
                    if ($feature.State -eq 'EnablePending') {
                        $needsReboot = $true
                    }
                }
            }

            if (-not (Test-WslAvailable)) {
                Update-Wsl
            }

            return $needsReboot
        }
        #endregion

        # ----------------------------------------------------------------------
        #region 4 Pre-dotfiles
        # ----------------------------------------------------------------------
        Invoke-Step 'Disable Windows ssh-agent' {
            $sshAgent = Get-Service -Name 'ssh-agent' -ErrorAction SilentlyContinue
            if ($sshAgent) {
                if ($sshAgent.Status -ne 'Stopped' -or $sshAgent.StartType -ne 'Disabled') {
                    Write-Green '- Service/ssh-agent (disable for Bitwarden SSH agent)'
                    if ($sshAgent.Status -ne 'Stopped') {
                        Stop-Service -Name 'ssh-agent' -Force
                    }
                    if ($sshAgent.StartType -ne 'Disabled') {
                        Set-Service -Name 'ssh-agent' -StartupType Disabled
                    }
                }
                else {
                    Write-Muted '~ Service/ssh-agent (disabled)'
                }
            }
        }

        if ($pendingReboot) {
            exit 3010
        }

        exit 0
    }
}

Invoke-Step 'Install WSL distros' {
    if (Test-WslAvailable) {
        @(
            'archlinux'
            'Ubuntu'
        ) | Install-WslDistro
    }
}
#endregion

# ---------------------------------------------------------------------------
#region 5 Dotfiles
# ---------------------------------------------------------------------------
try {
    $bwStatus = Invoke-Step 'Unlock Bitwarden' {
        $null = Wait-BitwardenSshAgent

        $status = Unlock-Bitwarden
        if ($status -eq 'Failed') {
            throw 'Bitwarden vault is locked; cannot apply dotfiles.'
        }

        return $status
    }
}
catch {
    exit 1
}

$chezmoiFailed = $false
try {
    Invoke-Step 'Sync dotfiles' {
        chezmoi git status *> $null
        if ($LASTEXITCODE -ne 0) {
            chezmoi init kumarchandresh --apply --force
        }
        else {
            chezmoi update --force
        }
        if ($LASTEXITCODE -ne 0) {
            throw 'Chezmoi failed to apply dotfiles.'
        }

        Restore-EnvPath
    }
}
catch {
    $chezmoiFailed = $true
}
finally {
    if ($bwStatus -eq 'Unlocked') {
        Lock-Bitwarden
    }
}

if ($chezmoiFailed) {
    exit 1
}

Invoke-Step 'Sync Scoop buckets' {
    $ScoopBuckets = @(
        [PSCustomObject]@{ Name = 'main' },
        [PSCustomObject]@{ Name = 'extras' },
        [PSCustomObject]@{ Name = 'versions' },
        [PSCustomObject]@{ Name = 'java' },
        [PSCustomObject]@{ Name = 'fonts'; Repo = 'https://github.com/kumarchandresh/scoop-fonts' }
    )

    if ("$(ssh -T -o StrictHostKeyChecking=accept-new git@github.com 2>&1)".Contains("You've successfully authenticated")) {
        $ScoopBuckets += [PSCustomObject]@{ Name = 'private'; Repo = 'git@github.com:kumarchandresh/scoop-private.git' }
    }
    $ScoopBuckets | Install-ScoopBucket
}
#endregion

# ---------------------------------------------------------------------------
#region 6 User pkgs
# ---------------------------------------------------------------------------
Invoke-Step 'Install Scoop packages' {
    @(
        # Command-line utilities
        'main/microsoft-coreutils'
        'main/sed'
        'main/gawk'
        'main/less'
        'main/fd'
        'main/fzf'
        'main/ripgrep'
        'main/zoxide'
        'main/bat'
        'main/delta'
        'main/tlrc'
        'extras/posh-git'
        'extras/terminal-icons'
        'fonts/SymbolsNerdFont'
    ) | Install-ScoopPackage

    if (Test-ScoopBucketInstalled private) {
        @(
            'private/MonoLisaCode'
        ) | Install-ScoopPackage
    }
}

Invoke-Step 'Bootstrap mise runtimes' {
    mise bootstrap --upgrade
}

Invoke-Step 'Install WinGet packages' {
    @(
        'Google.Antigravity'
        'Google.AntigravityCLI'
        'Google.AntigravityIDE'
        'Microsoft.VisualStudioCode'
        'LocalSend.LocalSend'
        'Obsidian.Obsidian'
        'dotPDN.PaintDotNet'
    ) | Install-WinGetPackage
}
#endregion