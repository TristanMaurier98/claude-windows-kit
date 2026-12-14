# Status line du kit Claude Code pour Windows.
# Lit le JSON de session sur l'entrée standard et affiche une ligne en couleurs ANSI :
#   Opus 5.5 · moyen │ Mission │ ctx ▰▰▰▱▱▱▱▱ 38% 76k │ cache ▰▰▰▰▱▱ 41 min │ 5h 23% ↻14:30 · 7j 41% ↻ven 09:00 │ ≈1,23 $
# Compatible Windows PowerShell 5.1 et pwsh 7, sans module. Ne plante jamais : chaque segment est
# protégé, le script affiche ce qu'il a et sort avec 0.
# Variables facultatives :
#   CLAUDE_KIT_ASCII=1           barres et séparateurs en ASCII (police sans ▰ ▱ │ ↻)
#   CLAUDE_KIT_CACHE_TTL_MIN=60  durée du cache quand le JSON ne la donne pas (repli transcript)
# Schéma du JSON : https://code.claude.com/docs/en/statusline#available-data

$ErrorActionPreference = 'SilentlyContinue'
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
$Parts = New-Object System.Collections.ArrayList

function Write-Utf8Line([string]$text) {
    # Octets UTF-8 écrits directement : ne dépend pas de la page de code de la console (5.1).
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($text + "`n")
        $out = [Console]::OpenStandardOutput()
        $out.Write($bytes, 0, $bytes.Length)
        $out.Flush()
    } catch {
        [Console]::Out.WriteLine($text)
    }
}

function Read-Stdin {
    try {
        $ms = New-Object System.IO.MemoryStream
        [Console]::OpenStandardInput().CopyTo($ms)
        $text = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        return $text
    } catch {
        return ''
    }
}

function Get-Num($value) {
    if ($null -eq $value) { return $null }
    $d = 0.0
    if ([double]::TryParse([string]$value, [System.Globalization.NumberStyles]::Float, $Inv, [ref]$d)) { return $d }
    return $null
}

function Format-TokenCount([double]$n) {
    if ($n -ge 1000000) { return ([math]::Round($n / 1000000, 1)).ToString($Inv) + 'M' }
    if ($n -ge 1000) { return ([math]::Round($n / 1000)).ToString($Inv) + 'k' }
    return ([math]::Round($n)).ToString($Inv)
}

function Get-Level([double]$pct) {
    if ($pct -ge 85) { return $C_RED }
    if ($pct -ge 60) { return $C_YEL }
    return $C_GRN
}

function Get-Bar([double]$fraction, [int]$cells) {
    if ($fraction -lt 0) { $fraction = 0 }
    if ($fraction -gt 1) { $fraction = 1 }
    $filled = [int][math]::Ceiling($fraction * $cells)
    return ($FULL * $filled) + ($EMPTY * ($cells - $filled))
}

function Add-Part([string]$name, [string]$text, [string]$plain, [string]$shortText, [string]$shortPlain) {
    [void]$Parts.Add(@{ Name = $name; Text = $text; Plain = $plain; ShortText = $shortText; ShortPlain = $shortPlain })
}

function Join-Part([string]$sep) {
    $texts = New-Object System.Collections.ArrayList
    foreach ($p in $Parts) { [void]$texts.Add($p.Text) }
    return ($texts -join $sep)
}

try {
    $E = [char]27
    $RESET = "$E[0m"
    $C_DIM = "$E[38;2;128;128;150m"
    $C_TXT = "$E[38;2;235;235;240m"
    $C_ACC = "$E[38;2;133;138;255m"
    $C_GRN = "$E[38;2;10;191;131m"
    $C_YEL = "$E[38;2;250;201;57m"
    $C_RED = "$E[38;2;255;95;95m"
    if ($env:CLAUDE_KIT_ASCII -eq '1') {
        $FULL = '#'; $EMPTY = '-'; $SEP = ' | '; $DOT = ' - '; $RST = '@'; $APPROX = '~'
    } else {
        $FULL = [string][char]0x25B0; $EMPTY = [string][char]0x25B1
        $SEP = ' ' + [char]0x2502 + ' '; $DOT = ' ' + [char]0x00B7 + ' '
        $RST = [string][char]0x21BB; $APPROX = [string][char]0x2248
    }
    $e_acute = [string][char]0x00E9
    $e_grave = [string][char]0x00E8

    $raw = Read-Stdin
    $j = $null
    if ($raw.Trim().Length -gt 0) {
        try { $j = ConvertFrom-Json -InputObject $raw } catch { $j = $null }
    }
    $now = [double][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

    if ($null -ne $j) {
        # Modèle + effort
        try {
            $model = [string]$j.model.display_name
            if ($model -eq '') { $model = [string]$j.model.id }
            if ($model -ne '') {
                $label = $model
                $effort = [string]$j.effort.level
                if ($effort -ne '') {
                    $names = @{ low = 'bas'; medium = 'moyen'; high = 'haut'; xhigh = 'tr' + $e_grave + 's haut'; max = 'max' }
                    $effortName = $names[$effort]
                    if (-not $effortName) { $effortName = $effort }
                    $label = $model + $DOT + $effortName
                }
                Add-Part 'model' "$C_TXT$label$RESET" $label
            }
        } catch { $null = $_ }

        # Dossier courant (dernier élément du chemin)
        try {
            $dir = [string]$j.workspace.current_dir
            if ($dir -eq '') { $dir = [string]$j.cwd }
            $leaf = ''
            foreach ($seg in $dir.Split([char[]]@('\', '/'))) { if ($seg -ne '') { $leaf = $seg } }
            if ($leaf -ne '') { Add-Part 'dir' "$C_ACC$leaf$RESET" $leaf }
        } catch { $null = $_ }

        # Fenêtre de contexte : used_percentage est rapporté à la fenêtre d'auto-compact,
        # donc 100 % = compactage automatique. Rouge dès 85 %.
        $cw = $j.context_window
        try {
            $pct = Get-Num $cw.used_percentage
            $tok = Get-Num $cw.total_input_tokens
            $size = Get-Num $cw.context_window_size
            if ($null -eq $pct -and $null -ne $tok -and $null -ne $size -and $size -gt 0) { $pct = 100.0 * $tok / $size }
            if ($null -ne $pct) {
                $col = Get-Level $pct
                $bar = Get-Bar ($pct / 100.0) 8
                $p = ([math]::Round($pct)).ToString($Inv) + '%'
                $t = ''
                if ($null -ne $tok -and $tok -gt 0) { $t = ' ' + (Format-TokenCount $tok) }
                Add-Part 'ctx' "${C_DIM}ctx $col$bar $p$RESET$C_DIM$t$RESET" "ctx $bar $p$t"
            }
        } catch { $null = $_ }

        # Cache de prompt : compte à rebours jusqu'à expires_at ; expiré = la prochaine requête relit tout.
        try {
            $pc = $j.prompt_cache
            $ttlMin = Get-Num $env:CLAUDE_KIT_CACHE_TTL_MIN
            if ($null -eq $ttlMin -or $ttlMin -le 0) { $ttlMin = 60 }
            $total = $ttlMin * 60.0
            if ($pc.ttl -eq '5m') { $total = 300.0 } elseif ($pc.ttl -eq '1h') { $total = 3600.0 }
            $exp = Get-Num $pc.expires_at
            $show = ($null -ne $pc -and $pc.caching_observed -ne $false)
            if ($null -eq $pc -and [string]$j.transcript_path -ne '') {
                # Repli pour les versions sans prompt_cache : dernière réponse du transcript + durée du cache.
                $tp = [string]$j.transcript_path
                if ([System.IO.File]::Exists($tp)) {
                    $fs = [System.IO.File]::Open($tp, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                    try {
                        $len = [long][math]::Min([double]400000, [double]$fs.Length)
                        [void]$fs.Seek(-$len, [System.IO.SeekOrigin]::End)
                        $buf = New-Object byte[] $len
                        $read = $fs.Read($buf, 0, [int]$len)
                        $tail = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
                    } finally {
                        $fs.Dispose()
                    }
                    $lines = $tail.Split([char]10)
                    for ($i = $lines.Length - 1; $i -ge 0; $i--) {
                        if ($lines[$i].Contains('"type":"assistant"')) {
                            $m = [regex]::Match($lines[$i], '"timestamp":"([^"]+)"')
                            $dto = [DateTimeOffset]::MinValue
                            if ($m.Success -and [DateTimeOffset]::TryParse($m.Groups[1].Value, $Inv, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dto)) {
                                $exp = [double]$dto.ToUnixTimeSeconds() + $total
                                $show = $true
                            }
                            break
                        }
                    }
                }
            }
            if ($show) {
                $left = 0.0
                if ($null -ne $exp) { $left = [math]::Min($total, [math]::Max([double]0, [double]($exp - $now))) }
                if ($left -gt 0) {
                    $frac = $left / $total
                    $col = $C_GRN
                    if ($frac -le 0.2) { $col = $C_RED } elseif ($frac -le 0.5) { $col = $C_YEL }
                    $bar = Get-Bar $frac 6
                    if ($left -lt 60) { $mins = '<1 min' } else { $mins = ([math]::Floor($left / 60)).ToString($Inv) + ' min' }
                    Add-Part 'cache' "${C_DIM}cache $col$bar $mins$RESET" "cache $bar $mins"
                } else {
                    $re = Get-Num $pc.recache_tokens_if_cold
                    if ($null -eq $re) { $re = Get-Num $cw.total_input_tokens }
                    $msg = 'cache expir' + $e_acute + $DOT + 'relecture '
                    if ($null -ne $re -and $re -gt 0) { $msg += Format-TokenCount $re } else { $msg += 'compl' + $e_grave + 'te' }
                    Add-Part 'cache' "$C_RED$msg$RESET" $msg
                }
            }
        } catch { $null = $_ }

        # Limites 5 h et 7 j : % utilisé, heure locale de réinitialisation
        try {
            $days = @('dim', 'lun', 'mar', 'mer', 'jeu', 'ven', 'sam')
            $full = New-Object System.Collections.ArrayList
            $fullPlain = New-Object System.Collections.ArrayList
            $short = New-Object System.Collections.ArrayList
            $shortPlain = New-Object System.Collections.ArrayList
            foreach ($w in @('five_hour', 'seven_day')) {
                $win = $j.rate_limits.$w
                $u = Get-Num $win.used_percentage
                if ($null -eq $u) { continue }
                $tag = '5h'
                if ($w -eq 'seven_day') { $tag = '7j' }
                $when = ''
                $r = Get-Num $win.resets_at
                if ($null -ne $r -and $r -gt $now) {
                    $local = [DateTimeOffset]::FromUnixTimeSeconds([long]$r).ToLocalTime()
                    $hm = $local.ToString('HH:mm', $Inv)
                    if ($w -eq 'five_hour') { $when = " $RST$hm" } else { $when = " $RST" + $days[[int]$local.DayOfWeek] + " $hm" }
                }
                $up = ([math]::Round($u)).ToString($Inv) + '%'
                $lvl = Get-Level $u
                [void]$full.Add("$C_DIM$tag $lvl$up$RESET$C_DIM$when$RESET")
                [void]$fullPlain.Add("$tag $up$when")
                [void]$short.Add("$C_DIM$tag $lvl$up$RESET")
                [void]$shortPlain.Add("$tag $up")
            }
            if ($full.Count -gt 0) {
                $dsep = "$C_DIM$DOT$RESET"
                Add-Part 'limits' ($full -join $dsep) ($fullPlain -join $DOT) ($short -join $dsep) ($shortPlain -join $DOT)
            }
        } catch { $null = $_ }

        # Coût estimé de la session (prix public : indicatif sur un abonnement)
        try {
            $cost = Get-Num $j.cost.total_cost_usd
            if ($null -ne $cost) {
                $c = $APPROX + $cost.ToString('0.00', $Inv).Replace('.', ',') + ' $'
                Add-Part 'cost' "$C_DIM$c$RESET" $c
            }
        } catch { $null = $_ }
    }

    if ($Parts.Count -eq 0) { Add-Part 'model' "${C_TXT}Claude$RESET" 'Claude' }

    # Largeur : Claude Code donne COLUMNS ; 4 colonnes de marge, puis on sacrifie dans l'ordre
    # le coût, le dossier, les heures de réinitialisation, les limites, le cache.
    try {
        $cols = Get-Num $env:COLUMNS
        if ($null -ne $cols -and $cols -gt 20) {
            $max = $cols - 4
            foreach ($drop in @('cost', 'dir', 'limits-short', 'limits', 'cache')) {
                $width = $SEP.Length * ($Parts.Count - 1)
                foreach ($p in $Parts) { $width += $p.Plain.Length }
                if ($width -le $max) { break }
                $name = $drop.Replace('-short', '')
                $victim = $null
                foreach ($p in $Parts) { if ($p.Name -eq $name) { $victim = $p } }
                if ($null -eq $victim) { continue }
                if ($drop -ne $name) {
                    if ($victim.ShortPlain) { $victim.Text = $victim.ShortText; $victim.Plain = $victim.ShortPlain }
                } else {
                    [void]$Parts.Remove($victim)
                }
            }
        }
    } catch { $null = $_ }

    Write-Utf8Line (Join-Part "$C_DIM$SEP$RESET")
} catch {
    if ($Parts.Count -gt 0) { Write-Utf8Line (Join-Part ' | ') } else { Write-Utf8Line 'Claude' }
}
exit 0
