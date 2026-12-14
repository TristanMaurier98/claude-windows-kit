# Met à jour le kit Claude Code : retélécharge le kit, refait la copie et la fusion des réglages,
# sans réinstaller les outils.
#   powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude-kit\update.ps1"
#   ... -Outils   met aussi à jour Git, WezTerm, Python (winget upgrade) et Claude Code
# CLAUDE_KIT_DRYRUN=1 : n'exécute rien. CLAUDE_KIT_SOURCE=<dossier> : kit local au lieu du ZIP.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Script interactif')]
param([switch]$Outils)

$ErrorActionPreference = 'Stop'
$rawInstall = 'https://raw.githubusercontent.com/TristanMaurier98/claude-windows-kit/main/install.ps1'
$userHome = $env:USERPROFILE
if ([string]::IsNullOrEmpty($userHome)) { $userHome = $HOME }

# La logique vit dans install.ps1. On prend la version la plus récente (celle du dépôt) pour que
# la mise à jour profite des corrections de l'installateur lui-même.
function Get-KitInstallerText {
    param([string]$LocalDir)
    if ($env:CLAUDE_KIT_SOURCE) {
        return [IO.File]::ReadAllText((Join-Path $env:CLAUDE_KIT_SOURCE 'install.ps1'), [Text.Encoding]::UTF8)
    }
    $local = Join-Path $LocalDir 'install.ps1'
    if ($env:CLAUDE_KIT_DRYRUN -eq '1') {
        Write-Host "    [simulation] télécharger $rawInstall (lecture de la copie locale à la place)" -ForegroundColor DarkGray
        return [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        return [string](Invoke-RestMethod -Uri $rawInstall -UseBasicParsing)
    }
    catch {
        Write-Host "    Téléchargement impossible ($($_.Exception.Message)) : utilisation de la copie locale." -ForegroundColor Yellow
        return [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
    }
}

$saved = @{
    Mode    = $env:CLAUDE_KIT_MODE
    Upgrade = $env:CLAUDE_KIT_UPGRADE_TOOLS
    NoMain  = $env:CLAUDE_KIT_NOMAIN
}
$previous = Get-Location
try {
    # Le dossier du kit va être réécrit : on n'y reste pas.
    Set-Location -LiteralPath $userHome
    $text = (Get-KitInstallerText -LocalDir $PSScriptRoot).TrimStart([char]0xFEFF)
    $env:CLAUDE_KIT_MODE = 'update'
    $env:CLAUDE_KIT_NOMAIN = $null
    if ($Outils) { $env:CLAUDE_KIT_UPGRADE_TOOLS = '1' }
    & ([scriptblock]::Create($text))
}
finally {
    $env:CLAUDE_KIT_MODE = $saved.Mode
    $env:CLAUDE_KIT_UPGRADE_TOOLS = $saved.Upgrade
    $env:CLAUDE_KIT_NOMAIN = $saved.NoMain
    Set-Location -LiteralPath $previous.Path -ErrorAction SilentlyContinue
}
