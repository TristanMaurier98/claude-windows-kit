# Tests Pester 5 de install.ps1, update.ps1 et uninstall.ps1 (lane A).
#   pwsh -NoProfile -Command "Invoke-Pester -Path tests/install.Tests.ps1 -Output Detailed"
# Tournent sous pwsh macOS/Linux avec un faux HOME : rien n'est écrit hors de TestDrive.

BeforeAll {
    $script:Repo = Split-Path -Parent $PSScriptRoot
    $script:Pwsh = (Get-Process -Id $PID).Path

    $env:CLAUDE_KIT_NOMAIN = '1'
    . (Join-Path $script:Repo 'install.ps1')
    $env:CLAUDE_KIT_NOMAIN = $null

    function Write-Fixture {
        param([string]$Path, [string]$Content)
        $dir = Split-Path -Parent $Path
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding $false))
    }

    # Un kit complet, avec des fichiers des lanes B et C factices (elles écrivent les vrais).
    function Build-FakeKit {
        param([string]$Root)
        foreach ($f in 'install.ps1', 'update.ps1', 'uninstall.ps1', 'README.md') {
            Write-Fixture (Join-Path $Root $f) ([IO.File]::ReadAllText((Join-Path $script:Repo $f)))
        }
        Write-Fixture (Join-Path $Root 'wezterm/wezterm.lua') ([IO.File]::ReadAllText((Join-Path $script:Repo 'wezterm/wezterm.lua')))
        Write-Fixture (Join-Path $Root 'claude/settings.json') @'
{
  "permissions": { "allow": ["Read", "Bash(py:*)"], "defaultMode": "default" },
  "statusLine": { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File __KIT__/statusline/statusline.ps1" },
  "preferredNotifChannel": "terminal_bell",
  "model": "opus",
  "env": { "KIT_FLAG": "1" },
  "hooks": { "SessionStart": [ { "matcher": "startup", "hooks": [ { "type": "command", "command": "kit-hook" } ] } ] }
}
'@
        Write-Fixture (Join-Path $Root 'claude/CLAUDE.md.template') "# Modèle CLAUDE.md`n"
        Write-Fixture (Join-Path $Root 'claude/skills/challenger/SKILL.md') "---`nname: challenger`n---`nv1`n"
        Write-Fixture (Join-Path $Root 'claude/skills/ameliorer/SKILL.md') "---`nname: ameliorer`n---`n"
        Write-Fixture (Join-Path $Root 'claude/agents/analyste.md') "---`nname: analyste`n---`n"
        Write-Fixture (Join-Path $Root 'claude/plugins.txt') "# commentaire`nmarketplace anthropics/claude-plugins-official`nplugin document-skills@anthropic-agent-skills`n"
        Write-Fixture (Join-Path $Root 'claude/pip.txt') "openpyxl`n"
        Write-Fixture (Join-Path $Root 'analyse/prompt.md') "Analyse.`n"
        Write-Fixture (Join-Path $Root '.git/HEAD') "ref: refs/heads/main`n"
    }

    # Lance un script du kit dans un pwsh séparé, avec un faux HOME et un PATH sans claude ni py.
    function Invoke-KitScript {
        param([string]$Script, [hashtable]$Environment, [string[]]$ArgumentList = @())
        $saved = @{}
        $vars = @{ PATH = '/usr/bin:/bin'; CLAUDE_KIT_NOMAIN = $null } + $Environment
        foreach ($k in $vars.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k)
            [Environment]::SetEnvironmentVariable($k, $vars[$k])
        }
        try {
            $out = & $script:Pwsh -NoProfile -NonInteractive -File $Script @ArgumentList 2>&1 | ForEach-Object { "$_" }
            $code = $LASTEXITCODE
        }
        finally {
            foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        }
        return @{ Code = $code; Output = ($out -join "`n") }
    }

    function Get-Json {
        param([string]$Path)
        return ConvertFrom-KitJson ([IO.File]::ReadAllText($Path))
    }
}

Describe 'Fusion des settings' {
    It 'réunit permissions.allow sans doublon, la liste utilisateur en premier' {
        $user = ConvertFrom-KitJson '{"permissions":{"allow":["WebSearch","Read"]}}'
        $kit = ConvertFrom-KitJson '{"permissions":{"allow":["Read","Bash(py:*)"]}}'
        $m = Merge-KitSetting -User $user -Kit $kit
        @($m.permissions.allow) | Should -Be @('WebSearch', 'Read', 'Bash(py:*)')
    }

    It 'garde les clés utilisateur, et les clés du kit gagnent' {
        $user = ConvertFrom-KitJson '{"model":"opus","theme":"light","env":{"MINE":"x","KIT_FLAG":"0"}}'
        $kit = ConvertFrom-KitJson '{"theme":"dark","env":{"KIT_FLAG":"1"}}'
        $m = Merge-KitSetting -User $user -Kit $kit
        $m.model | Should -Be 'opus'
        $m.theme | Should -Be 'dark'
        $m.env.MINE | Should -Be 'x'
        $m.env.KIT_FLAG | Should -Be '1'
    }

    It 'remplace les autres listes par celle du kit' {
        $user = ConvertFrom-KitJson '{"hooks":{"Stop":[{"a":1}]},"list":[1,2]}'
        $kit = ConvertFrom-KitJson '{"list":[3]}'
        $m = Merge-KitSetting -User $user -Kit $kit
        @($m.list) | Should -Be @(3)
        $m.hooks.Stop[0].a | Should -Be 1
    }

    It 'remplace __KIT__ par le chemin du kit en slashs avant' {
        $src = Join-Path $TestDrive 'kit-src'
        Build-FakeKit $src
        $text = Get-KitSettingText -SourceDir $src -KitDir 'C:\Users\x\.claude-kit'
        $text | Should -Match 'C:/Users/x/\.claude-kit/statusline/statusline\.ps1'
        $text | Should -Not -Match '__KIT__'
        { ConvertFrom-KitJson $text } | Should -Not -Throw
    }

    It 'écrit une liste à un élément comme une liste JSON' {
        $m = Merge-KitSetting -User ([ordered]@{}) -Kit (ConvertFrom-KitJson '{"permissions":{"allow":["Read"]}}')
        $json = ConvertTo-KitJson $m
        (ConvertFrom-Json $json).permissions.allow.GetType().IsArray | Should -BeTrue
        $json | Should -Match '"allow":\s*\['
    }

    It 'réunit les listes de hooks.<Événement> : le hook de l''utilisateur reste, celui du kit s''ajoute une fois' {
        $user = ConvertFrom-KitJson '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"moi"}]}],"Stop":[{"hooks":[{"type":"command","command":"stop"}]}]}}'
        $kit = ConvertFrom-KitJson '{"hooks":{"SessionStart":[{"matcher":"startup","hooks":[{"type":"command","command":"kit"}]}],"Notification":[{"hooks":[]}]}}'
        $m = Merge-KitSetting -User $user -Kit $kit
        @($m.hooks.SessionStart | ForEach-Object { $_.hooks[0].command }) | Should -Be @('moi', 'kit')
        $m.hooks.Stop[0].hooks[0].command | Should -Be 'stop'
        @($m.hooks.Notification) | Should -HaveCount 1
        # Relancer la fusion ne duplique rien (comparaison par contenu JSON).
        $again = Merge-KitSetting -User (ConvertFrom-KitJson (ConvertTo-KitJson $m)) -Kit $kit
        @($again.hooks.SessionStart) | Should -HaveCount 2
    }

    It 'note les valeurs remplacées et les ajouts, puis les défait sans toucher à ce qui existait avant' {
        $user = ConvertFrom-KitJson '{"model":"sonnet","statusLine":{"type":"command","command":"mon-statut.sh"},"permissions":{"allow":["WebSearch","Read"]},"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"moi"}]}]}}'
        $kit = ConvertFrom-KitJson '{"model":"opus","theme":"dark","statusLine":{"type":"command","command":"kit.ps1","padding":0},"permissions":{"allow":["Read","Grep"],"defaultMode":"default"},"env":{"A":"1"},"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"kit"}]}],"Notification":[{"hooks":[]}]}}'
        $record = New-KitRecord
        $m = Merge-KitSetting -User $user -Kit $kit -Record $record
        $m.model | Should -Be 'opus'
        $m.statusLine.command | Should -Be 'kit.ps1'
        # Relu depuis le JSON comme à la désinstallation.
        $m = ConvertFrom-KitJson (ConvertTo-KitJson $m)
        $record = ConvertFrom-KitJson (ConvertTo-KitJson $record)
        $r = Undo-KitSetting -User $m -Record $record
        (ConvertTo-KitJson $r) | Should -Be (ConvertTo-KitJson $user)
    }

    It 'à la désinstallation, garde une valeur que l''utilisateur a changée après le kit' {
        $user = ConvertFrom-KitJson '{"model":"sonnet","permissions":{"allow":["WebSearch"]}}'
        $kit = ConvertFrom-KitJson '{"model":"opus","permissions":{"allow":["Read"]},"env":{"A":"1"}}'
        $record = New-KitRecord
        $m = ConvertFrom-KitJson (ConvertTo-KitJson (Merge-KitSetting -User $user -Kit $kit -Record $record))
        $m.env.A = 'modifié'
        $m.model = 'haiku'
        $m.permissions.allow.Add('Bash(ls *)')
        $r = Undo-KitSetting -User $m -Record (ConvertFrom-KitJson (ConvertTo-KitJson $record))
        $r.model | Should -Be 'haiku'
        $r.env.A | Should -Be 'modifié'
        @($r.permissions.allow) | Should -Be @('WebSearch', 'Bash(ls *)')
    }
}

Describe 'install.ps1 en simulation (CLAUDE_KIT_DRYRUN=1)' {
    It 'parcourt toutes les étapes sans rien écrire dans le faux HOME' {
        $fakeHome = Join-Path $TestDrive 'home-dry'
        New-Item -ItemType Directory -Path $fakeHome | Out-Null
        $src = Join-Path $TestDrive 'kit-dry'
        Build-FakeKit $src
        $r = Invoke-KitScript (Join-Path $script:Repo 'install.ps1') @{ USERPROFILE = $fakeHome; CLAUDE_KIT_DRYRUN = '1'; CLAUDE_KIT_SOURCE = $src }
        $r.Code | Should -Be 0 -Because $r.Output
        foreach ($expected in @(
                'pas sous Windows : vérifications simulées',
                'winget install --id Git.Git',
                'winget install --id wez.wezterm',
                'winget install --id Python.Python.3.13',
                'irm https://claude.ai/install.ps1 | iex',
                'copier',
                'Unblock-File',
                '.wezterm.lua',
                'fusionner dans',
                'skill challenger',
                'agent analyste.md',
                'py -3 -m pip install --user',
                'claude plugin marketplace add anthropics/claude-plugins-official',
                'claude plugin install document-skills@anthropic-agent-skills --yes',
                'raccourci Bureau',
                'analyse',
                'Terminé.')) {
            $r.Output | Should -BeLikeExactly "*$expected*"
        }
        @(Get-ChildItem -LiteralPath $fakeHome -Force -Recurse) | Should -HaveCount 0
    }

    It 'marche lancé comme le one-liner (texte passé à Invoke-Expression)' {
        $fakeHome = Join-Path $TestDrive 'home-iex'
        New-Item -ItemType Directory -Path $fakeHome | Out-Null
        $runner = Join-Path $TestDrive 'iex-runner.ps1'
        Write-Fixture $runner ("[IO.File]::ReadAllText('" + (Join-Path $script:Repo 'install.ps1') + "') | Invoke-Expression`n'APRES-IEX'`n")
        $r = Invoke-KitScript $runner @{ USERPROFILE = $fakeHome; CLAUDE_KIT_DRYRUN = '1'; CLAUDE_KIT_SOURCE = $null }
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -BeLikeExactly '*Terminé.*APRES-IEX*'
        $r.Output | Should -Not -Match 'not recognized|CommandNotFound'
    }

    It 'simule aussi le téléchargement quand aucune source locale n''est donnée' {
        $fakeHome = Join-Path $TestDrive 'home-dry2'
        New-Item -ItemType Directory -Path $fakeHome | Out-Null
        $r = Invoke-KitScript (Join-Path $script:Repo 'install.ps1') @{ USERPROFILE = $fakeHome; CLAUDE_KIT_DRYRUN = '1'; CLAUDE_KIT_SOURCE = $null }
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -BeLikeExactly '*télécharger https://github.com/TristanMaurier98/claude-windows-kit/archive/refs/heads/main.zip*'
        @(Get-ChildItem -LiteralPath $fakeHome -Force -Recurse) | Should -HaveCount 0
    }

    It 'update.ps1 en simulation ne réinstalle pas les outils et n''écrit rien' {
        $fakeHome = Join-Path $TestDrive 'home-dry3'
        New-Item -ItemType Directory -Path $fakeHome | Out-Null
        $src = Join-Path $TestDrive 'kit-dry3'
        Build-FakeKit $src
        $r = Invoke-KitScript (Join-Path $src 'update.ps1') @{ USERPROFILE = $fakeHome; CLAUDE_KIT_DRYRUN = '1'; CLAUDE_KIT_SOURCE = $src }
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -BeLikeExactly '*Mise à jour du kit*'
        $r.Output | Should -Not -BeLikeExactly '*winget install*'
        $r.Output | Should -Not -BeLikeExactly '*raccourci Bureau*'
        @(Get-ChildItem -LiteralPath $fakeHome -Force -Recurse) | Should -HaveCount 0
    }
}

Describe 'install, update et uninstall pour de vrai dans un faux HOME (sans outils)' {
    BeforeAll {
        $script:Home2 = Join-Path $TestDrive 'home'
        $script:Src = Join-Path $TestDrive 'kit-src-real'
        Build-FakeKit $script:Src
        $kitDir = Join-Path $script:Home2 '.claude-kit'
        # Un kit plus ancien déjà en place, avec son état et un fichier disparu depuis.
        Write-Fixture (Join-Path $kitDir 'state/last-retro.txt') '2026-12-01'
        Write-Fixture (Join-Path $kitDir 'ancien-fichier.txt') 'x'
        # Des réglages et un skill à l'utilisateur.
        $script:UserSettings = '{"model":"sonnet","statusLine":{"type":"command","command":"mon-statut.sh"},"permissions":{"allow":["WebSearch","Read"]},"preferredNotifChannel":"auto","hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"mon-hook"}]}],"Stop":[{"hooks":[{"type":"command","command":"mon-stop"}]}]}}'
        Write-Fixture (Join-Path $script:Home2 '.claude/settings.json') $script:UserSettings
        Write-Fixture (Join-Path $script:Home2 '.claude/skills/mon-skill/SKILL.md') 'à moi'
        $script:Env = @{ USERPROFILE = $script:Home2; CLAUDE_KIT_SOURCE = $script:Src; CLAUDE_KIT_SKIP_TOOLS = '1'; CLAUDE_KIT_NO_LAUNCH = '1'; CLAUDE_KIT_DRYRUN = $null }
        $script:First = Invoke-KitScript (Join-Path $script:Repo 'install.ps1') $script:Env
    }

    It 'se termine sans erreur' {
        $script:First.Code | Should -Be 0 -Because $script:First.Output
    }

    It 'synchronise le kit en gardant state\ et sans .git' {
        $kitDir = Join-Path $script:Home2 '.claude-kit'
        Join-Path $kitDir 'wezterm/wezterm.lua' | Should -Exist
        Join-Path $kitDir 'state/last-retro.txt' | Should -Exist
        Join-Path $kitDir 'ancien-fichier.txt' | Should -Not -Exist
        Join-Path $kitDir '.git' | Should -Not -Exist
    }

    It 'pose .wezterm.lua autonome : la config complète du kit, sans dofile vers un chemin du profil' {
        $path = Join-Path $script:Home2 '.wezterm.lua'
        $lua = [IO.File]::ReadAllText($path)
        $lua | Should -Match '^-- claude-windows-kit'
        $lua | Should -Not -Match 'dofile\(\[\['
        $lua.EndsWith([IO.File]::ReadAllText((Join-Path $script:Repo 'wezterm/wezterm.lua'))) | Should -BeTrue
        $luac = Get-Command luac -ErrorAction SilentlyContinue
        if ($luac) {
            & $luac.Source -p $path
            $LASTEXITCODE | Should -Be 0
        }
    }

    It 'fusionne settings.json et le sauvegarde' {
        $s = Get-Json (Join-Path $script:Home2 '.claude/settings.json')
        $s.model | Should -Be 'opus'
        $s.preferredNotifChannel | Should -Be 'terminal_bell'
        @($s.permissions.allow) | Should -Be @('WebSearch', 'Read', 'Bash(py:*)')
        $s.statusLine.command | Should -Match '\.claude-kit/statusline/statusline\.ps1$'
        # Les hooks de l'utilisateur restent, celui du kit s'ajoute.
        @($s.hooks.SessionStart | ForEach-Object { $_.hooks[0].command }) | Should -Be @('mon-hook', 'kit-hook')
        $s.hooks.Stop[0].hooks[0].command | Should -Be 'mon-stop'
        Join-Path $script:Home2 '.claude-kit/state/kit-origine.json' | Should -Exist
        @(Get-ChildItem (Join-Path $script:Home2 '.claude') -Filter 'settings.json.bak-*') | Should -Not -BeNullOrEmpty
        Join-Path $script:Home2 '.claude-kit/state/kit-settings.json' | Should -Exist
        Join-Path $script:Home2 '.claude-kit/state/settings-backup-avant-kit.txt' | Should -Exist
        # Pas de BOM : Claude Code lit settings.json avec un parseur JSON strict.
        ([IO.File]::ReadAllBytes((Join-Path $script:Home2 '.claude/settings.json')))[0] | Should -Be ([byte][char]'{')
    }

    It 'copie CLAUDE.md, les skills et les agents du kit, et laisse ceux de l''utilisateur' {
        Join-Path $script:Home2 '.claude/CLAUDE.md' | Should -Exist
        Join-Path $script:Home2 '.claude/skills/challenger/SKILL.md' | Should -Exist
        Join-Path $script:Home2 '.claude/agents/analyste.md' | Should -Exist
        Join-Path $script:Home2 '.claude/skills/mon-skill/SKILL.md' | Should -Exist
    }

    It 'note les plugins à refaire quand claude est introuvable' {
        $pending = [IO.File]::ReadAllText((Join-Path $script:Home2 '.claude-kit/state/pending-plugins.txt'))
        $pending | Should -Match 'marketplace anthropics/claude-plugins-official'
        $pending | Should -Match 'plugin document-skills@anthropic-agent-skills'
    }

    It 'crée le dossier de travail' {
        Join-Path $script:Home2 'Claude' | Should -Exist
    }

    It 'est relançable : garde le CLAUDE.md modifié, met à jour les skills, garde la sauvegarde d''avant le kit' {
        Write-Fixture (Join-Path $script:Home2 '.claude/CLAUDE.md') 'réécrit par l''analyseur'
        $before = [IO.File]::ReadAllText((Join-Path $script:Home2 '.claude-kit/state/settings-backup-avant-kit.txt'))
        Write-Fixture (Join-Path $script:Src 'claude/skills/challenger/SKILL.md') "---`nname: challenger`n---`nv2`n"
        Start-Sleep -Seconds 1 # nom de sauvegarde à la seconde
        $r = Invoke-KitScript (Join-Path $script:Src 'update.ps1') $script:Env
        $r.Code | Should -Be 0 -Because $r.Output
        [IO.File]::ReadAllText((Join-Path $script:Home2 '.claude/CLAUDE.md')) | Should -Be 'réécrit par l''analyseur'
        [IO.File]::ReadAllText((Join-Path $script:Home2 '.claude/skills/challenger/SKILL.md')) | Should -Match 'v2'
        [IO.File]::ReadAllText((Join-Path $script:Home2 '.claude-kit/state/settings-backup-avant-kit.txt')) | Should -Be $before
        $s = Get-Json (Join-Path $script:Home2 '.claude/settings.json')
        @($s.permissions.allow) | Should -Be @('WebSearch', 'Read', 'Bash(py:*)')
        @($s.hooks.SessionStart) | Should -HaveCount 2
        $s.model | Should -Be 'opus'
    }

    It 'uninstall.ps1 retire le kit et ses réglages, et garde le travail et les skills de l''utilisateur' {
        $r = Invoke-KitScript (Join-Path $script:Home2 '.claude-kit/uninstall.ps1') @{ USERPROFILE = $script:Home2; CLAUDE_KIT_SOURCE = $null } @('-Oui')
        $r.Code | Should -Be 0 -Because $r.Output
        Join-Path $script:Home2 '.claude-kit' | Should -Not -Exist
        Join-Path $script:Home2 '.wezterm.lua' | Should -Not -Exist
        Join-Path $script:Home2 '.claude/skills/challenger' | Should -Not -Exist
        Join-Path $script:Home2 '.claude/agents/analyste.md' | Should -Not -Exist
        Join-Path $script:Home2 '.claude/skills/mon-skill/SKILL.md' | Should -Exist
        Join-Path $script:Home2 '.claude/CLAUDE.md' | Should -Exist
        Join-Path $script:Home2 'Claude' | Should -Exist
        $s = Get-Json (Join-Path $script:Home2 '.claude/settings.json')
        # Valeurs d'avant le kit rétablies, permissions et hooks d'avant le kit intacts.
        $s.model | Should -Be 'sonnet'
        $s.statusLine.command | Should -Be 'mon-statut.sh'
        $s.preferredNotifChannel | Should -Be 'auto'
        $s.Contains('env') | Should -BeFalse
        @($s.permissions.allow) | Should -Be @('WebSearch', 'Read')
        @($s.hooks.SessionStart | ForEach-Object { $_.hooks[0].command }) | Should -Be @('mon-hook')
        $s.hooks.Stop[0].hooks[0].command | Should -Be 'mon-stop'
        (ConvertTo-KitJson $s) | Should -Be (ConvertTo-KitJson (ConvertFrom-KitJson $script:UserSettings))
    }
}
