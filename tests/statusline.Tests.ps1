# Tests Pester 5 de statusline/statusline.ps1.
# Lancer : Invoke-Pester ./tests/statusline.Tests.ps1 -Output Detailed
# Chaque cas envoie un JSON sur l'entrée standard d'un nouveau processus PowerShell, comme Claude Code.

BeforeAll {
    $script:Script = Join-Path (Split-Path -Parent $PSScriptRoot) 'statusline/statusline.ps1'
    $script:Exe = (Get-Process -Id $PID).Path
    $script:Now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

    function Invoke-StatusLine([string]$json, [hashtable]$envVars) {
        $saved = @{}
        if ($envVars) {
            foreach ($k in $envVars.Keys) {
                $saved[$k] = [Environment]::GetEnvironmentVariable($k)
                [Environment]::SetEnvironmentVariable($k, $envVars[$k])
            }
        }
        try {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $out = $json | & $script:Exe -NoProfile -ExecutionPolicy Bypass -File $script:Script
            $code = $LASTEXITCODE
            $sw.Stop()
        } finally {
            foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        }
        $lines = @($out | Where-Object { $_ -ne '' })
        $plain = ($lines -join "`n") -replace "$([char]27)\[[0-9;]*m", ''
        [pscustomobject]@{ Lines = $lines; Plain = $plain; Code = $code; Ms = $sw.ElapsedMilliseconds }
    }

    function Get-Sample([string]$kind) {
        $n = $script:Now
        $full = @{
            model          = @{ id = 'claude-opus-5-5'; display_name = 'Opus 5.5' }
            cwd            = 'C:\Users\x\Claude\Mission-Equipe'
            workspace      = @{ current_dir = 'C:\Users\x\Claude\Mission-Equipe' }
            effort         = @{ level = 'medium' }
            context_window = @{ total_input_tokens = 76000; context_window_size = 1000000; used_percentage = 38 }
            prompt_cache   = @{ warm = $true; caching_observed = $true; ttl = '1h'; expires_at = $n + 2460; recache_tokens_if_cold = 76000 }
            rate_limits    = @{
                five_hour = @{ used_percentage = 23.5; resets_at = $n + 5000 }
                seven_day = @{ used_percentage = 41.2; resets_at = $n + 300000 }
            }
            cost           = @{ total_cost_usd = 1.234 }
        }
        switch ($kind) {
            'complet' { return $full }
            'minimal' { return @{ model = @{ display_name = 'Opus' }; workspace = @{ current_dir = '/tmp/projet' } } }
            'absents' { return @{} }
            'nuls' {
                return @{ model = @{ display_name = 'Opus' }; context_window = @{ used_percentage = $null; current_usage = $null }; prompt_cache = @{ expires_at = $null; caching_observed = $true; warm = $false } }
            }
            'expire' {
                $full.prompt_cache.expires_at = $n - 30
                $full.prompt_cache.warm = $false
                return $full
            }
            'hautes' {
                $full.rate_limits.five_hour.used_percentage = 97
                $full.rate_limits.seven_day.used_percentage = 92
                $full.context_window.used_percentage = 96
                return $full
            }
        }
    }
}

Describe 'statusline.ps1' {
    Context 'Cas <Kind>' -ForEach @(
        @{ Kind = 'complet'; Expect = @('Opus 5.5', 'moyen', 'Mission-Equipe', 'ctx', '38%', '76k', 'cache', 'min', '5h 24%', '7j 41%', '1,23 $') }
        @{ Kind = 'minimal'; Expect = @('Opus', 'projet') }
        @{ Kind = 'absents'; Expect = @('Claude') }
        @{ Kind = 'nuls'; Expect = @('Opus', 'cache expir') }
        @{ Kind = 'expire'; Expect = @('cache expir', 'relecture 76k') }
        @{ Kind = 'hautes'; Expect = @('96%', '5h 97%', '7j 92%') }
    ) {
        BeforeAll {
            $script:R = Invoke-StatusLine ((Get-Sample $Kind) | ConvertTo-Json -Depth 6 -Compress) $null
        }
        It 'sort avec le code 0' { $script:R.Code | Should -Be 0 }
        It 'sort une seule ligne' { $script:R.Lines.Count | Should -Be 1 }
        It 'contient les segments attendus' {
            foreach ($e in $Expect) { $script:R.Plain | Should -BeLike "*$e*" }
        }
        It 'tourne en moins de 3 s' {
            Write-Information ("    {0} : {1} ms" -f $Kind, $script:R.Ms) -InformationAction Continue
            $script:R.Ms | Should -BeLessThan 3000
        }
    }

    It 'met le contexte en rouge près de l''auto-compact' {
        $r = Invoke-StatusLine ((Get-Sample 'hautes') | ConvertTo-Json -Depth 6 -Compress) $null
        ($r.Lines -join '') | Should -Match ([regex]::Escape("$([char]27)[38;2;255;95;95m") + '\S+ 96%')
    }

    It 'survit à un JSON invalide' {
        $r = Invoke-StatusLine 'pas du json {' $null
        $r.Code | Should -Be 0
        $r.Lines.Count | Should -Be 1
    }

    It 'survit à une entrée vide' {
        $r = Invoke-StatusLine '' $null
        $r.Code | Should -Be 0
        $r.Lines.Count | Should -Be 1
    }

    It 'passe en ASCII avec CLAUDE_KIT_ASCII=1' {
        $r = Invoke-StatusLine ((Get-Sample 'complet') | ConvertTo-Json -Depth 6 -Compress) @{ CLAUDE_KIT_ASCII = '1' }
        $r.Plain | Should -Match '^[\x20-\x7E]*$'
    }

    It 'raccourcit la ligne dans un terminal étroit' {
        $r = Invoke-StatusLine ((Get-Sample 'complet') | ConvertTo-Json -Depth 6 -Compress) @{ COLUMNS = '80' }
        $r.Plain.Length | Should -BeLessOrEqual 76
        $r.Plain | Should -BeLike '*ctx*'
    }

    It 'retombe sur le transcript quand prompt_cache manque' {
        $tp = Join-Path ([System.IO.Path]::GetTempPath()) ("sl-test-{0}.jsonl" -f [guid]::NewGuid())
        $ts = [DateTimeOffset]::UtcNow.AddMinutes(-10).ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        Set-Content -LiteralPath $tp -Encoding UTF8 -Value @(
            '{"type":"user","timestamp":"2020-01-01T00:00:00.000Z"}',
            ('{"type":"assistant","timestamp":"' + $ts + '"}')
        )
        try {
            $r = Invoke-StatusLine (@{ model = @{ display_name = 'Opus' }; transcript_path = $tp } | ConvertTo-Json -Compress) $null
            $r.Plain | Should -Match 'cache \S+ (49|50) min'
        } finally {
            Remove-Item -LiteralPath $tp -Force
        }
    }
}
