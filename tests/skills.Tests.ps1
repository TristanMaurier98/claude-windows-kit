# Tests des scripts des skills : rendu PowerPoint (sans PowerPoint) et sorties Python en cp1252.
#   pwsh -NoProfile -Command "Invoke-Pester -Path tests/skills.Tests.ps1 -Output Detailed"
# Les tests Python utilisent tests/.venv (python-pptx) ; sans lui, ils sont sautés.

BeforeDiscovery {
    $repo = Split-Path -Parent $PSScriptRoot
    $script:VenvPython = @('bin/python', 'Scripts/python.exe') | ForEach-Object { Join-Path $repo "tests/.venv/$_" } | Where-Object { Test-Path $_ } | Select-Object -First 1
}

BeforeAll {
    $script:Repo = Split-Path -Parent $PSScriptRoot
    $script:Python = @('bin/python', 'Scripts/python.exe') | ForEach-Object { Join-Path $script:Repo "tests/.venv/$_" } | Where-Object { Test-Path $_ } | Select-Object -First 1
}

Describe 'rendre_images.ps1 : PowerPoint mono-instance' {
    BeforeAll {
        # Charge seulement la fonction de fermeture (le script lance PowerPoint par COM).
        $path = Join-Path $script:Repo 'claude/skills/restitution-pptx/scripts/rendre_images.ps1'
        $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $fn = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Close-RenduPowerPoint' }, $true)
        . ([scriptblock]::Create($fn.Extent.Text))

        function Get-FakePowerPoint {
            $calls = New-Object System.Collections.ArrayList
            $pres = [pscustomobject]@{ Saved = 0; Calls = $calls }
            $pres | Add-Member ScriptMethod Close { [void]$this.Calls.Add('Close') }
            $pres | Add-Member ScriptMethod Save { [void]$this.Calls.Add('Save') }
            $app = [pscustomobject]@{ Calls = $calls }
            $app | Add-Member ScriptMethod Quit { [void]$this.Calls.Add('Quit') }
            return @{ App = $app; Pres = $pres; Calls = $calls }
        }
    }
    It 'si PowerPoint tournait avant, ferme seulement la présentation ouverte, sans Quit ni enregistrement' {
        $f = Get-FakePowerPoint
        Close-RenduPowerPoint $f.App $f.Pres $true
        @($f.Calls) | Should -Be @('Close')
        $f.Pres.Saved | Should -Be -1
    }
    It 'si le script a démarré PowerPoint, le quitte après avoir fermé la présentation' {
        $f = Get-FakePowerPoint
        Close-RenduPowerPoint $f.App $f.Pres $false
        @($f.Calls) | Should -Be @('Close', 'Quit')
    }
    It 'vérifie l instance avant de créer l objet COM, et ouvre en lecture seule sans fenêtre' {
        $text = [IO.File]::ReadAllText((Join-Path $script:Repo 'claude/skills/restitution-pptx/scripts/rendre_images.ps1'))
        $text.IndexOf('Get-Process -Name POWERPNT') | Should -BeLessThan $text.IndexOf('New-Object -ComObject PowerPoint.Application')
        $text | Should -Match 'Presentations\.Open\(\$Pptx, -1, 0, 0\)'
        ([regex]::Matches($text, '\.Quit\(\)')).Count | Should -Be 1
    }
}

Describe 'Scripts Python : sortie UTF-8 même dans un pipe cp1252 (Windows)' {
    It 'settings.json du kit pose PYTHONUTF8=1' {
        $s = [IO.File]::ReadAllText((Join-Path $script:Repo 'claude/settings.json')) | ConvertFrom-Json
        $s.env.PYTHONUTF8 | Should -Be '1'
    }
    It 'chaque script qui écrit sur la sortie reconfigure stdout et stderr en UTF-8' {
        foreach ($f in Get-ChildItem (Join-Path $script:Repo 'claude') -Recurse -Filter '*.py') {
            $text = [IO.File]::ReadAllText($f.FullName)
            if ($text -notmatch '\bprint\(|sys\.std(out|err)\.write') { continue }
            $text | Should -Match 'for _flux in \(sys\.stdout, sys\.stderr\):\s+try:\s+_flux\.reconfigure\(encoding="utf-8"\)' -Because $f.Name
        }
    }
    It 'verifier_pptx.py écrit « ≥ » dans un pipe cp1252 sans planter' -Skip:(-not $script:VenvPython) {
        $dir = Join-Path $TestDrive 'py'
        New-Item -ItemType Directory -Path $dir | Out-Null
        $deck = Join-Path $dir 'deck.pptx'
        $maker = Join-Path $dir 'make.py'
        [IO.File]::WriteAllText($maker, "import sys`nfrom pptx import Presentation`np = Presentation()`np.slides.add_slide(p.slide_layouts[5])`ns = p.slides.add_slide(p.slide_layouts[5])`ns.shapes.title.text = 'Cpk \u2265 1,33'`np.save(sys.argv[1])`n")
        & $script:Python -I $maker $deck
        $LASTEXITCODE | Should -Be 0
        $saved = @{ PYTHONIOENCODING = $env:PYTHONIOENCODING; PYTHONUTF8 = $env:PYTHONUTF8 }
        $env:PYTHONIOENCODING = 'cp1252'; $env:PYTHONUTF8 = $null
        $savedOut = [Console]::OutputEncoding
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
        try {
            $out = & $script:Python (Join-Path $script:Repo 'claude/skills/restitution-pptx/scripts/verifier_pptx.py') $deck 2>&1 | ForEach-Object { "$_" }
            $code = $LASTEXITCODE
        }
        finally {
            $env:PYTHONIOENCODING = $saved.PYTHONIOENCODING; $env:PYTHONUTF8 = $saved.PYTHONUTF8
            [Console]::OutputEncoding = $savedOut
        }
        ($out -join "`n") | Should -Not -Match 'UnicodeEncodeError'
        $code | Should -Be 1
        ($out -join "`n") | Should -Match '≥ 1,33'
    }
}
