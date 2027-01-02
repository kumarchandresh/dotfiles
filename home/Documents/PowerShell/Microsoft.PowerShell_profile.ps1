[Console]::InputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

Import-Module -Force 'posh-git'
Import-Module -Force 'Terminal-Icons'
Import-Module -Force 'Utils'

Restore-EnvPath # Changes "Path" precedence

Invoke-Expression (&starship init powershell)

Invoke-Expression (&mise activate pwsh | Out-String)

Invoke-Expression (&zoxide init powershell | Out-String)

function cdf {
    param (
        [Parameter(ValueFromRemainingArguments)]
        [string[]]$Query
    )

    $fzfArgs = @('--height=40%', '--layout=reverse', '--border')
    if ($Query) {
        $fzfArgs += @('--query', ($Query -join ' '))
    }

    $path = fd --type=directory --follow | fzf @fzfArgs
    if (($LASTEXITCODE -eq 0) -and (Test-Path -PathType Container -LiteralPath $path)) {
        Set-Location -LiteralPath $path
    }
}

function zf {
    param (
        [Parameter(ValueFromRemainingArguments)]
        [string[]]$Query
    )

    $zoxideArgs = @('query', '--list')
    if ($PWD.Provider.Name -eq 'FileSystem') {
        $zoxideArgs += @('--exclude', $PWD.ProviderPath)
    }

    $fzfArgs = @('--height=40%', '--layout=reverse', '--border')
    if ($Query) {
        $fzfArgs += @('--query', ($Query -join ' '))
    }

    $path = zoxide @zoxideArgs | fzf @fzfArgs
    if (($LASTEXITCODE -eq 0) -and (Test-Path -PathType Container -LiteralPath $path)) {
        Set-Location -LiteralPath $path
    }
}

function which ($name) {
    $path = Get-Command $name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty Source

    if (-not $path) {
        return
    }

    $path = Format-Path $path -ForwardSlash

    if ($path -match '/mise/shims/') {
        $path = & mise which $name
    }
    elseif ($path -match '/scoop/shims/') {
        $path = & scoop which $name
    }

    if ($path) {
        Format-Path $path -CollapseHome -ForwardSlash
    }
}

function glog ($n = 10) {
    git log `
        --max-count=$n `
        --color=always `
        --date=short `
        --format='%C(yellow)%h %C(red)%ad %C(blue)%an%C(green)%d %C(reset)%s'
}
