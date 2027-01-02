Import-Module "$PSScriptRoot/../Utils"

function Unlock-Bitwarden {
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    if (-not (Test-CommandAvailable bw)) {
        Write-Error 'Bitwarden CLI is not on PATH; aborted.' -Category NotInstalled
        return 'Failed'
    }

    :loop while ($true) {
        $retry = 'y'

        $bw = bw status | ConvertFrom-Json
        $exitCode = $LASTEXITCODE
        $status = $bw.status

        switch ($status) {
            'unauthenticated' {
                $sessionId = bw login --raw
                $exitCode = $LASTEXITCODE
                break
            }
            'locked' {
                $sessionId = bw unlock --raw
                $exitCode = $LASTEXITCODE
                break
            }
            'unlocked' {
                Write-Muted '~ bitwarden (already unlocked)'
                return 'AlreadyUnlocked'
            }
            default {
                throw "Uh, oh! What to do when status is '$status'?"
            }
        }

        if ($exitCode -eq 0) {
            Write-Green '+ bitwarden (unlocked)'
            $env:BW_SESSION = $sessionId
            return 'Unlocked'
        }
        else {
            Write-Red 'Failed to unlock Bitwarden'
            $choice = Read-Host 'Try again? (Y/n)'

            if ($choice.Length) {
                $retry = $choice.ToLower().Substring(0, 1)
            }
        }

        if ($retry -eq 'n') {
            return 'Failed'
        }
    }
}

function Lock-Bitwarden {
    [CmdletBinding()]
    param ()

    $env:BW_SESSION = $null
}

function Wait-BitwardenSshAgent {
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    if (-not (Test-CommandAvailable ssh-add)) {
        Write-Error 'OpenSSH ssh-add is not on PATH; aborted.' -Category NotInstalled
        return 'Failed'
    }

    $keys = @(ssh-add -L 2>$null)
    if ($LASTEXITCODE -eq 0 -and $keys.Count -gt 0) {
        Write-Muted '~ bitwarden/ssh-agent (ready)'
        return 'Ready'
    }

    if (-not (Get-Process -Name 'Bitwarden' -ErrorAction SilentlyContinue)) {
        $startApp = Get-StartApps -Name 'Bitwarden' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($startApp) {
            Start-Process "shell:AppsFolder\$($startApp.AppID)"
        }
    }

    Write-Yellow '! Sign in/unlock Bitwarden Desktop and enable: Settings > App Settings > Enable SSH agent.'

    while ($true) {
        $choice = Read-Host 'Press Enter when ready (or type "skip" to continue)'
        if ($choice.Trim().ToLowerInvariant() -eq 'skip') {
            Write-Yellow '! Skipped Bitwarden SSH agent.'
            return 'Skipped'
        }

        $output = @(ssh-add -L 2>&1)
        if ($LASTEXITCODE -eq 0 -and $output.Count -gt 0) {
            Write-Green '+ bitwarden/ssh-agent (ready)'
            return 'Ready'
        }

        $detail = ($output | Out-String).Trim()
        Write-Red "Bitwarden SSH agent is not ready$(if ($detail) { ": $detail" } else { '.' })"
    }
}
