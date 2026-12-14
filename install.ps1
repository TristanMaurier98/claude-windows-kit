# Kit Claude Code pour Windows : installation, relançable sans risque.
#
#   irm https://raw.githubusercontent.com/TristanMaurier98/claude-windows-kit/main/install.ps1 | iex
#
# Ce script tourne dans Windows PowerShell 5.1 (et pwsh 7). Lancé par `iex`, il ne reçoit aucun
# paramètre : tout passe par des variables d'environnement.
#   CLAUDE_KIT_DRYRUN=1        n'exécute rien, affiche ce qui serait fait (marche sous pwsh macOS)
#   CLAUDE_KIT_MODE=update     mise à jour : copie et fusion seulement (utilisé par update.ps1)
#   CLAUDE_KIT_UPGRADE_TOOLS=1 avec le mode update : winget upgrade des outils et `claude update`
#   CLAUDE_KIT_SOURCE=<dossier> copie le kit depuis ce dossier au lieu de télécharger le ZIP
#   CLAUDE_KIT_SKIP_TOOLS=1    saute la vérification de Windows et l'installation des outils (tests)
#   CLAUDE_KIT_NO_LAUNCH=1     ne lance pas WezTerm à la fin
#   CLAUDE_KIT_NOMAIN=1        charge les fonctions sans rien lancer (tests Pester)
#
# Encodage : UTF-8 SANS BOM, exception voulue à la règle des .ps1 du kit. `irm` garde le BOM dans
# le texte et `iex` le lit alors comme une commande inconnue. Ce fichier n'est donc jamais lancé
# par `-File` sous 5.1 : update.ps1 et uninstall.ps1 le lisent en UTF-8 et l'exécutent en bloc.

$script:KitZipUrl = 'https://github.com/TristanMaurier98/claude-windows-kit/archive/refs/heads/main.zip'
$script:ClaudeInstallerUrl = 'https://claude.ai/install.ps1'
# Clés de settings dont les listes sont réunies (utilisateur + kit) au lieu d'être remplacées ;
# les listes de hooks.<Événement> le sont aussi (Test-KitUnionPath).
$script:KitUnionPaths = @('permissions.allow', 'permissions.deny', 'permissions.ask')

# ─── Affichage ────────────────────────────────────────────────────────────

function Write-KitStep {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Installateur interactif')]
    param([string]$Message)
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-KitInfo {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Installateur interactif')]
    param([string]$Message)
    Write-Host "    $Message"
}

function Write-KitWarn {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Installateur interactif')]
    param([string]$Message)
    Write-Host "    ATTENTION : $Message" -ForegroundColor Yellow
}

function Write-KitDry {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Installateur interactif')]
    param([string]$Message)
    Write-Host "    [simulation] $Message" -ForegroundColor DarkGray
}

# ─── Utilitaires ──────────────────────────────────────────────────────────

function Test-KitWindows {
    return ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
}

function Join-KitPath {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Part)
    return [IO.Path]::Combine([string[]]$Part)
}

function Get-KitContext {
    $userHome = $env:USERPROFILE
    if ([string]::IsNullOrEmpty($userHome)) { $userHome = $HOME }
    $kitDir = Join-KitPath $userHome '.claude-kit'
    $mode = 'install'
    if ($env:CLAUDE_KIT_MODE -eq 'update') { $mode = 'update' }
    return @{
        Home         = $userHome
        KitDir       = $kitDir
        StateDir     = Join-KitPath $kitDir 'state'
        ClaudeDir    = Join-KitPath $userHome '.claude'
        WorkDir      = Join-KitPath $userHome 'Claude'
        Mode         = $mode
        DryRun       = ($env:CLAUDE_KIT_DRYRUN -eq '1')
        SkipTools    = ($env:CLAUDE_KIT_SKIP_TOOLS -eq '1')
        NoLaunch     = ($env:CLAUDE_KIT_NO_LAUNCH -eq '1')
        UpgradeTools = ($env:CLAUDE_KIT_UPGRADE_TOOLS -eq '1')
        Source       = $env:CLAUDE_KIT_SOURCE
        IsWindows    = (Test-KitWindows)
    }
}

# Écrit un fichier texte en UTF-8 sans BOM (Claude Code lit settings.json avec un parseur JSON
# strict : un BOM le casserait).
function Write-KitTextFile {
    param([string]$Path, [string]$Content)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    [IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding $false))
}

function Read-KitTextFile {
    param([string]$Path)
    return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}

# Lance un programme externe et rend son code de sortie et sa sortie (stderr compris), sans que
# Windows PowerShell 5.1 transforme le stderr en erreur bloquante.
function Invoke-KitNative {
    param([string]$FilePath, [string[]]$ArgumentList)
    $ErrorActionPreference = 'Continue'
    $output = & $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" }
    return @{ Code = $LASTEXITCODE; Output = ($output -join "`n") }
}

# Quote les arguments pour Start-Process (5.1 les joint par des espaces sans guillemets).
function Join-KitArgument {
    param([string[]]$ArgumentList)
    $quoted = foreach ($a in $ArgumentList) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    return ($quoted -join ' ')
}

# ─── PATH ─────────────────────────────────────────────────────────────────

function Sync-KitSessionPath {
    param($Context)
    if (-not $Context.IsWindows) { return }
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = [Environment]::ExpandEnvironmentVariables(($machine, $user) -join ';')
}

# Ajoute un dossier au PATH utilisateur en gardant le type REG_EXPAND_SZ des entrées existantes.
function Add-KitUserPath {
    param($Context, [string]$Directory)
    if (-not $Context.IsWindows) { return }
    $key = Get-Item -Path 'HKCU:\Environment'
    $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $entries = @($raw -split ';' | Where-Object { $_ })
    foreach ($e in $entries) {
        if ([Environment]::ExpandEnvironmentVariables($e).TrimEnd('\') -ieq $Directory.TrimEnd('\')) { return }
    }
    if ($Context.DryRun) { Write-KitDry "ajouter $Directory au PATH utilisateur"; return }
    $new = (@($entries) + $Directory) -join ';'
    Set-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value $new -Type ExpandString
    # Prévient l'Explorateur que l'environnement a changé (les nouvelles fenêtres verront le PATH).
    [Environment]::SetEnvironmentVariable('CLAUDE_KIT_PATH_REFRESH', '1', 'User')
    [Environment]::SetEnvironmentVariable('CLAUDE_KIT_PATH_REFRESH', $null, 'User')
    Write-KitInfo "$Directory ajouté au PATH utilisateur."
}

# ─── Prérequis ────────────────────────────────────────────────────────────

function Test-KitPrerequisite {
    param($Context)
    Write-KitStep 'Vérification de Windows et de winget'
    if (-not $Context.IsWindows) {
        if ($Context.DryRun) { Write-KitDry 'pas sous Windows : vérifications simulées'; return $true }
        Write-KitWarn "Ce kit est fait pour Windows 10 (1809 ou plus) ou Windows 11."
        return $false
    }
    $v = [Environment]::OSVersion.Version
    if ($v.Major -lt 10 -or ($v.Major -eq 10 -and $v.Build -lt 17763)) {
        Write-KitWarn "Windows $v est trop ancien : il faut Windows 10 version 1809 (build 17763) ou Windows 11."
        return $false
    }
    $name = 'Windows 10'
    if ($v.Build -ge 22000) { $name = 'Windows 11' }
    Write-KitInfo "$name (build $($v.Build)) : OK."
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-KitWarn "winget est absent. Installe « Programme d'installation d'application » (App Installer) depuis le Microsoft Store, puis relance la commande d'installation."
        if (-not $Context.DryRun) { Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' }
        return $false
    }
    Write-KitInfo 'winget : OK.'
    return $true
}

# ─── Outils ───────────────────────────────────────────────────────────────

function Find-KitGit {
    $cmd = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
            (Join-KitPath ([string]$env:ProgramFiles) 'Git' 'cmd' 'git.exe'),
            (Join-KitPath ([string]$env:LOCALAPPDATA) 'Programs' 'Git' 'cmd' 'git.exe'))) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Find-KitWezTerm {
    foreach ($p in @(
            (Join-KitPath ([string]$env:ProgramFiles) 'WezTerm' 'wezterm-gui.exe'),
            (Join-KitPath ([string]$env:LOCALAPPDATA) 'Programs' 'WezTerm' 'wezterm-gui.exe'))) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $cmd = Get-Command wezterm-gui.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Find-KitPython {
    $cmd = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    # Lanceur py posé par l'installeur python.org (par utilisateur, ou pour la machine), même si
    # le PATH de cette fenêtre ne le voit pas encore.
    foreach ($p in @(
            (Join-KitPath ([string]$env:LOCALAPPDATA) 'Programs' 'Python' 'Launcher' 'py.exe'),
            (Join-KitPath ([string]$env:SystemRoot) 'py.exe'))) {
        if ((Split-Path -IsAbsolute $p) -and (Test-Path -LiteralPath $p)) { return $p }
    }
    return $null
}

function Find-KitClaude {
    param($Context)
    $p = Join-KitPath $Context.Home '.local' 'bin' 'claude.exe'
    if (Test-Path -LiteralPath $p) { return $p }
    $cmd = Get-Command claude -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Find-KitPowerShell {
    $cmd = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return 'powershell.exe'
}

function Install-KitWingetPackage {
    param($Context, [string]$Id, [string]$Name)
    $common = @('--id', $Id, '--exact', '--silent', '--accept-source-agreements', '--accept-package-agreements')
    if ($Context.DryRun) { Write-KitDry "winget install $($common -join ' ') --scope user"; return $true }
    Write-KitInfo "Installation de $Name par winget (quelques minutes)..."
    $r = Invoke-KitNative 'winget' (@('install') + $common + @('--scope', 'user'))
    # -1978335216 = aucun installeur « utilisateur » : on réessaie pour toute la machine (Windows
    # peut alors demander une confirmation administrateur).
    if ($r.Code -eq -1978335216) {
        Write-KitInfo "$Name ne s'installe pas pour un seul utilisateur : installation pour la machine."
        $r = Invoke-KitNative 'winget' (@('install') + $common)
    }
    # 0 = installé ; -1978335135 et -1978334963 = déjà installé.
    if ($r.Code -eq 0 -or $r.Code -eq -1978335135 -or $r.Code -eq -1978334963) {
        Write-KitInfo "$Name : installé."
        return $true
    }
    Write-KitWarn "winget n'a pas pu installer $Name (code $($r.Code)). Détail :"
    Write-KitInfo $r.Output
    return $false
}

function Install-KitTool {
    param($Context)
    Write-KitStep 'Outils : Git for Windows, WezTerm, Python 3'
    $tools = @(
        @{ Id = 'Git.Git'; Name = 'Git for Windows'; Find = { Find-KitGit } },
        @{ Id = 'wez.wezterm'; Name = 'WezTerm'; Find = { Find-KitWezTerm } },
        @{ Id = 'Python.Python.3.13'; Name = 'Python 3'; Find = { Find-KitPython } }
    )
    foreach ($t in $tools) {
        $found = & $t.Find
        if ($found) { Write-KitInfo "$($t.Name) : déjà présent ($found)."; continue }
        [void](Install-KitWingetPackage $Context $t.Id $t.Name)
        Sync-KitSessionPath $Context
    }
    Register-KitGitBash $Context
}

# Claude Code trouve Git Bash tout seul s'il est à l'emplacement standard ; sinon (installation
# « utilisateur » de Git), on lui donne le chemin par CLAUDE_CODE_GIT_BASH_PATH.
function Register-KitGitBash {
    param($Context)
    if (-not $Context.IsWindows -or $Context.DryRun) { return }
    if ([Environment]::GetEnvironmentVariable('CLAUDE_CODE_GIT_BASH_PATH', 'User')) { return }
    $git = Find-KitGit
    if (-not $git) { return }
    $bash = Join-KitPath (Split-Path -Parent (Split-Path -Parent $git)) 'bin' 'bash.exe'
    $standard = Join-KitPath ([string]$env:ProgramFiles) 'Git' 'bin' 'bash.exe'
    if ((Test-Path -LiteralPath $bash) -and ($bash -ine $standard)) {
        [Environment]::SetEnvironmentVariable('CLAUDE_CODE_GIT_BASH_PATH', $bash, 'User')
        $env:CLAUDE_CODE_GIT_BASH_PATH = $bash
        Write-KitTextFile (Join-KitPath $Context.StateDir 'git-bash-path-set.txt') $bash
        Write-KitInfo "Git Bash déclaré à Claude Code : $bash"
    }
}

function Install-KitClaudeCode {
    param($Context)
    Write-KitStep 'Claude Code (installeur officiel)'
    $bin = Join-KitPath $Context.Home '.local' 'bin'
    $existing = Find-KitClaude $Context
    if ($existing) {
        Write-KitInfo "Claude Code : déjà présent ($existing). Il se met à jour tout seul."
    }
    elseif ($Context.DryRun) {
        Write-KitDry "powershell -NoProfile -ExecutionPolicy Bypass -Command `"irm $($script:ClaudeInstallerUrl) | iex`""
    }
    else {
        Write-KitInfo 'Téléchargement et installation (aucune barre de progression, patience)...'
        # Dans un processus séparé : l'installeur officiel peut appeler `exit`.
        $r = Invoke-KitNative 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
            "[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; irm $($script:ClaudeInstallerUrl) | iex")
        Write-KitInfo $r.Output
        if (-not (Find-KitClaude $Context)) {
            throw "Claude Code ne s'est pas installé (voir le message ci-dessus et https://code.claude.com/docs/en/troubleshoot-install)."
        }
    }
    Add-KitUserPath $Context $bin
    Sync-KitSessionPath $Context
    if ($Context.IsWindows -and -not (($env:Path -split ';') -contains $bin)) { $env:Path = "$bin;$env:Path" }
}

function Update-KitTool {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Le mode simulation tient ce rôle')]
    param($Context)
    Write-KitStep 'Mise à jour des outils (winget upgrade, claude update)'
    foreach ($id in @('Git.Git', 'wez.wezterm', 'Python.Python.3.13')) {
        $a = @('upgrade', '--id', $id, '--exact', '--silent', '--accept-source-agreements', '--accept-package-agreements')
        if ($Context.DryRun) { Write-KitDry "winget $($a -join ' ')"; continue }
        $r = Invoke-KitNative 'winget' $a
        # -1978335189 = déjà à jour ; -1978335212 = pas installé par winget.
        if ($r.Code -eq 0) { Write-KitInfo "$id : mis à jour." }
        elseif ($r.Code -eq -1978335189) { Write-KitInfo "$id : déjà à jour." }
        else { Write-KitInfo "$id : rien à faire (code $($r.Code))." }
    }
    $claude = Find-KitClaude $Context
    if ($Context.DryRun) { Write-KitDry 'claude update' }
    elseif ($claude) { Write-KitInfo (Invoke-KitNative $claude @('update')).Output }
}

# ─── Copie du kit ─────────────────────────────────────────────────────────

# Copie Source dans Destination et retire de Destination ce qui n'est plus dans Source, sauf
# state\. Fichier par fichier : un fichier verrouillé (statusline en cours) ne bloque pas le reste.
function Sync-KitDirectory {
    param([string]$Source, [string]$Destination)
    $src = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath $Destination)) { [void](New-Item -ItemType Directory -Path $Destination -Force) }
    $dst = (Resolve-Path -LiteralPath $Destination).ProviderPath.TrimEnd('\', '/')
    $sepChars = [char[]]@('\', '/')
    $wanted = @{}
    foreach ($f in Get-ChildItem -LiteralPath $src -Recurse -File -Force) {
        $rel = $f.FullName.Substring($src.Length).TrimStart($sepChars)
        $top = ($rel -split '[\\/]')[0]
        if ($top -eq '.git' -or $top -eq 'state') { continue }
        $wanted[$rel.ToLowerInvariant()] = $true
        $target = Join-KitPath $dst $rel
        $targetDir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $targetDir)) { [void](New-Item -ItemType Directory -Path $targetDir -Force) }
        try { Copy-Item -LiteralPath $f.FullName -Destination $target -Force }
        catch { Write-KitWarn "copie impossible de $rel : $($_.Exception.Message)" }
    }
    foreach ($f in Get-ChildItem -LiteralPath $dst -Recurse -File -Force) {
        $rel = $f.FullName.Substring($dst.Length).TrimStart($sepChars)
        $top = ($rel -split '[\\/]')[0]
        if ($top -eq 'state') { continue }
        if (-not $wanted.ContainsKey($rel.ToLowerInvariant())) {
            try { Remove-Item -LiteralPath $f.FullName -Force }
            catch { Write-KitWarn "suppression impossible de $rel : $($_.Exception.Message)" }
        }
    }
    # Dossiers devenus vides (les plus profonds d'abord).
    $dirs = @(Get-ChildItem -LiteralPath $dst -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending)
    foreach ($d in $dirs) {
        $rel = $d.FullName.Substring($dst.Length).TrimStart($sepChars)
        if ((($rel -split '[\\/]')[0]) -eq 'state') { continue }
        if (-not (Get-ChildItem -LiteralPath $d.FullName -Force)) { Remove-Item -LiteralPath $d.FullName -Force }
    }
}

# Rend le dossier du kit à jour (téléchargé ou copié depuis CLAUDE_KIT_SOURCE). Retourne le dossier
# où lire les fichiers du kit pour la suite, ou $null en simulation sans source locale.
function Copy-KitFile {
    param($Context)
    Write-KitStep "Fichiers du kit dans $($Context.KitDir)"
    $source = $Context.Source
    $tmp = $null
    if ($source) {
        if (-not (Test-Path -LiteralPath $source)) { throw "CLAUDE_KIT_SOURCE introuvable : $source" }
        Write-KitInfo "Source locale : $source"
    }
    elseif ($Context.DryRun) {
        Write-KitDry "télécharger $($script:KitZipUrl) et le décompresser"
        Write-KitDry "remplacer $($Context.KitDir) (sauf state\)"
        return $null
    }
    else {
        $tmp = Join-KitPath ([IO.Path]::GetTempPath()) ('claude-kit-' + [guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $tmp -Force)
        $zip = Join-KitPath $tmp 'kit.zip'
        Write-KitInfo 'Téléchargement du kit...'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $script:KitZipUrl -OutFile $zip -UseBasicParsing
        $unzipped = Join-KitPath $tmp 'x'
        Expand-Archive -LiteralPath $zip -DestinationPath $unzipped -Force
        $source = (Get-ChildItem -LiteralPath $unzipped -Directory | Select-Object -First 1).FullName
    }
    if ($Context.DryRun) {
        Write-KitDry "copier $source dans $($Context.KitDir) (sauf state\, .git\)"
        return $source
    }
    try {
        Sync-KitDirectory -Source $source -Destination $Context.KitDir
        if (-not (Test-Path -LiteralPath $Context.StateDir)) { [void](New-Item -ItemType Directory -Path $Context.StateDir -Force) }
    }
    finally {
        if ($tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
    Write-KitInfo 'Kit à jour.'
    return $Context.KitDir
}

# Les fichiers téléchargés portent la « marque du web » : Windows refuserait de lancer les .ps1 du
# kit (hooks, status line). On la retire, et on autorise les scripts locaux pour cet utilisateur.
function Enable-KitScript {
    param($Context)
    Write-KitStep 'Autorisation des scripts du kit'
    if ($Context.DryRun) {
        Write-KitDry "Unblock-File sur $($Context.KitDir)"
        Write-KitDry 'Set-ExecutionPolicy RemoteSigned -Scope CurrentUser (si la politique bloque les scripts)'
        return
    }
    if (-not $Context.IsWindows) { Write-KitInfo 'Pas sous Windows : rien à faire.'; return }
    Get-ChildItem -LiteralPath $Context.KitDir -Recurse -File | Unblock-File
    $policy = [string](Get-ExecutionPolicy)
    if (@('Restricted', 'AllSigned', 'Undefined') -contains $policy) {
        try {
            Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force -ErrorAction Stop
            Write-KitInfo 'Scripts locaux autorisés pour ton compte (RemoteSigned).'
        }
        catch {
            Write-KitInfo "Politique d'exécution gérée par l'entreprise ($policy) : les scripts du kit sont lancés avec -ExecutionPolicy Bypass."
        }
    }
    else {
        Write-KitInfo "Politique d'exécution : $policy, rien à changer."
    }
}

# ─── WezTerm ──────────────────────────────────────────────────────────────

# ~/.wezterm.lua reçoit la configuration complète du kit, sans `dofile` : le Lua de WezTerm ouvre
# les fichiers par fopen (page de code ANSI), qui peut échouer sur un profil accentué
# (C:\Users\Hélène) ; WezTerm lit lui-même ~/.wezterm.lua en Rust, sans ce risque.
function Get-KitWezTermContent {
    param([string]$SourceDir)
    $kitLua = Join-KitPath $SourceDir 'wezterm' 'wezterm.lua'
    if (-not (Test-Path -LiteralPath $kitLua)) { return $null }
    $body = (Read-KitTextFile $kitLua).TrimStart([char]0xFEFF) -replace "`r`n", "`n"
    return "-- claude-windows-kit : copie de .claude-kit\wezterm\wezterm.lua, réécrite à chaque mise à jour.`n" +
    "-- Tes réglages personnels : %USERPROFILE%\.claude-kit\state\wezterm-perso.lua`n" + $body
}

function Install-KitWezTermConfig {
    param($Context, [string]$SourceDir)
    Write-KitStep 'Configuration WezTerm'
    $target = Join-KitPath $Context.Home '.wezterm.lua'
    if (-not $SourceDir) { Write-KitDry "écrire $target (copie de wezterm/wezterm.lua du kit)"; return }
    $content = Get-KitWezTermContent $SourceDir
    if ($null -eq $content) { Write-KitWarn 'wezterm/wezterm.lua absent du kit : étape sautée.'; return }
    if ($Context.DryRun) { Write-KitDry "écrire $target (copie de wezterm/wezterm.lua du kit)"; return }
    if (Test-Path -LiteralPath $target) {
        $old = Read-KitTextFile $target
        if ($old -eq $content) { Write-KitInfo "$target : déjà en place."; return }
        if ($old -notmatch 'claude-windows-kit') {
            $bak = "$target.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Copy-Item -LiteralPath $target -Destination $bak
            Write-KitInfo "Ancienne configuration sauvegardée : $bak"
        }
    }
    Write-KitTextFile $target $content
    Write-KitInfo "$target posé."
}

# ─── Fusion des settings ──────────────────────────────────────────────────

function Test-KitDictionary { param($Value) return ($Value -is [System.Collections.IDictionary]) }

function Test-KitList {
    param($Value)
    return (($Value -is [System.Collections.IList]) -and -not ($Value -is [string]))
}

# Objet issu de ConvertFrom-Json (PSCustomObject) -> dictionnaire ordonné, récursivement.
function ConvertTo-KitDictionary {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-KitDictionary $p.Value }
        return $h
    }
    if (Test-KitList $InputObject) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $InputObject) { [void]$list.Add((ConvertTo-KitDictionary $i)) }
        return , $list
    }
    return $InputObject
}

function ConvertFrom-KitJson {
    param([string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json)) { return [ordered]@{} }
    $obj = ConvertFrom-Json -InputObject $Json
    $d = ConvertTo-KitDictionary $obj
    if (-not (Test-KitDictionary $d)) { throw 'le fichier JSON ne contient pas un objet' }
    return $d
}

function ConvertTo-KitJson {
    param($Value)
    return (ConvertTo-Json -InputObject $Value -Depth 50)
}

function Test-KitSameValue {
    param($A, $B)
    return ((ConvertTo-Json -InputObject $A -Depth 50 -Compress) -ceq (ConvertTo-Json -InputObject $B -Depth 50 -Compress))
}

# Vrai si la liste à ce chemin est réunie (utilisateur + kit) au lieu d'être remplacée : les
# permissions, et chaque événement de hooks (hooks.SessionStart, hooks.Notification...).
function Test-KitUnionPath {
    param([string]$Path)
    if ($script:KitUnionPaths -contains $Path) { return $true }
    return ($Path -match '^hooks\.[^.]+$')
}

function Test-KitListContain {
    param($List, $Item)
    foreach ($j in $List) { if (Test-KitSameValue $Item $j) { return $true } }
    return $false
}

# Registre de ce que la fusion change, écrit dans state\kit-origine.json pour pouvoir le défaire :
#   valeurs : chaque clé remplacée (chemin, existait avant, valeur d'avant, valeur du kit) ;
#   ajouts  : les entrées que le kit a ajoutées à une liste réunie (jamais celles déjà là) ;
#   crees   : les objets et listes que le kit a créés (retirés à la désinstallation s'ils sont vides).
function New-KitRecord {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Fonction pure : rend un objet vide')]
    param()
    return [ordered]@{
        version = 1
        valeurs = (New-Object System.Collections.ArrayList)
        ajouts  = (New-Object System.Collections.ArrayList)
        crees   = (New-Object System.Collections.ArrayList)
    }
}

# Fusion récursive : les clés du kit gagnent, celles de l'utilisateur restent, et les listes
# réunies (Test-KitUnionPath) gardent celles de l'utilisateur d'abord, sans doublon (contenu JSON).
# Avec -Record, note dans le registre ce qui a été remplacé, ajouté ou créé.
function Merge-KitSetting {
    param($User, $Kit, [string]$Path = '', [string[]]$Segments = @(), $Record = $null)
    $result = [ordered]@{}
    foreach ($k in $User.Keys) { $result[$k] = $User[$k] }
    foreach ($k in $Kit.Keys) {
        $kv = $Kit[$k]
        $child = $k
        if ($Path) { $child = "$Path.$k" }
        $seg = @($Segments) + @($k)
        $has = $result.Contains($k)
        if ((Test-KitDictionary $kv) -and (-not $has -or (Test-KitDictionary $result[$k]))) {
            $base = [ordered]@{}
            if ($has) { $base = $result[$k] }
            elseif ($null -ne $Record) { [void]$Record.crees.Add(@{ chemin = $seg }) }
            $result[$k] = Merge-KitSetting -User $base -Kit $kv -Path $child -Segments $seg -Record $Record
        }
        elseif ((Test-KitUnionPath $child) -and (Test-KitList $kv) -and (-not $has -or (Test-KitList $result[$k]))) {
            $list = New-Object System.Collections.ArrayList
            if ($has) { foreach ($i in $result[$k]) { [void]$list.Add($i) } }
            elseif ($null -ne $Record) { [void]$Record.crees.Add(@{ chemin = $seg }) }
            $added = New-Object System.Collections.ArrayList
            foreach ($i in $kv) {
                if (-not (Test-KitListContain $list $i)) { [void]$list.Add($i); [void]$added.Add($i) }
            }
            if ($null -ne $Record -and $added.Count) { [void]$Record.ajouts.Add([ordered]@{ chemin = $seg; entrees = $added }) }
            $result[$k] = $list
        }
        else {
            if ($null -ne $Record) {
                $entry = [ordered]@{ chemin = $seg; existait = $has; kit = $kv }
                if ($has) { $entry.avant = $result[$k] }
                [void]$Record.valeurs.Add($entry)
            }
            $result[$k] = $kv
        }
    }
    return $result
}

# Parent (dictionnaire) du chemin donné, ou $null s'il n'existe plus.
function Get-KitParent {
    param($Root, [string[]]$Segments)
    $node = $Root
    for ($i = 0; $i -lt $Segments.Count - 1; $i++) {
        if (-not (Test-KitDictionary $node) -or -not $node.Contains($Segments[$i])) { return $null }
        $node = $node[$Segments[$i]]
    }
    if (Test-KitDictionary $node) { return $node }
    return $null
}

# Inverse de la fusion, d'après le registre : rétablit les valeurs d'avant le kit (sauf celles que
# l'utilisateur a changées depuis), retire seulement les entrées que le kit a ajoutées aux listes,
# puis les objets et listes créés par le kit et restés vides. Ce qui existait avant reste.
function Undo-KitSetting {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Fonction pure : rend une copie')]
    param($User, $Record)
    $result = ConvertFrom-KitJson (ConvertTo-KitJson $User)
    foreach ($v in @($Record.valeurs)) {
        $seg = [string[]]@($v.chemin)
        $parent = Get-KitParent $result $seg
        if ($null -eq $parent) { continue }
        $name = $seg[-1]
        if (-not $parent.Contains($name) -or -not (Test-KitSameValue $parent[$name] $v.kit)) { continue }
        if ($v.existait) { $parent[$name] = $v.avant } else { $parent.Remove($name) }
    }
    foreach ($a in @($Record.ajouts)) {
        $seg = [string[]]@($a.chemin)
        $parent = Get-KitParent $result $seg
        if ($null -eq $parent -or -not $parent.Contains($seg[-1]) -or -not (Test-KitList $parent[$seg[-1]])) { continue }
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $parent[$seg[-1]]) { if (-not (Test-KitListContain @($a.entrees) $i)) { [void]$list.Add($i) } }
        $parent[$seg[-1]] = $list
    }
    # Les plus profonds d'abord : hooks.SessionStart avant hooks.
    $created = @($Record.crees | Sort-Object { @($_.chemin).Count } -Descending)
    foreach ($c in $created) {
        $seg = [string[]]@($c.chemin)
        $parent = Get-KitParent $result $seg
        if ($null -eq $parent -or -not $parent.Contains($seg[-1])) { continue }
        $val = $parent[$seg[-1]]
        if (((Test-KitDictionary $val) -or (Test-KitList $val)) -and $val.Count -eq 0) { $parent.Remove($seg[-1]) }
    }
    return $result
}

function Read-KitRecord {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { return (ConvertFrom-KitJson (Read-KitTextFile $Path)) } catch { return $null }
}

# Texte de claude/settings.json avec __KIT__ remplacé par le chemin du kit en slashs avant.
function Get-KitSettingText {
    param([string]$SourceDir, [string]$KitDir)
    $file = Join-KitPath $SourceDir 'claude' 'settings.json'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $kitSlash = $KitDir -replace '\\', '/'
    return (Read-KitTextFile $file).Replace('__KIT__', $kitSlash)
}

function Install-KitSetting {
    param($Context, [string]$SourceDir)
    Write-KitStep 'Réglages Claude Code (settings.json)'
    $target = Join-KitPath $Context.ClaudeDir 'settings.json'
    if (-not $SourceDir) { Write-KitDry "fusionner claude/settings.json du kit dans $target (sauvegarde avant)"; return }
    $kitText = Get-KitSettingText -SourceDir $SourceDir -KitDir $Context.KitDir
    if ($null -eq $kitText) { Write-KitWarn 'claude/settings.json absent du kit : étape sautée.'; return }
    $kit = ConvertFrom-KitJson $kitText
    $user = [ordered]@{}
    $broken = $false
    if (Test-Path -LiteralPath $target) {
        try { $user = ConvertFrom-KitJson (Read-KitTextFile $target) }
        catch { $broken = $true }
    }
    # Une mise à jour défait d'abord la fusion précédente (registre state\kit-origine.json), puis
    # refait la fusion : les valeurs d'origine restent celles d'avant le kit, et une entrée que le
    # kit a retirée depuis disparaît aussi chez l'utilisateur.
    $recordPath = Join-KitPath $Context.StateDir 'kit-origine.json'
    $previous = Read-KitRecord $recordPath
    if ($null -ne $previous -and -not $broken) { $user = Undo-KitSetting -User $user -Record $previous }
    $record = New-KitRecord
    $merged = Merge-KitSetting -User $user -Kit $kit -Record $record
    if ($Context.DryRun) {
        $kitKeys = @($kit.Keys) -join ', '
        Write-KitDry "fusionner dans $target les clés du kit : $kitKeys"
        if ($broken) { Write-KitDry "$target illisible : il serait sauvegardé puis remplacé par les réglages du kit" }
        return
    }
    if (Test-Path -LiteralPath $target) {
        $bak = "$target.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $target -Destination $bak -Force
        Write-KitInfo "Sauvegarde : $bak"
        # La première sauvegarde faite avant que le kit touche au fichier : celle que la
        # désinstallation propose de restaurer.
        $before = Join-KitPath $Context.StateDir 'settings-backup-avant-kit.txt'
        if (-not (Test-Path -LiteralPath $before) -and -not (Test-Path -LiteralPath (Join-KitPath $Context.StateDir 'kit-settings.json'))) {
            Write-KitTextFile $before $bak
        }
    }
    if ($broken) { Write-KitWarn "ton settings.json n'était pas du JSON valide : il est sauvegardé ci-dessus et remplacé par les réglages du kit." }
    Write-KitTextFile $target (ConvertTo-KitJson $merged)
    # Ce que le kit a posé et ce qu'il a remplacé, pour pouvoir le défaire à la désinstallation.
    Write-KitTextFile (Join-KitPath $Context.StateDir 'kit-settings.json') (ConvertTo-KitJson $kit)
    Write-KitTextFile $recordPath (ConvertTo-KitJson $record)
    Write-KitInfo "Réglages fusionnés dans $target."
}

# ─── CLAUDE.md, skills, agents ────────────────────────────────────────────

function Add-KitManifestLine {
    param([string]$Path, [string[]]$Name)
    $existing = @()
    if (Test-Path -LiteralPath $Path) { $existing = @((Read-KitTextFile $Path) -split "`r?`n" | Where-Object { $_ }) }
    $all = @($existing + $Name | Where-Object { $_ } | Sort-Object -Unique)
    Write-KitTextFile $Path (($all -join "`n") + "`n")
}

function Install-KitClaudeFile {
    param($Context, [string]$SourceDir)
    Write-KitStep 'CLAUDE.md, skills et agents'
    if (-not $SourceDir) {
        Write-KitDry "copier CLAUDE.md.template vers $(Join-KitPath $Context.ClaudeDir 'CLAUDE.md') s'il n'existe pas"
        Write-KitDry "copier claude/skills/* et claude/agents/*.md dans $($Context.ClaudeDir)"
        return
    }
    $claudeMd = Join-KitPath $Context.ClaudeDir 'CLAUDE.md'
    $template = Join-KitPath $SourceDir 'claude' 'CLAUDE.md.template'
    if (Test-Path -LiteralPath $claudeMd) { Write-KitInfo 'CLAUDE.md : déjà présent, conservé.' }
    elseif (-not (Test-Path -LiteralPath $template)) { Write-KitWarn 'claude/CLAUDE.md.template absent du kit.' }
    elseif ($Context.DryRun) { Write-KitDry "copier $template vers $claudeMd" }
    else {
        [void](New-Item -ItemType Directory -Path $Context.ClaudeDir -Force)
        Copy-Item -LiteralPath $template -Destination $claudeMd
        Write-KitInfo 'CLAUDE.md posé.'
    }

    $skillsSrc = Join-KitPath $SourceDir 'claude' 'skills'
    $skillsDst = Join-KitPath $Context.ClaudeDir 'skills'
    $skillNames = @()
    if (Test-Path -LiteralPath $skillsSrc) {
        foreach ($d in Get-ChildItem -LiteralPath $skillsSrc -Directory) {
            $skillNames += $d.Name
            $dst = Join-KitPath $skillsDst $d.Name
            if ($Context.DryRun) { Write-KitDry "skill $($d.Name) -> $dst"; continue }
            if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
            [void](New-Item -ItemType Directory -Path $skillsDst -Force)
            Copy-Item -LiteralPath $d.FullName -Destination $dst -Recurse
        }
    }
    $agentsSrc = Join-KitPath $SourceDir 'claude' 'agents'
    $agentsDst = Join-KitPath $Context.ClaudeDir 'agents'
    $agentNames = @()
    if (Test-Path -LiteralPath $agentsSrc) {
        foreach ($f in Get-ChildItem -LiteralPath $agentsSrc -File -Filter '*.md') {
            $agentNames += $f.Name
            $dst = Join-KitPath $agentsDst $f.Name
            if ($Context.DryRun) { Write-KitDry "agent $($f.Name) -> $dst"; continue }
            [void](New-Item -ItemType Directory -Path $agentsDst -Force)
            Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
        }
    }
    if (-not $Context.DryRun) {
        if ($skillNames.Count) { Add-KitManifestLine (Join-KitPath $Context.StateDir 'installed-skills.txt') $skillNames }
        if ($agentNames.Count) { Add-KitManifestLine (Join-KitPath $Context.StateDir 'installed-agents.txt') $agentNames }
    }
    Write-KitInfo "Skills du kit : $($skillNames.Count) ; agents du kit : $($agentNames.Count). Tes propres skills et agents ne sont pas touchés."
}

# ─── Python et plugins ────────────────────────────────────────────────────

function Install-KitPythonPackage {
    param($Context, [string]$SourceDir)
    Write-KitStep 'Paquets Python (claude/pip.txt)'
    if (-not $SourceDir) { Write-KitDry 'py -3 -m pip install --user -r claude/pip.txt'; return }
    $req = Join-KitPath $SourceDir 'claude' 'pip.txt'
    if (-not (Test-Path -LiteralPath $req)) { Write-KitInfo 'claude/pip.txt absent : rien à installer.'; return }
    $a = @('-3', '-m', 'pip', 'install', '--user', '--disable-pip-version-check', '-r', $req)
    if ($Context.DryRun) { Write-KitDry "py $($a -join ' ')"; return }
    $py = Find-KitPython
    if (-not $py) { Write-KitWarn "Python (py.exe) introuvable : relance l'installation après avoir ouvert une nouvelle fenêtre."; return }
    $r = Invoke-KitNative $py $a
    if ($r.Code -eq 0) { Write-KitInfo 'Paquets Python installés.' }
    else { Write-KitWarn "pip a échoué (code $($r.Code)) :"; Write-KitInfo $r.Output }
}

function Read-KitPluginLine {
    param([string]$Path)
    $items = @()
    foreach ($line in (Read-KitTextFile $Path) -split "`r?`n") {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $parts = $t -split '\s+', 2
        if ($parts.Count -ne 2 -or @('marketplace', 'plugin') -notcontains $parts[0]) { continue }
        $items += , @{ Kind = $parts[0]; Value = $parts[1].Trim(); Line = $t }
    }
    return , $items
}

function Install-KitPlugin {
    param($Context, [string]$SourceDir)
    Write-KitStep 'Plugins Claude Code (claude/plugins.txt)'
    if (-not $SourceDir) { Write-KitDry 'claude plugin marketplace add / claude plugin install pour chaque ligne de claude/plugins.txt'; return }
    $file = Join-KitPath $SourceDir 'claude' 'plugins.txt'
    if (-not (Test-Path -LiteralPath $file)) { Write-KitInfo 'claude/plugins.txt absent : rien à installer.'; return }
    $items = Read-KitPluginLine $file
    $pendingFile = Join-KitPath $Context.StateDir 'pending-plugins.txt'
    $claude = Find-KitClaude $Context
    $pending = @()
    $env:CLAUDE_CODE_PLUGIN_PREFER_HTTPS = '1'
    foreach ($it in $items) {
        if ($it.Kind -eq 'marketplace') { $a = @('plugin', 'marketplace', 'add', $it.Value) }
        else { $a = @('plugin', 'install', $it.Value, '--yes') }
        if ($Context.DryRun) { Write-KitDry "claude $($a -join ' ')"; continue }
        if (-not $claude) { $pending += $it.Line; continue }
        $r = Invoke-KitNative $claude $a
        if ($r.Code -eq 0 -or $r.Output -match '(?i)already') { Write-KitInfo "$($it.Line) : OK." }
        else { $pending += $it.Line }
    }
    if ($Context.DryRun) { return }
    if ($pending.Count) {
        Write-KitTextFile $pendingFile (($pending -join "`n") + "`n")
        Write-KitInfo "$($pending.Count) ligne(s) à refaire une fois Claude connecté : l'analyse s'en chargera ($pendingFile)."
    }
    elseif (Test-Path -LiteralPath $pendingFile) {
        Remove-Item -LiteralPath $pendingFile -Force
    }
}

# ─── Dossier de travail, raccourci, lancement ────────────────────────────

function Install-KitWorkspace {
    param($Context)
    Write-KitStep "Dossier de travail $($Context.WorkDir)"
    if (Test-Path -LiteralPath $Context.WorkDir) { Write-KitInfo 'Déjà présent.'; return }
    if ($Context.DryRun) { Write-KitDry "créer $($Context.WorkDir)"; return }
    [void](New-Item -ItemType Directory -Path $Context.WorkDir -Force)
    Write-KitInfo 'Créé. Range chaque mission dans un sous-dossier.'
}

function Install-KitShortcut {
    param($Context)
    Write-KitStep 'Raccourci « Claude » sur le Bureau'
    if (-not $Context.IsWindows) { Write-KitDry 'raccourci Bureau (Windows seulement)'; return }
    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnk = Join-KitPath $desktop 'Claude.lnk'
    $wez = Find-KitWezTerm
    if ($Context.DryRun) { Write-KitDry "créer $lnk -> wezterm-gui.exe"; return }
    if (-not $wez) { Write-KitWarn 'WezTerm introuvable : raccourci non créé.'; return }
    $shell = New-Object -ComObject WScript.Shell
    $s = $shell.CreateShortcut($lnk)
    $s.TargetPath = $wez
    $s.WorkingDirectory = $Context.WorkDir
    $s.IconLocation = "$wez,0"
    $s.Description = 'Claude Code dans WezTerm'
    $s.Save()
    Write-KitInfo "$lnk : OK."
}

function Get-KitLaunchArgument {
    param($Context, [string]$Shell, [string]$Claude)
    $prompt = Join-KitPath $Context.KitDir 'analyse' 'prompt.md'
    $text = "Lis $prompt et suis-le."
    $command = "& '" + $Claude.Replace("'", "''") + "' '" + $text.Replace("'", "''") + "'"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $a = @('start')
    if (-not (Test-Path -LiteralPath (Join-KitPath $Context.StateDir 'wezterm-sans-mux'))) { $a += @('--domain', 'claude') }
    $a += @('--cwd', $Context.WorkDir, '--', $Shell, '-NoLogo', '-NoExit', '-EncodedCommand', $encoded)
    return @{ Arguments = $a; Command = $command }
}

function Start-KitAnalysis {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Le mode simulation tient ce rôle')]
    param($Context)
    Write-KitStep "Lancement de WezTerm et de l'analyse de ton usage"
    $claude = Find-KitClaude $Context
    if (-not $claude) { $claude = 'claude' }
    $launch = Get-KitLaunchArgument -Context $Context -Shell (Find-KitPowerShell) -Claude $claude
    if ($Context.DryRun -or -not $Context.IsWindows) { Write-KitDry "wezterm-gui $($launch.Arguments[0..5] -join ' ') ... : $($launch.Command)"; return }
    $wez = Find-KitWezTerm
    if (-not $wez) {
        Write-KitWarn "WezTerm introuvable. Ouvre PowerShell dans $($Context.WorkDir) et lance : $($launch.Command)"
        return
    }
    Start-Process -FilePath $wez -ArgumentList (Join-KitArgument $launch.Arguments) -WorkingDirectory $Context.WorkDir
    Write-KitInfo "WezTerm s'ouvre. Connecte-toi à Claude si on te le demande : l'analyse démarre ensuite."
}

# ─── Programme principal ──────────────────────────────────────────────────

function Invoke-ClaudeKitInstall {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Installateur interactif')]
    param()
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $ctx = Get-KitContext
    $title = 'Installation du kit Claude Code'
    if ($ctx.Mode -eq 'update') { $title = 'Mise à jour du kit Claude Code' }
    if ($ctx.DryRun) { $title += ' (simulation : rien ne sera modifié)' }
    Write-Host $title -ForegroundColor Magenta
    try {
        if ($ctx.Mode -eq 'install' -and -not $ctx.SkipTools) {
            if (-not (Test-KitPrerequisite $ctx)) { return }
            Install-KitTool $ctx
            Install-KitClaudeCode $ctx
        }
        elseif ($ctx.Mode -eq 'update' -and $ctx.UpgradeTools) {
            Update-KitTool $ctx
        }
        $src = Copy-KitFile $ctx
        Enable-KitScript $ctx
        Install-KitWezTermConfig $ctx $src
        Install-KitSetting $ctx $src
        Install-KitClaudeFile $ctx $src
        if (-not $ctx.SkipTools) { Install-KitPythonPackage $ctx $src }
        Install-KitPlugin $ctx $src
        Install-KitWorkspace $ctx
        if ($ctx.Mode -eq 'install') {
            Install-KitShortcut $ctx
            if (-not $ctx.NoLaunch) { Start-KitAnalysis $ctx }
        }
        Write-KitStep 'Terminé.'
        if ($ctx.Mode -eq 'update') { Write-KitInfo 'Ferme et rouvre les sessions Claude pour profiter des nouveautés.' }
    }
    catch {
        Write-KitWarn "arrêt sur une erreur : $($_.Exception.Message)"
        Write-KitInfo 'Relance la même commande : chaque étape déjà faite est sautée.'
        throw
    }
}

if ($env:CLAUDE_KIT_NOMAIN -ne '1') { Invoke-ClaudeKitInstall }
