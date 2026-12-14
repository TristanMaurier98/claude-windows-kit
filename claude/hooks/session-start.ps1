# Hook SessionStart (démarrage uniquement) du kit Claude Code pour Windows.
# Si la dernière rétro (<kit>\state\last-retro.txt, date ISO écrite par le skill ameliorer) manque
# ou date de plus de 7 jours, ajoute une ligne de contexte qui propose /ameliorer. Sinon, ne dit rien.
# Compatible Windows PowerShell 5.1 et pwsh 7. Ne bloque jamais la session : sort toujours avec 0.
# Format de sortie : https://code.claude.com/docs/en/hooks#sessionstart-decision-control

$ErrorActionPreference = 'SilentlyContinue'
try {
    $kit = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $marker = Join-Path (Join-Path $kit 'state') 'last-retro.txt'
    $last = $null
    if (Test-Path -LiteralPath $marker) {
        $text = ([System.IO.File]::ReadAllText($marker)).Trim()
        $d = [DateTime]::MinValue
        if ([DateTime]::TryParse($text, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$d)) {
            $last = $d
        } else {
            $last = (Get-Item -LiteralPath $marker).LastWriteTime
        }
    }
    if ($null -eq $last -or ((Get-Date) - $last).TotalDays -gt 7) {
        # JSON en ASCII pur (accents en \u00XX) : aucune dépendance à la page de code de la console.
        $json = '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"Kit : aucune r\u00e9tro depuis plus de 7 jours. Propose en une phrase, sans insister, de lancer /ameliorer."}}'
        [Console]::Out.Write($json)
    }
} catch {
    exit 0
}
exit 0
