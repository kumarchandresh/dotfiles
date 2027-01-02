Import-Module -Force 'Terminal-Icons'
Import-Module -Force 'Utils'

Restore-EnvPath

Invoke-Expression (&starship init powershell)

Invoke-Expression (&mise activate pwsh | Out-String)
