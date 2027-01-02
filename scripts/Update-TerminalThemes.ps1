Import-Module -Force "$PSScriptRoot/../home/Documents/PowerShell/Modules/Utils"

$ThemesDataPath = "$PSScriptRoot/../home/.chezmoidata/terminal-themes.json"

$themes = @(
    @{
        Name      = 'catppuccin-frappe'
        SchemeUrl = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/frappe.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/frappeTheme.json'
    },
    @{
        Name      = 'catppuccin-latte'
        SchemeUrl = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/latte.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/latteTheme.json'
    },
    @{
        Name      = 'catppuccin-macchiato'
        SchemeUrl = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/macchiato.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/macchiatoTheme.json'
    },
    @{
        Name      = 'catppuccin-mocha'
        SchemeUrl = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/mocha.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/catppuccin/windows-terminal/refs/heads/main/mochaTheme.json'
    },
    @{
        Name      = 'rose-pine'
        SchemeUrl = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine.scheme.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine.theme.json'
    },
    @{
        Name      = 'rose-pine-dawn'
        SchemeUrl = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine-dawn.scheme.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine-dawn.theme.json'
    },
    @{
        Name      = 'rose-pine-moon'
        SchemeUrl = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine-moon.scheme.json'
        ThemeUrl  = 'https://raw.githubusercontent.com/rose-pine/windows-terminal/refs/heads/main/rose-pine-moon.theme.json'
    }
)

$existingData = if (Test-Path -Path $ThemesDataPath) {
    Get-Content -Path $ThemesDataPath -Raw | ConvertFrom-Json
}
else {
    [PSCustomObject]@{
        terminal = [PSCustomObject]@{
            schemes = @()
            themes  = @()
        }
    }
}

Write-Title ':: Update Windows Terminal Themes'

$fetchedSchemes = [System.Collections.Generic.List[object]]::new()
$fetchedThemes = [System.Collections.Generic.List[object]]::new()
$hasChanges = $false

foreach ($t in $themes) {
    try {
        $scheme = Invoke-RestMethod -Uri $t.SchemeUrl
        $theme = Invoke-RestMethod -Uri $t.ThemeUrl

        $fetchedSchemes.Add($scheme)
        $fetchedThemes.Add($theme)

        $existingScheme = $existingData.terminal.schemes | Where-Object { $_.name -eq $scheme.name }
        $existingTheme = $existingData.terminal.themes | Where-Object { $_.name -eq $theme.name }

        if ($existingScheme -and $existingTheme -and (Test-JsonEqual $existingScheme $scheme) -and (Test-JsonEqual $existingTheme $theme)) {
            Write-Muted "~ terminal/theme/$($t.Name)"
        }
        elseif ($existingScheme -or $existingTheme) {
            Write-Green "^ terminal/theme/$($t.Name)"
            $hasChanges = $true
        }
        else {
            Write-Green "+ terminal/theme/$($t.Name)"
            $hasChanges = $true
        }
    }
    catch {
        Write-Red "! terminal/theme/$($t.Name)"
    }
}

$updatedData = [ordered]@{
    terminal = [ordered]@{
        schemes = $fetchedSchemes
        themes  = $fetchedThemes
    }
}

if ($hasChanges -or (-not (Test-Path -Path $ThemesDataPath)) -or (-not (Test-JsonEqual (Get-Content -Path $ThemesDataPath -Raw) $updatedData))) {
    $parentDir = Split-Path -Path $ThemesDataPath -Parent
    if (-not (Test-Path -Path $parentDir)) {
        $null = New-Item -ItemType Directory -Path $parentDir -Force
    }
    $updatedData | ConvertTo-Json -Depth 10 | Set-Content -Path $ThemesDataPath -Encoding UTF8
}
