Import-Module -Force 'Terminal-Icons'

Invoke-Expression (&starship init powershell)

Invoke-Expression (&mise activate pwsh | Out-String)
