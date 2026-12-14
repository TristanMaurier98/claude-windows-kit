# Désinstalle le kit Claude Code : retire ce que le kit a posé, rien d'autre.
#   powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude-kit\uninstall.ps1"
#
# Retire : le dossier du kit (%USERPROFILE%\.claude-kit), %USERPROFILE%\.wezterm.lua, les skills et
# agents copiés par le kit, les réglages du kit dans settings.json en rétablissant les valeurs d'avant
# le kit (ou restaure la sauvegarde d'avant le kit, au choix), le raccourci Bureau, CLAUDE_CODE_GIT_BASH_PATH s'il a été posé par le kit.
# Ne touche jamais : %USERPROFILE%\Claude (ton travail), tes propres skills et agents, CLAUDE.md,
# ni les outils (Claude Code, Git, WezTerm, Python) : leurs commandes de désinstallation s'affichent.
#
#   -Oui                    ne demande pas de confirmation
#   -Reglages Retirer       retire ce que le kit a ajouté, rétablit ce qu'il a remplacé (par défaut)
#   -Reglages Restaurer     restaure la sauvegarde de settings.json d'avant le kit
#   -Reglages Garder        ne touche pas à settings.json
# CLAUDE_KIT_DRYRUN=1 : affiche ce qui serait fait, sans rien modifier.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Script interactif')]
param(
    [switch]$Oui,
    [ValidateSet('', 'Retirer', 'Restaurer', 'Garder')][string]$Reglages = ''
)

$ErrorActionPreference = 'Stop'
$userHome = $env:USERPROFILE
if ([string]::IsNullOrEmpty($userHome)) { $userHome = $HOME }
$kitDir = Join-Path $userHome '.claude-kit'
$stateDir = Join-Path $kitDir 'state'
$claudeDir = Join-Path $userHome '.claude'
$settingsPath = Join-Path $claudeDir 'settings.json'
$dryRun = ($env:CLAUDE_KIT_DRYRUN -eq '1')
$isWin = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)

function Write-Step { param([string]$Message) Write-Host ''; Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Info { param([string]$Message) Write-Host "    $Message" }

# Supprime un chemin, ou dit ce qui serait supprimé en simulation.
function Remove-KitPath {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if ($dryRun) { Write-Host "    [simulation] supprimer $Path" -ForegroundColor DarkGray; return }
    if ($PSCmdlet.ShouldProcess($Path, 'Supprimer')) {
        Remove-Item -LiteralPath $Path -Recurse -Force
        Write-Info "Supprimé : $Path"
    }
}

function Read-Manifest {
    param([string]$Name)
    $p = Join-Path $stateDir $Name
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    return @([IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) -split "`r?`n" | Where-Object { $_ -and $_ -notmatch '[\\/]' -and $_ -ne '..' })
}

if (-not (Test-Path -LiteralPath $kitDir)) {
    Write-Host "Le kit n'est pas installé ($kitDir absent)."
    return
}

Write-Host 'Désinstallation du kit Claude Code' -ForegroundColor Magenta
if ($dryRun) { Write-Host '(simulation : rien ne sera modifié)' -ForegroundColor DarkGray }
if (-not $Oui -and -not $dryRun) {
    $answer = Read-Host 'Retirer le kit ? Ton dossier Claude et tes propres skills restent. (o/N)'
    if ($answer -notmatch '^(o|oui|y|yes)$') { Write-Host 'Rien n''a été modifié.'; return }
}

Set-Location -LiteralPath $userHome

# Fonctions de fusion partagées avec install.ps1 (chargées sans lancer l'installation).
$installer = Join-Path $kitDir 'install.ps1'
$savedNoMain = $env:CLAUDE_KIT_NOMAIN
$env:CLAUDE_KIT_NOMAIN = '1'
try { . ([scriptblock]::Create([IO.File]::ReadAllText($installer, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF))) }
finally { $env:CLAUDE_KIT_NOMAIN = $savedNoMain }

# ─── Réglages ──────────────────────────────────────────────────────────────
Write-Step 'Réglages Claude Code (settings.json)'
# Registre de la fusion : valeurs remplacées et entrées ajoutées par le kit (install.ps1).
$record = Read-KitRecord (Join-Path $stateDir 'kit-origine.json')
$beforeFile = Join-Path $stateDir 'settings-backup-avant-kit.txt'
$beforeBackup = $null
if (Test-Path -LiteralPath $beforeFile) {
    $beforeBackup = [IO.File]::ReadAllText($beforeFile, [Text.Encoding]::UTF8).Trim()
    if (-not (Test-Path -LiteralPath $beforeBackup)) { $beforeBackup = $null }
}
if (-not (Test-Path -LiteralPath $settingsPath)) {
    Write-Info 'Pas de settings.json : rien à faire.'
}
else {
    $choice = $Reglages
    if (-not $choice) {
        if ($Oui -or $dryRun) { $choice = 'Retirer' }
        else {
            Write-Info "1. Retirer les réglages du kit et rétablir tes valeurs d'avant (conseillé)"
            if ($beforeBackup) { Write-Info "2. Restaurer la sauvegarde d'avant le kit ($beforeBackup)" }
            Write-Info '3. Ne pas toucher à settings.json'
            $n = Read-Host 'Ton choix (1)'
            switch ($n) {
                '2' { $choice = 'Restaurer' }
                '3' { $choice = 'Garder' }
                default { $choice = 'Retirer' }
            }
        }
    }
    if ($choice -eq 'Restaurer' -and -not $beforeBackup) {
        Write-Info "Aucune sauvegarde d'avant le kit : les réglages du kit sont retirés à la place."
        $choice = 'Retirer'
    }
    $bak = "$settingsPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    if ($choice -eq 'Garder') {
        Write-Info 'settings.json laissé tel quel.'
    }
    elseif ($dryRun) {
        Write-Host "    [simulation] sauvegarder $settingsPath puis : $choice" -ForegroundColor DarkGray
    }
    elseif ($choice -eq 'Restaurer') {
        Copy-Item -LiteralPath $settingsPath -Destination $bak -Force
        Copy-Item -LiteralPath $beforeBackup -Destination $settingsPath -Force
        Write-Info "Sauvegarde d'avant le kit restaurée (l'actuel est gardé dans $bak)."
    }
    elseif ($null -ne $record) {
        Copy-Item -LiteralPath $settingsPath -Destination $bak -Force
        $user = ConvertFrom-KitJson (Read-KitTextFile $settingsPath)
        $clean = Undo-KitSetting -User $user -Record $record
        Write-KitTextFile $settingsPath (ConvertTo-KitJson $clean)
        Write-Info "Réglages du kit retirés, valeurs d'avant le kit rétablies (sauvegarde : $bak)."
    }
    else {
        Write-Info 'Le kit ne sait pas quels réglages il a posés (state\kit-origine.json absent ou illisible) : settings.json laissé tel quel.'
    }
}

# ─── Skills et agents du kit ──────────────────────────────────────────────
Write-Step 'Skills et agents copiés par le kit'
foreach ($name in Read-Manifest 'installed-skills.txt') { Remove-KitPath (Join-Path (Join-Path $claudeDir 'skills') $name) }
foreach ($name in Read-Manifest 'installed-agents.txt') { Remove-KitPath (Join-Path (Join-Path $claudeDir 'agents') $name) }
Write-Info 'Tes propres skills et agents sont conservés.'

# ─── WezTerm, raccourci, variable d'environnement ─────────────────────────
Write-Step 'WezTerm et raccourci'
$wezLua = Join-Path $userHome '.wezterm.lua'
if ((Test-Path -LiteralPath $wezLua) -and ([IO.File]::ReadAllText($wezLua) -match 'claude-windows-kit')) { Remove-KitPath $wezLua }
if ($isWin) {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Claude.lnk'
    if (Test-Path -LiteralPath $lnk) {
        $target = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk).TargetPath
        if ($target -match 'wezterm') { Remove-KitPath $lnk }
    }
    $gitBashFile = Join-Path $stateDir 'git-bash-path-set.txt'
    if (Test-Path -LiteralPath $gitBashFile) {
        $set = [IO.File]::ReadAllText($gitBashFile).Trim()
        if ([Environment]::GetEnvironmentVariable('CLAUDE_CODE_GIT_BASH_PATH', 'User') -eq $set) {
            if ($dryRun) { Write-Host '    [simulation] retirer CLAUDE_CODE_GIT_BASH_PATH' -ForegroundColor DarkGray }
            else { [Environment]::SetEnvironmentVariable('CLAUDE_CODE_GIT_BASH_PATH', $null, 'User'); Write-Info 'CLAUDE_CODE_GIT_BASH_PATH retiré.' }
        }
    }
}

# ─── Dossier du kit ───────────────────────────────────────────────────────
Write-Step "Dossier du kit $kitDir"
Remove-KitPath $kitDir

Write-Step 'Terminé.'
Write-Info "Conservés : $(Join-Path $userHome 'Claude'), $(Join-Path $claudeDir 'CLAUDE.md'), tes skills et agents, les plugins."
Write-Info 'Pour retirer aussi les outils (facultatif), dans PowerShell :'
Write-Info '  taskkill /IM wezterm-mux-server.exe /F     (arrête les sessions WezTerm en arrière-plan)'
Write-Info '  winget uninstall --id wez.wezterm -e'
Write-Info '  winget uninstall --id Python.Python.3.13 -e'
Write-Info '  winget uninstall --id Git.Git -e'
Write-Info '  Remove-Item "$env:USERPROFILE\.local\bin\claude.exe"; Remove-Item -Recurse "$env:USERPROFILE\.local\share\claude"'
