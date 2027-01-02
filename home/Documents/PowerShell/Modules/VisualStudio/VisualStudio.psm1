Import-Module "$PSScriptRoot/../Utils"

$script:VsInstallerDir = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
$script:VsWhereExe = Join-Path $script:VsInstallerDir 'vswhere.exe'
$script:VsSetupExe = Join-Path $script:VsInstallerDir 'setup.exe'
$script:BuildToolsProductId = 'Microsoft.VisualStudio.Product.BuildTools'

function Get-VisualStudioBuildToolsPath {
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()]
        [string[]]$Requires
    )

    if (-not (Test-Path $script:VsWhereExe)) {
        return $null
    }

    $argsList = @('-all', '-products', $script:BuildToolsProductId, '-latest', '-property', 'installationPath')
    if ($Requires) {
        $argsList += @('-requires') + $Requires
    }

    $path = (& $script:VsWhereExe @argsList 2>$null | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($path)) {
        return $null
    }

    return $path.Trim()
}

function Install-VisualStudioWorkload {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline, Position = 0)]
        [string[]]$Id,

        [Parameter()]
        [switch]$IncludeRecommended
    )

    begin {
        $installPath = Get-VisualStudioBuildToolsPath
        $missing = [System.Collections.Generic.List[string]]::new()
    }

    process {
        if (-not $installPath) {
            return
        }

        foreach ($workloadId in $Id) {
            if (Get-VisualStudioBuildToolsPath -Requires $workloadId) {
                Write-Muted "~ vs/$workloadId"
            }
            else {
                $missing.Add($workloadId)
            }
        }
    }

    end {
        if (-not $installPath) {
            Write-Red 'Visual Studio Build Tools is not installed.'
            return
        }

        if ($missing.Count -eq 0) {
            return
        }

        $arguments = @('modify', '--installPath', "`"$installPath`"", '--passive', '--norestart')
        foreach ($workloadId in $missing) {
            Write-Green "+ vs/$workloadId"
            $arguments += @('--add', $workloadId)
        }
        if ($IncludeRecommended) {
            $arguments += '--includeRecommended'
        }

        $stdoutLog = [IO.Path]::GetTempFileName()
        $stderrLog = [IO.Path]::GetTempFileName()

        try {
            Write-Muted "$([char]0x203A) `"$script:VsSetupExe`" $($arguments -join ' ')"
            $proc = Start-Process -FilePath $script:VsSetupExe `
                -ArgumentList $arguments `
                -Wait `
                -PassThru `
                -RedirectStandardOutput $stdoutLog `
                -RedirectStandardError $stderrLog

            if ($proc.ExitCode -notin @(0, 3010)) {
                Write-Red "Visual Studio setup failed with exit code $($proc.ExitCode)."
                foreach ($log in @($stdoutLog, $stderrLog)) {
                    if (Test-Path $log) {
                        $content = Get-Content -Path $log -Raw
                        if (-not [string]::IsNullOrWhiteSpace($content)) {
                            $content.Trim() | Out-Host
                        }
                    }
                }
            }
        }
        finally {
            Remove-Item -Path $stdoutLog, $stderrLog -Force -ErrorAction SilentlyContinue
        }
    }
}

Export-ModuleMember -Function Get-VisualStudioBuildToolsPath, Install-VisualStudioWorkload
