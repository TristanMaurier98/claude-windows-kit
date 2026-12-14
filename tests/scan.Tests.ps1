#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }
# Tests de analyse/scan.ps1 : faux export claude.ai, fausse config Desktop avec un secret,
# faux dossiers de travail. Lancer : Invoke-Pester -Path tests/scan.Tests.ps1 -Output Detailed

BeforeAll {
    $script:Scan = Join-Path (Split-Path -Parent $PSScriptRoot) 'analyse/scan.ps1'
    $script:Root = Join-Path ([IO.Path]::GetTempPath()) ('scan-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:Root | Out-Null

    $script:Secret = 'ghp_SECRETVALUE1234567890abcdefXYZ'
    $script:ArgSecret = 'clair-mais-secret-apres-flag'
    $script:Email = 'jean.dupont@client-confidentiel.fr'
    $script:LongTail = 'FINDUTEXTECONFIDENTIEL'

    # --- faux export claude.ai
    $exportDir = Join-Path $script:Root 'export'
    New-Item -ItemType Directory -Path $exportDir | Out-Null
    $long = ('Voici les données brutes de production ligne 3 ' * 120) + $script:LongTail
    $convs = @(
        [ordered]@{
            uuid = 'c1'; name = 'Analyse TRS ligne 3'; created_at = '2026-03-02T09:15:00.123456Z'; updated_at = '2026-03-02T10:00:00Z'
            chat_messages = @(
                [ordered]@{ uuid = 'm1'; sender = 'human'; text = "Peux-tu calculer le TRS et faire un Pareto des arrêts ? Contact : $($script:Email)"; created_at = '2026-03-02T09:15:00Z'
                    attachments = @([ordered]@{ file_name = 'arrets.xlsx'; file_size = 1200; file_type = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'; extracted_content = $long })
                    files = @() },
                [ordered]@{ uuid = 'm2'; sender = 'assistant'; text = 'Voici le Pareto.'; attachments = @(); files = @() }
            )
        },
        [ordered]@{
            uuid = 'c2'; name = 'Capabilité Cpk presse'; created_at = '2026-05-10T08:00:00Z'; updated_at = '2026-05-10T08:30:00Z'
            chat_messages = @(
                [ordered]@{ uuid = 'm3'; sender = 'human'; text = ''; content = @([ordered]@{ type = 'text'; text = 'Peux-tu calculer la capabilité Cpk de ces mesures en DMAIC ?' }); attachments = @(); files = @([ordered]@{ file_name = 'mesures.csv' }) },
                [ordered]@{ uuid = 'm4'; sender = 'assistant'; text = 'Cpk = 1,12.'; attachments = @(); files = @() }
            )
        },
        [ordered]@{
            uuid = 'c3'; name = 'Préparer séance de coaching'; created_at = '2026-06-01T07:00:00Z'
            chat_messages = @(
                [ordered]@{ uuid = 'm5'; sender = 'human'; text = $long; attachments = @(); files = @([ordered]@{ file_name = 'restitution.pptx' }) }
            )
        }
    )
    $projects = @(
        [ordered]@{ uuid = 'p1'; name = 'Mission usine Nord'; description = 'Diagnostic Lean'; is_starter_project = $false
            prompt_template = ('Tu es mon assistant Lean. ' * 60)
            created_at = '2026-01-01T00:00:00Z'
            docs = @([ordered]@{ uuid = 'd1'; filename = 'cahier-des-charges.pdf'; content = $long }) }
    )
    [IO.File]::WriteAllText((Join-Path $exportDir 'conversations.json'), (ConvertTo-Json -InputObject $convs -Depth 10), [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $exportDir 'projects.json'), (ConvertTo-Json -InputObject $projects -Depth 10), [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $exportDir 'users.json'), '[{"full_name":"Jean Test","email_address":"x@y.z"}]', [Text.Encoding]::UTF8)
    $script:ExportDir = $exportDir
    $script:Zip = Join-Path $script:Root 'data-2026-12-01.zip'
    Compress-Archive -Path (Join-Path $exportDir '*') -DestinationPath $script:Zip

    # --- fausse config Claude Desktop
    $desk = Join-Path $script:Root 'AppData/Claude'
    New-Item -ItemType Directory -Path (Join-Path $desk 'Claude Extensions/ant.dir.excel') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $desk 'Claude Extensions Settings') -Force | Out-Null
    $cfg = [ordered]@{
        mcpServers = [ordered]@{
            github = [ordered]@{ command = 'npx'; args = @('-y', '@modelcontextprotocol/server-github'); env = [ordered]@{ GITHUB_PERSONAL_ACCESS_TOKEN = $script:Secret } }
            outil  = [ordered]@{ command = 'C:\Tools\node.exe'; args = @('serveur.js', '--api-key', $script:ArgSecret) }
        }
    }
    [IO.File]::WriteAllText((Join-Path $desk 'claude_desktop_config.json'), (ConvertTo-Json $cfg -Depth 6), [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $desk 'Claude Extensions/ant.dir.excel/manifest.json'), '{"name":"excel","display_name":"Excel","description":"Lit des classeurs","tools":[{"name":"read"}]}', [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText((Join-Path $desk 'Claude Extensions Settings/ant.dir.excel.json'), ('{"userConfig":{"key":"' + $script:Secret + '"}}'), [Text.Encoding]::UTF8)
    $script:Desk = $desk

    # --- faux dossiers de travail
    $docs = Join-Path $script:Root 'Documents'
    $mission = Join-Path $docs 'Missions/UsineNord/Analyses'
    New-Item -ItemType Directory -Path $mission -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $docs 'Modeles') -Force | Out-Null
    foreach ($n in @('arrets.xlsx', 'mesures.csv', 'restitution v1.pptx', 'restitution v2.pptx', 'restitution v3.pptx')) {
        Set-Content -LiteralPath (Join-Path $mission $n) -Value 'CONTENU-CLIENT-SECRET' -Encoding UTF8
    }
    Set-Content -LiteralPath (Join-Path $docs 'Modeles/Charte cabinet.potx') -Value 'x' -Encoding UTF8
    $old = Join-Path $docs 'ancien.docx'
    Set-Content -LiteralPath $old -Value 'x' -Encoding UTF8
    (Get-Item -LiteralPath $old).LastWriteTime = (Get-Date).AddYears(-2)
    $script:Docs = $docs

    $script:Out = Join-Path $script:Root 'out/scan.json'
    & $script:Scan -Export $script:Zip -Out $script:Out -DesktopConfigDir $script:Desk -WorkRoots @($script:Docs) -MaxSeconds 30 | Out-Null
    $script:Raw = [IO.File]::ReadAllText($script:Out, [Text.Encoding]::UTF8)
    $script:J = $script:Raw | ConvertFrom-Json
}

AfterAll {
    if ($script:Root -and (Test-Path -LiteralPath $script:Root)) { Remove-Item -LiteralPath $script:Root -Recurse -Force }
}

Describe 'scan.ps1 : sortie' {
    It 'écrit un JSON valide, sans BOM, de moins de 16 Ko' {
        $bytes = [IO.File]::ReadAllBytes($script:Out)
        ($bytes[0] -eq 0xEF) | Should -BeFalse
        $bytes.Length | Should -BeLessThan (16 * 1024)
        $script:J.scan.version | Should -Be 1
    }
}

Describe 'scan.ps1 : export claude.ai (ZIP)' {
    It 'compte les conversations, les messages et la période' {
        $script:J.export.found | Should -BeTrue
        $script:J.export.conversations | Should -Be 3
        $script:J.export.messages | Should -Be 5
        $script:J.export.period.from | Should -Be '2026-03-02'
        $script:J.export.period.to | Should -Be '2026-06-01'
    }
    It 'classe les pièces jointes par type' {
        $types = @($script:J.export.attachments.by_type | ForEach-Object { $_.k })
        $types | Should -Contain 'xlsx'
        $types | Should -Contain 'csv'
        $types | Should -Contain 'pptx'
        $script:J.export.attachments.conversations_with | Should -Be 3
    }
    It 'repère les thèmes du métier' {
        $themes = @($script:J.export.themes | ForEach-Object { $_.k })
        $themes | Should -Contain 'trs_oee'
        $themes | Should -Contain 'six_sigma'
        $themes | Should -Contain 'coaching'
    }
    It 'lit le texte des blocs content quand text est vide' {
        ($script:J.export.first_requests -join ' ') | Should -Match 'capabilit'
    }
    It 'résume les projets avec des instructions tronquées et sans le contenu des documents' {
        $p = @($script:J.export.projects)[0]
        $p.name | Should -Be 'Mission usine Nord'
        $p.instructions.Length | Should -BeLessOrEqual 400
        $p.docs | Should -Be 1
        @($p.doc_types)[0].k | Should -Be 'pdf'
    }
    It 'accepte aussi un dossier dézippé' {
        $o2 = Join-Path $script:Root 'out/scan-dir.json'
        & $script:Scan -Export $script:ExportDir -Out $o2 -DesktopConfigDir $script:Desk -WorkRoots @($script:Docs) | Out-Null
        (Get-Content -LiteralPath $o2 -Raw | ConvertFrom-Json).export.conversations | Should -Be 3
    }
    It 'continue sans export' {
        $o3 = Join-Path $script:Root 'out/scan-none.json'
        & $script:Scan -Export 'none' -Out $o3 -DesktopConfigDir $script:Desk -WorkRoots @($script:Docs) | Out-Null
        (Get-Content -LiteralPath $o3 -Raw | ConvertFrom-Json).export.found | Should -BeFalse
    }
}

Describe 'scan.ps1 : confidentialité' {
    It 'ne recopie jamais un secret d env ni un argument suivant --api-key' {
        $script:Raw | Should -Not -Match ([regex]::Escape($script:Secret))
        $script:Raw | Should -Not -Match ([regex]::Escape($script:ArgSecret))
    }
    It 'garde le nom des variables d env, sans leur valeur' {
        $gh = @($script:J.desktop.mcp_servers) | Where-Object { $_.name -eq 'github' }
        $gh.env_keys | Should -Contain 'GITHUB_PERSONAL_ACCESS_TOKEN'
        @($script:J.desktop.mcp_servers).Count | Should -Be 2
    }
    It 'liste les extensions sans lire leurs réglages' {
        @($script:J.desktop.extensions | ForEach-Object { $_.name }) | Should -Contain 'Excel'
    }
    It 'masque les emails et tronque les longs textes' {
        $script:Raw | Should -Not -Match ([regex]::Escape($script:Email))
        $script:Raw | Should -Not -Match $script:LongTail
        $script:Raw | Should -Not -Match 'Jean Test'
    }
    It 'ne lit jamais le contenu des fichiers de travail' {
        $script:Raw | Should -Not -Match 'CONTENU-CLIENT-SECRET'
    }
}

Describe 'scan.ps1 : dossiers de travail' {
    It 'compte les fichiers par extension et récents' {
        $script:J.folders.files_total | Should -Be 7
        (@($script:J.folders.by_ext) | Where-Object { $_.k -eq 'pptx' }).n | Should -Be 3
        @($script:J.folders.recent_by_ext | ForEach-Object { $_.k }) | Should -Not -Contain 'docx'
    }
    It 'trouve le modèle .potx et les pptx récurrents' {
        @($script:J.folders.templates | ForEach-Object { $_.ext }) | Should -Contain 'potx'
        @($script:J.folders.pptx_recurring_names | ForEach-Object { $_.k }) | Should -Contain 'restitution'
    }
    It 'désigne les dossiers actifs sans chemin absolu' {
        ($script:J.folders.active_folders | ForEach-Object { $_.k }) -join ';' | Should -Match 'Documents.Missions.UsineNord'
        @($script:J.folders.templates)[0].path | Should -Be 'Documents\Modeles\Charte cabinet.potx'
        $script:J.export.source | Should -Be 'data-2026-12-01.zip'
    }
}

Describe 'scan.ps1 : plafond de taille' {
    It 'reste sous MaxKb avec un gros export' {
        $big = Join-Path $script:Root 'big'
        New-Item -ItemType Directory -Path $big | Out-Null
        $many = for ($i = 0; $i -lt 400; $i++) {
            [ordered]@{ uuid = "c$i"; name = "Conversation numéro $i sur la réduction des gaspillages atelier $i"
                created_at = (Get-Date '2025-01-01').AddDays($i).ToString('s') + 'Z'
                chat_messages = @([ordered]@{ sender = 'human'; text = "Demande $i : analyse le lot $i, mot$i terme$i vocabulaire$i spécifique$i"; attachments = @(); files = @() }) }
        }
        [IO.File]::WriteAllText((Join-Path $big 'conversations.json'), (ConvertTo-Json -InputObject @($many) -Depth 6), [Text.Encoding]::UTF8)
        $o4 = Join-Path $script:Root 'out/scan-big.json'
        & $script:Scan -Export $big -Out $o4 -DesktopConfigDir $script:Desk -WorkRoots @($script:Docs) -MaxKb 8 | Out-Null
        (Get-Item -LiteralPath $o4).Length | Should -BeLessOrEqual (8 * 1024)
        (Get-Content -LiteralPath $o4 -Raw | ConvertFrom-Json).export.conversations | Should -Be 400
    }
}
