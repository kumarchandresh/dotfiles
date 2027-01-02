Import-Module "$PSScriptRoot/../Utils"

#region winget-ps backend
if ($PSEdition -eq 'Core') {
    Import-Module 'Microsoft.WinGet.Client'

    function Test-WinGetPackageInstalled {
        [CmdletBinding()]
        [OutputType([bool])]
        param (
            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source = 'winget'
        )

        $params = @{
            Id          = $Id
            MatchOption = 'Equals'
        }
        if (-not [string]::IsNullOrEmpty($Source)) {
            $params['Source'] = $Source
        }

        return [bool](Get-WinGetPackage @params)
    }

    function Get-WinGetPackageState {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source = 'winget'
        )

        $params = @{
            Id          = $Id
            MatchOption = 'Equals'
        }
        if (-not [string]::IsNullOrEmpty($Source)) {
            $params['Source'] = $Source
        }

        $pkg = Get-WinGetPackage @params
        return [PSCustomObject]@{
            Installed       = [bool]$pkg
            UpdateAvailable = [bool]($pkg -and $pkg.IsUpdateAvailable)
        }
    }

    function Invoke-WinGetAction {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory)]
            [ValidateSet('Install', 'Upgrade')]
            [string]$Action,

            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source,

            [Parameter()]
            [string]$Location,

            [Parameter()]
            [string]$InstallerType,

            [Parameter()]
            [string]$Custom,

            [Parameter()]
            [switch]$Global,

            [Parameter()]
            [switch]$Interactive,

            [Parameter()]
            [switch]$Force
        )

        $verb = if ($Action -eq 'Upgrade') { 'Update' } else { 'Install' }
        $cmdletParams = [ordered]@{
            Id          = $Id
            MatchOption = 'Equals'
            Scope       = if ($Global) { 'System' } else { 'User' }
        }

        if (-not [string]::IsNullOrEmpty($Source)) {
            $cmdletParams['Source'] = $Source
        }
        if (-not [string]::IsNullOrEmpty($Location)) {
            $cmdletParams['Location'] = $Location
        }
        if (-not [string]::IsNullOrEmpty($InstallerType)) {
            $cmdletParams['InstallerType'] = $InstallerType
        }
        if ($Interactive) {
            $cmdletParams['Mode'] = 'Interactive'
        }
        if (-not [string]::IsNullOrEmpty($Custom)) {
            $cmdletParams['Custom'] = $Custom
        }
        if ($Force) {
            $cmdletParams['Force'] = $true
        }

        $displayArgs = ($cmdletParams.GetEnumerator() | ForEach-Object {
                if ($_.Value -is [bool] -or $_.Value -is [System.Management.Automation.SwitchParameter]) {
                    if ($_.Value) { "-$($_.Key)" }
                }
                elseif ($_.Value -is [string] -and $_.Value -match '\s') {
                    if ($_.Value.Contains('"')) { "-$($_.Key) '$($_.Value)'" } else { "-$($_.Key) `"$($_.Value)`"" }
                }
                else {
                    "-$($_.Key) $($_.Value)"
                }
            }) -join ' '

        Write-Muted "$([char]0x203A) $verb-WinGetPackage $displayArgs"
        & "Microsoft.WinGet.Client\$verb-WinGetPackage" @cmdletParams | Out-Host
    }
}
#endregion
#region winget.exe backend
else {
    function Test-WinGetPackageInstalled {
        [CmdletBinding()]
        [OutputType([bool])]
        param (
            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source = 'winget'
        )

        $cliArgs = @('list', '--exact', '--id', $Id, '--accept-source-agreements')
        if (-not [string]::IsNullOrEmpty($Source)) {
            $cliArgs += @('--source', $Source)
        }

        & winget @cliArgs *>$null
        return ($LASTEXITCODE -eq 0)
    }

    function Test-WinGetPackageUpdateAvailable {
        [CmdletBinding()]
        [OutputType([bool])]
        param (
            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source = 'winget'
        )

        $cliArgs = @('list', '--exact', '--id', $Id, '--upgrade-available', '--accept-source-agreements')
        if (-not [string]::IsNullOrEmpty($Source)) {
            $cliArgs += @('--source', $Source)
        }

        $output = & winget @cliArgs 2>$null | Out-String
        return [bool]($output -match '\d+ upgrades? available')
    }

    function Get-WinGetPackageState {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source = 'winget'
        )

        $params = @{ Id = $Id }
        if (-not [string]::IsNullOrEmpty($Source)) {
            $params['Source'] = $Source
        }

        $installed = Test-WinGetPackageInstalled @params
        $updateAvailable = if ($installed) { Test-WinGetPackageUpdateAvailable @params } else { $false }

        return [PSCustomObject]@{
            Installed       = $installed
            UpdateAvailable = $updateAvailable
        }
    }

    function Invoke-WinGetAction {
        [CmdletBinding()]
        param (
            [Parameter(Mandatory)]
            [ValidateSet('Install', 'Upgrade')]
            [string]$Action,

            [Parameter(Mandatory)]
            [string]$Id,

            [Parameter()]
            [string]$Source,

            [Parameter()]
            [string]$Location,

            [Parameter()]
            [string]$InstallerType,

            [Parameter()]
            [string]$Custom,

            [Parameter()]
            [switch]$Global,

            [Parameter()]
            [switch]$Interactive,

            [Parameter()]
            [switch]$Force
        )

        $verb = $Action.ToLowerInvariant()
        $scope = if ($Global) { 'machine' } else { 'user' }

        $cliArgs = @('--exact', '--id', $Id, '--scope', $scope, '--accept-source-agreements', '--accept-package-agreements')
        if (-not [string]::IsNullOrEmpty($Source)) {
            $cliArgs += @('--source', $Source)
        }
        if (-not [string]::IsNullOrEmpty($Location)) {
            $cliArgs += @('--location', $Location)
        }
        if (-not [string]::IsNullOrEmpty($InstallerType)) {
            $cliArgs += @('--installer-type', $InstallerType)
        }
        $cliArgs += if ($Interactive) { '--interactive' } else { '--disable-interactivity' }
        if (-not [string]::IsNullOrEmpty($Custom)) {
            $cliArgs += @('--custom', $Custom)
        }
        if ($Force) {
            $cliArgs += '--force'
        }

        $displayArgs = ($cliArgs | ForEach-Object {
                if ($_ -match '\s') {
                    if ($_.Contains('"')) { "'$_'" } else { "`"$_`"" }
                }
                else {
                    $_
                }
            }) -join ' '

        Write-Muted "$([char]0x203A) winget $verb $displayArgs"
        & winget $verb @cliArgs | Out-Host
    }
}
#endregion

#region Shared helpers
function Get-WinGetCustomOption {
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]$Id
    )

    $customInf = Join-Path $PSScriptRoot "InstallerOptions/$Id.custom.inf"
    $customTxt = Join-Path $PSScriptRoot "InstallerOptions/$Id.custom.txt"

    if (Test-Path $customInf) {
        return "/LOADINF=`"$customInf`""
    }
    if (Test-Path $customTxt) {
        $content = (Get-Content -Path $customTxt) -join ' '
        return [System.Environment]::ExpandEnvironmentVariables($content)
    }

    return $null
}

function Get-WinGetInstallerType {
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]$Id,

        [Parameter()]
        [string]$InstallerType,

        [Parameter()]
        [string]$Source = 'winget',

        [Parameter()]
        [switch]$Global
    )

    if (-not [string]::IsNullOrEmpty($InstallerType)) {
        return $InstallerType.ToLowerInvariant()
    }
    if (Test-Path (Join-Path $PSScriptRoot "InstallerOptions/$Id.custom.inf")) {
        return 'inno'
    }
    if (Test-Path (Join-Path $PSScriptRoot "InstallerOptions/$Id.custom.txt")) {
        return 'wix'
    }

    $cliScope = if ($Global) { 'machine' } else { 'user' }
    $cliArgs = @('--exact', '--id', $Id, '--scope', $cliScope, '--accept-source-agreements', '--disable-interactivity')
    if (-not [string]::IsNullOrEmpty($Source)) {
        $cliArgs += @('--source', $Source)
    }

    $info = & winget show @cliArgs 2>$null | Out-String
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($info) -or $info -match 'No package found') {
        Write-Red "Package '$Id' not found."
        return $null
    }
    if ($info -match 'Installer\s*Type:\s+(.*)') {
        return $matches[1].Trim().ToLowerInvariant()
    }

    return $null
}
#endregion

#region Public functions
function Install-WinGetPackage {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName, Position = 0)]
        [string]$Id,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$InstallerType,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Location,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Source = 'winget',

        [Parameter(ValueFromPipelineByPropertyName)]
        [switch]$Global
    )

    process {
        # 1. Check state and decide action
        $state = Get-WinGetPackageState -Id $Id -Source $Source
        if ($state.Installed -and (-not $state.UpdateAvailable)) {
            Write-Muted "~ winget/$Id"
            return
        }

        $action = if ($state.Installed) { 'Upgrade' } else { 'Install' }

        # 2. Load implicit custom installer options
        $custom = Get-WinGetCustomOption -Id $Id

        # 3. Execute
        if ($action -eq 'Upgrade') {
            Write-Green "^ winget/$Id"
        }
        else {
            Write-Green "+ winget/$Id"
        }

        Invoke-WinGetAction `
            -Action $action `
            -Id $Id `
            -Source $Source `
            -Location $Location `
            -InstallerType $InstallerType `
            -Custom $custom `
            -Global:$Global
    }
}

function Save-WinGetInstallerOptions {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName, Position = 0)]
        [string]$Id,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$InstallerType,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Location,

        [Parameter(ValueFromPipelineByPropertyName)]
        [string]$Source = 'winget',

        [Parameter(ValueFromPipelineByPropertyName)]
        [switch]$Global
    )

    process {
        $type = Get-WinGetInstallerType -Id $Id -InstallerType $InstallerType -Source $Source -Global:$Global

        $ext = switch ($type) {
            'inno' { '.inf' }
            { $_ -in @('wix', 'burn') } { '.txt' }
            default { $null }
        }

        if (-not $ext) {
            $typeMsg = if ($type) { $type } else { 'unknown' }
            Write-Red "Saving config is not supported for installer type: $typeMsg"
            return
        }

        $targetFile = Join-Path $PSScriptRoot "InstallerOptions/$Id.custom$ext"
        $targetDir = Split-Path -Path $targetFile -Parent
        if ($targetDir -and -not (Test-Path $targetDir)) {
            $null = New-Item -ItemType Directory -Path $targetDir -Force
        }

        $custom = switch ($type) {
            'inno' {
                "/SAVEINF=`"$targetFile`""
            }
            { $_ -in @('wix', 'burn') } {
                $logDir = Join-Path $env:TEMP 'Logs'
                if (-not (Test-Path $logDir)) {
                    $null = New-Item -ItemType Directory -Path $logDir -Force
                }
                "/log `"$logDir\$Id.log`""
            }
        }

        $installed = Test-WinGetPackageInstalled -Id $Id -Source $Source

        Write-Green "+ winget/$Id"
        Invoke-WinGetAction `
            -Action Install `
            -Id $Id `
            -Source $Source `
            -Location $Location `
            -InstallerType $InstallerType `
            -Custom $custom `
            -Global:$Global `
            -Interactive `
            -Force:$installed
    }
}
#endregion

Export-ModuleMember -Function Test-WinGetPackageInstalled, Install-WinGetPackage, Save-WinGetInstallerOptions
