<#
.SYNOPSIS
    Résumé compact (quelques Ko de JSON) de l'usage de Claude et du poste de travail.

.DESCRIPTION
    Écrit scan.json après chaque section (export, desktop, dossiers, logiciels) : si le scan est
    coupé, le fichier garde ce qui est déjà fini (scan.complete = false).
    Ne lit jamais un fichier OneDrive non téléchargé (attributs Offline, RecallOnOpen,
    RecallOnDataAccess) : l'ouvrir lancerait son téléchargement.
    Lit, sans rien modifier :
      (a) l'export claude.ai (ZIP ou dossier) : conversations, période, titres, longueurs,
          pièces jointes par type, mots-clés, thèmes, demandes récurrentes, projets ;
      (b) la config Claude Desktop : serveurs MCP (jamais une valeur d'env), extensions ;
      (c) les dossiers de travail : métadonnées seulement (extensions, dossiers actifs, modèles) ;
      (d) les logiciels utiles présents.
    Tous les extraits de texte sont tronqués et nettoyés (emails, URL, numéros, jetons masqués).
    Compatible Windows PowerShell 5.1 et PowerShell 7, sans dépendance.

.PARAMETER Export
    Chemin de l'export claude.ai : fichier .zip ou dossier dézippé. « auto » (ou absent) : cherche le
    plus récent ZIP d'export dans Téléchargements (60 derniers jours). « none » : ignore l'export.
    Ne passe jamais une chaîne vide : Windows PowerShell 5.1 la supprime de la ligne de commande
    d'un programme externe (powershell.exe -File), et -Export prendrait l'argument suivant.

.PARAMETER MaxExportMb
    Au-delà de cette taille, conversations.json n'est pas chargé en entier : seules les
    SampleConversations premières conversations sont lues, en flux (échantillon signalé).

.PARAMETER ExportSeconds
    Durée maximale de l'analyse de l'export ; au-delà, le résumé porte sur ce qui a été lu.

.PARAMETER Out
    Fichier JSON produit. Par défaut %USERPROFILE%\.claude-kit\state\scan.json.

.PARAMETER DesktopConfigDir
    Dossier de config de Claude Desktop. Par défaut %APPDATA%\Claude (et la variante MSIX).

.PARAMETER WorkRoots
    Dossiers de travail à inventorier. Par défaut Documents, Bureau, Téléchargements, OneDrive.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scan.ps1 -Export "$HOME\Downloads\data-2026-12-01.zip"
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Paramètres lus par les fonctions et blocs du script (portée du script)')]
[CmdletBinding()]
param(
    [string]$Export = '',
    [string]$Out = '',
    [string]$DesktopConfigDir = '',
    [string[]]$WorkRoots = @(),
    [int]$RecentDays = 180,
    [int]$MaxFiles = 300000,
    [int]$MaxSeconds = 120,
    [int]$MaxKb = 16,
    [double]$MaxExportMb = 150,
    [int]$SampleConversations = 2000,
    [int]$ExportSeconds = 150
)

$ErrorActionPreference = 'Stop'
$script:Notes = New-Object System.Collections.Generic.List[string]
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture

# ---------------------------------------------------------------- utilitaires

function Get-HomeDir {
    if ($env:USERPROFILE) { return $env:USERPROFILE }
    return $HOME
}

function Add-Note([string]$Text) { $script:Notes.Add($Text) }

function Get-Prop($Obj, [string]$Name) {
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [System.Collections.IDictionary]) {
        # Hashtable / OrderedDictionary : Contains ; Dictionary<string,object> (5.1) : ContainsKey.
        if ($Obj -is [System.Collections.Hashtable] -or $Obj -is [System.Collections.Specialized.OrderedDictionary]) {
            if ($Obj.Contains($Name)) { return $Obj[$Name] }
            return $null
        }
        if ($Obj.ContainsKey($Name)) { return $Obj[$Name] }
        return $null
    }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function ConvertTo-Date($Value) {
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime() }
    if ($Value -is [datetimeoffset]) { return $Value.UtcDateTime }
    $dto = [datetimeoffset]::MinValue
    $ok = [datetimeoffset]::TryParse([string]$Value, $script:Inv,
        [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dto)
    if ($ok) { return $dto.UtcDateTime }
    return $null
}

# Masque ce qui ressemble à une donnée personnelle ou à un secret, puis tronque.
function Protect-Text([string]$Text, [int]$Max = 120) {
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = $Text
    if ($t.Length -gt ($Max * 4)) { $t = $t.Substring(0, $Max * 4) }
    $t = [regex]::Replace($t, '[\w.+-]+@[\w-]+(\.[\w-]+)+', '<email>')
    $t = [regex]::Replace($t, 'https?://\S+', '<url>')
    $t = [regex]::Replace($t, '\b(sk|pk|rk|ghp|gho|xox[bap]|AKIA|AIza)[-_A-Za-z0-9]{8,}', '<secret>')
    $t = [regex]::Replace($t, '\b(?=[A-Za-z0-9_\-]*\d)(?=[A-Za-z0-9_\-]*[A-Za-z])[A-Za-z0-9_\-]{24,}\b', '<secret>')
    $t = [regex]::Replace($t, '(\+?\d[\d .\-]{7,}\d)', '<num>')
    $t = [regex]::Replace($t, '\s+', ' ').Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max - 3).TrimEnd() + '...' }
    return $t
}

function Test-SecretLike([string]$Value) {
    if ([string]::IsNullOrEmpty($Value)) { return $false }
    if ($Value -match '(?i)(token|secret|password|passwd|apikey|api_key|api-key|bearer|authorization)') { return $true }
    if ($Value -match '^(sk|pk|rk|ghp|gho|xox[bap]|AKIA|AIza)[-_A-Za-z0-9]{6,}') { return $true }
    if ($Value -match '^[A-Za-z0-9_\-+/=.]{20,}$' -and $Value -match '\d' -and $Value -match '[A-Za-z]') { return $true }
    return $false
}

# Remplace le dossier personnel par %USERPROFILE% (évite le nom d'utilisateur dans le résumé).
function Hide-HomePath([string]$Path) {
    if ([string]::IsNullOrEmpty($Path)) { return $Path }
    $h = Get-HomeDir
    if ($h -and $Path.StartsWith($h, [System.StringComparison]::OrdinalIgnoreCase)) {
        return '%USERPROFILE%' + $Path.Substring($h.Length)
    }
    return $Path
}

# Fichier OneDrive « à la demande » pas présent sur le disque : l'ouvrir le téléchargerait.
# FILE_ATTRIBUTE_OFFLINE 0x1000, RECALL_ON_OPEN 0x40000, RECALL_ON_DATA_ACCESS 0x400000.
function Test-CloudOnly($Item) {
    if ($null -eq $Item) { return $false }
    $a = [int64]$Item.Attributes
    return (($a -band (0x1000 -bor 0x40000 -bor 0x400000)) -ne 0)
}

# Arguments d'un serveur MCP : options suivies d'un secret, identifiants dans une URL, chemins.
$script:SecretFlag = '(?i)^--?(p|pw|pwd|pass|key|auth|bearer|authorization|credentials?|[\w\-]*(password|passwd|secret|token|api[-_]?key|apikey))$'
$script:KnownProgram = '(?i)^[\w.\-]+\.(exe|cmd|bat|com|ps1|psm1|py|pyw|js|mjs|cjs|ts|jar|sh|rb|php|pl|dll)$'

function Test-SecretFlag([string]$Value) {
    return ($Value -match $script:SecretFlag)
}

# Un chemin absolu devient <chemin>, ou <chemin>\programme.ext s'il finit par un exécutable ou un
# script connu (le reste peut nommer un client : C:\Clients\<nom>\...).
function Get-ReducedPath([string]$Path) {
    $leaf = @($Path -split '[\\/]' | Where-Object { $_ }) | Select-Object -Last 1
    if ($leaf -and $leaf -match $script:KnownProgram) { return '<chemin>\' + $leaf }
    return '<chemin>'
}

function Protect-McpArg([string]$Value) {
    if ([string]::IsNullOrEmpty($Value)) { return $Value }
    $v = $Value
    # --password=valeur, --token=valeur...
    $m = [regex]::Match($v, '^(--?[\w\-]+)=')
    if ($m.Success -and (Test-SecretFlag $m.Groups[1].Value)) { return $m.Groups[1].Value + '=<masqué>' }
    # schéma://utilisateur:motdepasse@ et schéma://utilisateur@
    $v = [regex]::Replace($v, '(?i)\b([a-z][a-z0-9+.\-]*://)[^/\s@]+@', '$1<masqué>@')
    # utilisateur@hôte sans point (localhost, serveur interne) : l'email n'est pas reconnu ailleurs.
    $v = [regex]::Replace($v, '(?<![\w.+\-])[\w.+\-]+@(?=[\w\-]+([:/\s]|$))', '<masqué>@')
    # Argument entier = chemin absolu (espaces permis), sinon chemins absolus inclus.
    if ($v -match '^([A-Za-z]:[\\/]|\\\\|/[^/\s]+/|~[\\/]|%\w+%)') { return (Get-ReducedPath $v) }
    $v = [regex]::Replace($v, '(?i)(?<![\w])([a-z]:[\\/]|\\\\)[^\s"''<>|;,]*', { param($x) Get-ReducedPath $x.Value })
    return $v
}

function Get-Top($Counter, [int]$N) {
    $list = New-Object System.Collections.Generic.List[object]
    $sorted = $Counter.GetEnumerator() | Sort-Object -Property @{Expression = { $_.Value }; Descending = $true }, @{Expression = { $_.Key }; Descending = $false } | Select-Object -First $N
    foreach ($e in $sorted) { $list.Add([ordered]@{ k = [string]$e.Key; n = [int]$e.Value }) }
    return $list.ToArray()
}

function Add-Count($Counter, [string]$Key, [int]$By = 1) {
    if ([string]::IsNullOrEmpty($Key)) { return }
    if ($Counter.ContainsKey($Key)) { $Counter[$Key] = $Counter[$Key] + $By } else { $Counter[$Key] = $By }
}

$script:StopWords = @{}
$stop = @'
alors aussi autre autres avant avec avoir bien cela celle celui cette ceux chaque comme comment dans depuis donc dont elle elles encore entre est etre être fait faire faut leur leurs mais meme même mes moins mon nous notre nos par pas peut peux plus pour pourquoi pourrais pourrait quand que quel quelle quelles quels qui quoi sans ses son sont sous sur tes ton tous tout toute toutes très tres une vers voici voila voilà vos votre vous ceci celles chez était étaient serait sera ont avez avons suis peux veux voudrais merci bonjour salut stp svp aide aider besoin peux-tu pouvez-vous moi toi lui ils ces cet aux des les la le un du de et en à au ou où si ne se sa ce il on je tu y a d l j qu n s c m t ici là ainsi donc car ceux-ci afin selon fois très bon bonne non oui ok juste exemple partir point faire fais fait voir mettre prendre donner dire
about after again also and any are because been before being between both but can could did does doing down each few for from further had has have having her here hers him his how into its itself just more most other our ours out over own same she should some such than that the their theirs them then there these they this those through too under until very was were what when where which while who whom why will with would you your yours please thanks thank help need want like make using use get
'@
foreach ($w in ($stop -split '\s+')) { if ($w) { $script:StopWords[$w] = $true } }

function Get-TokenList([string]$Text) {
    $res = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrEmpty($Text)) { return , $res }
    $t = $Text
    if ($t.Length -gt 3000) { $t = $t.Substring(0, 3000) }
    $t = [regex]::Replace($t, 'https?://\S+|[\w.+-]+@[\w-]+(\.[\w-]+)+', ' ')
    foreach ($m in [regex]::Matches($t.ToLowerInvariant(), "\p{L}[\p{L}\-']{2,}")) {
        $w = $m.Value.Trim("-'")
        if ($w.Length -lt 4 -or $w.Length -gt 30) { continue }
        if ($script:StopWords.ContainsKey($w)) { continue }
        $res.Add($w)
    }
    return , $res
}

# Thèmes du métier : un thème compte une conversation si l'un de ses motifs y apparaît.
$script:Themes = [ordered]@{
    lean               = '\blean\b|kaizen|\b5s\b|gemba|kanban|\bmuda|\bsmed\b|juste[- ]à[- ]temps|flux tiré|hoshin|standard work|travail standardisé'
    six_sigma          = 'six sigma|\b6 ?sigma|dmaic|\bcpk\b|\bppk\b|capabilit|\bmsa\b|r&r|anova|plan d.expériences|\bdoe\b|régression|regression|test d.hypoth'
    spc_cartes         = 'carte de contr|cartes de contr|control chart|\bspc\b|limites? de contr|\bmsp\b'
    vsm_flux           = '\bvsm\b|value stream|cartographie|chaîne de valeur|takt|lead ?time|temps de cycle|goulot|flux'
    trs_oee            = '\btrs\b|\boee\b|\btrg\b|taux de rendement|disponibilité|performance machine'
    causes_racines     = 'ishikawa|5 ?pourquoi|5 ?why|cause[s]? racine|root cause|\b8d\b|\ba3\b|amdec|fmea|pareto|qqoqcp'
    donnees_excel      = 'excel|xlsx|\bcsv\b|tableau croisé|pivot|formule|power ?query|\bvba\b|macro|jeu de données|dataset|graphique'
    powerpoint         = 'powerpoint|pptx|\bslides?\b|diapo|présentation|restitution|\bdeck\b|support de'
    coaching           = 'coach|\bgrow\b|séance|feedback|entretien individuel|posture|questions puissantes|accompagnement'
    management_change  = 'manag|conduite du changement|change management|rituel|animation|\bkpi|indicateur|tableau de bord|dashboard|gouvernance'
    redaction          = 'rédige|rediger|rédiger|\bmail\b|e-?mail|courriel|compte[- ]rendu|proposition commerciale|\boffre\b|synthèse'
    formation_atelier  = 'formation|atelier|workshop|animer|pédagog|serious game|quiz'
    strategie_conseil  = 'stratégie|diagnostic|audit|benchmark|feuille de route|roadmap|business case|\broi\b|gains?'
}

# ---------------------------------------------------------------- (a) export claude.ai

function Find-ZipEntry($Zip, [string]$FileName) {
    foreach ($e in $Zip.Entries) { if ($e.Name -ieq $FileName) { return $e } }
    return $null
}

function Read-ZipEntryText($Zip, [string]$FileName) {
    $entry = Find-ZipEntry $Zip $FileName
    if ($null -eq $entry) { return $null }
    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
    try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
}

# Lit en flux les MaxItems premiers éléments d'un tableau JSON de premier niveau, sans charger le
# reste : rend @{ text = '[...]' ; items = n ; complete = fin du tableau atteinte }. Avance par
# IndexOfAny sur des blocs de 64 Ko (rapide même sous Windows PowerShell 5.1).
function Read-JsonArrayHead([System.IO.TextReader]$Reader, [int]$MaxItems, [double]$Seconds, [int]$BufferSize = 65536) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $buf = New-Object char[] $BufferSize
    $items = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $structural = [char[]]@('"', '{', '}', '[', ']')
    $inString = [char[]]@('"', '\')
    $started = $false; $depth = 0; $inStr = $false; $pendingEsc = $false; $complete = $false; $done = $false
    while (-not $done) {
        if ($sw.Elapsed.TotalSeconds -gt $Seconds) { break }
        $n = $Reader.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $s = New-Object string($buf, 0, $n)
        $i = 0
        while ($i -lt $n -and -not $done) {
            if (-not $started) {
                $idx = $s.IndexOf('[', $i)
                if ($idx -lt 0) { $i = $n; continue }
                $started = $true; $i = $idx + 1; continue
            }
            if ($depth -eq 0) {
                $c = $s[$i]
                if ($c -eq ']') { $complete = $true; $done = $true }
                elseif ($c -eq '{' -or $c -eq '[') { [void]$sb.Append($c); $depth = 1 }
                $i++
                continue
            }
            if ($pendingEsc) { [void]$sb.Append($s[$i]); $pendingEsc = $false; $i++; continue }
            if ($inStr) {
                $idx = $s.IndexOfAny($inString, $i)
                if ($idx -lt 0) { [void]$sb.Append($s, $i, $n - $i); $i = $n; continue }
                [void]$sb.Append($s, $i, $idx - $i + 1)
                if ($s[$idx] -eq '\') { $pendingEsc = $true } else { $inStr = $false }
                $i = $idx + 1
                continue
            }
            $idx = $s.IndexOfAny($structural, $i)
            if ($idx -lt 0) { [void]$sb.Append($s, $i, $n - $i); $i = $n; continue }
            [void]$sb.Append($s, $i, $idx - $i + 1)
            $c = $s[$idx]
            if ($c -eq '"') { $inStr = $true }
            elseif ($c -eq '{' -or $c -eq '[') { $depth++ }
            else {
                $depth--
                if ($depth -eq 0) {
                    $items.Add($sb.ToString()); [void]$sb.Clear()
                    if ($items.Count -ge $MaxItems) { $done = $true }
                }
            }
            $i = $idx + 1
        }
    }
    return @{ text = '[' + ($items -join ',') + ']'; items = $items.Count; complete = $complete }
}

# Texte de conversations.json ; au-delà de MaxExportMb, seulement les premières conversations.
function Read-ConversationText([System.IO.TextReader]$Reader, [long]$Size, $Result) {
    if ($Size -le [long]($MaxExportMb * 1MB)) { return $Reader.ReadToEnd() }
    $h = Read-JsonArrayHead $Reader $SampleConversations $ExportSeconds
    $Result.sampled = [ordered]@{ file_mb = [math]::Round($Size / 1MB); read = $h.items; complete = $h.complete }
    Add-Note ('conversations.json fait {0} Mo (plus de {1}) : seules les {2} premières conversations sont analysées (échantillon).' -f [math]::Round($Size / 1MB), $MaxExportMb, $h.items)
    return $h.text
}

function Open-ZipRead([string]$Path) {
    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    return [System.IO.Compression.ZipFile]::OpenRead($Path)
}

function Test-ZipIsExport([string]$Path) {
    try {
        $z = Open-ZipRead $Path
        try {
            foreach ($e in $z.Entries) { if ($e.Name -ieq 'conversations.json') { return $true } }
        } finally { $z.Dispose() }
    } catch { return $false }
    return $false
}

function Find-ExportAuto([string[]]$Roots) {
    $dl = Join-Path (Get-HomeDir) 'Downloads'
    $cands = @()
    foreach ($d in (@($dl) + $Roots)) {
        if ($d -and (Test-Path -LiteralPath $d -PathType Container)) {
            $cands += Get-ChildItem -LiteralPath $d -Filter '*.zip' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-60) }
        }
    }
    # Un ZIP OneDrive non téléchargé n'est pas ouvert (métadonnées seulement).
    $cloud = @($cands | Where-Object { Test-CloudOnly $_ })
    if ($cloud.Count) { Add-Note ('{0} ZIP OneDrive non téléchargé(s) ignoré(s) : clic droit, « Toujours conserver sur cet appareil » pour les inclure.' -f $cloud.Count) }
    $cands = @($cands | Where-Object { -not (Test-CloudOnly $_) })
    foreach ($f in ($cands | Sort-Object LastWriteTime -Descending | Select-Object -First 15)) {
        if (Test-ZipIsExport $f.FullName) { return $f.FullName }
    }
    return $null
}

# Rend @{ conv = texte ; proj = texte ; mem = texte } depuis un ZIP ou un dossier. $Result reçoit
# la mention d'échantillon si conversations.json dépasse MaxExportMb.
function Read-ExportFile([string]$Path, $Result) {
    $r = @{ conv = $null; proj = $null; mem = $null; files = @() }
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $z = Open-ZipRead $Path
        try {
            $r.files = @($z.Entries | ForEach-Object { $_.Name } | Where-Object { $_ -like '*.json' })
            $entry = Find-ZipEntry $z 'conversations.json'
            if ($entry) {
                $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
                try { $r.conv = Read-ConversationText $sr $entry.Length $Result } finally { $sr.Dispose() }
            }
            $r.proj = Read-ZipEntryText $z 'projects.json'
            $r.mem = Read-ZipEntryText $z 'memories.json'
        } finally { $z.Dispose() }
    } else {
        $all = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Filter '*.json' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName.Split([IO.Path]::DirectorySeparatorChar).Count -le ($Path.Split([IO.Path]::DirectorySeparatorChar).Count + 3) })
        $r.files = @($all | ForEach-Object { $_.Name })
        foreach ($pair in @(@('conv', 'conversations.json'), @('proj', 'projects.json'), @('mem', 'memories.json'))) {
            $f = $all | Where-Object { $_.Name -ieq $pair[1] } | Select-Object -First 1
            if (-not $f) { continue }
            if (Test-CloudOnly $f) { Add-Note ($pair[1] + ' : fichier OneDrive non téléchargé, non lu.'); continue }
            if ($pair[0] -eq 'conv') {
                $sr = New-Object System.IO.StreamReader($f.FullName, [System.Text.Encoding]::UTF8)
                try { $r.conv = Read-ConversationText $sr $f.Length $Result } finally { $sr.Dispose() }
            } else {
                $r[$pair[0]] = [IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
            }
        }
    }
    return $r
}

# Analyse un gros JSON en dictionnaires (plus rapide et moins gourmand que des PSObject).
# PowerShell 7 : ConvertFrom-Json -AsHashtable. Windows PowerShell 5.1 : JavaScriptSerializer.
function ConvertFrom-ExportJson([string]$Text) {
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        $o = ConvertFrom-Json -InputObject $Text -AsHashtable
    } else {
        Add-Type -AssemblyName System.Web.Extensions
        $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $ser.MaxJsonLength = [int]::MaxValue
        $ser.RecursionLimit = 512
        $o = $ser.DeserializeObject($Text)
    }
    return , $o
}

function Get-MessageText($Msg) {
    $t = Get-Prop $Msg 'text'
    if ($t -is [string] -and $t.Length -gt 0) { return $t }
    $content = Get-Prop $Msg 'content'
    if ($null -eq $content) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($b in @($content)) {
        if ($b -is [string]) { [void]$sb.Append($b).Append(' '); continue }
        $bt = Get-Prop $b 'text'
        if ($bt -is [string]) { [void]$sb.Append($bt).Append(' ') }
    }
    return $sb.ToString()
}

function Get-FileKind([string]$Name, [string]$Type) {
    $ext = ''
    if ($Name) { $ext = [IO.Path]::GetExtension($Name).TrimStart('.').ToLowerInvariant() }
    if ($ext) { return $ext }
    if ($Type) {
        $t = $Type.ToLowerInvariant()
        if ($t -match 'spreadsheet|excel') { return 'xlsx' }
        if ($t -match 'presentation|powerpoint') { return 'pptx' }
        if ($t -match 'wordprocessing|msword') { return 'docx' }
        if ($t -match '/') { return ($t.Split('/')[-1]) }
        return $t
    }
    return 'inconnu'
}

function Get-Median([double[]]$Values) {
    if ($Values.Count -eq 0) { return 0 }
    $s = $Values | Sort-Object
    $mid = [int][math]::Floor($s.Count / 2)
    if ($s.Count % 2 -eq 1) { return [math]::Round($s[$mid], 1) }
    return [math]::Round(($s[$mid - 1] + $s[$mid]) / 2, 1)
}

function Get-ExportSummary([string]$Path, [string[]]$Roots) {
    $res = [ordered]@{ found = $false }
    if ($Path -ieq 'none') { $res.reason = 'ignoré'; return $res }
    $source = $Path
    if ([string]::IsNullOrEmpty($Path) -or $Path -ieq 'auto') {
        $source = Find-ExportAuto $Roots
        if (-not $source) { $res.reason = 'aucun export trouvé (Téléchargements, 60 jours)'; return $res }
    }
    if (-not (Test-Path -LiteralPath $source)) { $res.reason = 'chemin introuvable'; return $res }
    $res.source = Split-Path -Leaf $source
    if (Test-CloudOnly (Get-Item -LiteralPath $source -Force)) {
        $res.reason = 'fichier OneDrive non téléchargé : clic droit, « Toujours conserver sur cet appareil », puis relance'
        return $res
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try { $files = Read-ExportFile $source $res } catch { $res.reason = 'lecture impossible : ' + $_.Exception.Message; return $res }
    $res.files = $files.files
    if (-not $files.conv) { $res.reason = 'conversations.json absent'; return $res }

    try { $convs = @(ConvertFrom-ExportJson $files.conv) } catch { $res.reason = 'conversations.json illisible'; return $res }
    $files.conv = $null
    # Windows PowerShell 5.1 peut rendre le tableau entier comme un seul élément.
    if ($convs.Count -eq 1 -and $convs[0] -is [System.Collections.IList]) { $convs = @($convs[0]) }
    $res.found = $true

    $months = @{}; $attach = @{}; $words = @{}; $bigrams = @{}; $openings = @{}
    $themeCount = [ordered]@{}; foreach ($k in $script:Themes.Keys) { $themeCount[$k] = 0 }
    $msgCounts = New-Object System.Collections.Generic.List[double]
    $humanLens = New-Object System.Collections.Generic.List[double]
    $items = New-Object System.Collections.Generic.List[object]
    $convWithAttach = 0; $extractedChars = 0L; $first = $null; $last = $null; $totalMsgs = 0
    $perProject = @{}

    foreach ($c in $convs) {
        if ($null -eq $c) { continue }
        if ($sw.Elapsed.TotalSeconds -gt $ExportSeconds) {
            $res.truncated = $true
            Add-Note ('analyse de l''export arrêtée après {0} s : {1} conversations lues sur {2}.' -f $ExportSeconds, $items.Count, $convs.Count)
            break
        }
        $created = ConvertTo-Date (Get-Prop $c 'created_at')
        $updated = ConvertTo-Date (Get-Prop $c 'updated_at')
        if (-not $updated) { $updated = $created }
        if ($created) {
            if (-not $first -or $created -lt $first) { $first = $created }
            if (-not $last -or $created -gt $last) { $last = $created }
            Add-Count $months $created.ToString('yyyy-MM', $script:Inv)
        }
        $pu = Get-Prop $c 'project_uuid'
        if (-not $pu) { $pu = Get-Prop (Get-Prop $c 'project') 'uuid' }
        if ($pu) { Add-Count $perProject ([string]$pu) }

        $msgs = @(Get-Prop $c 'chat_messages')
        $nMsgs = 0; $firstHuman = $null; $humanText = New-Object System.Text.StringBuilder; $hasAttach = $false
        foreach ($m in $msgs) {
            if ($null -eq $m) { continue }
            $nMsgs++
            $who = [string](Get-Prop $m 'sender')
            foreach ($a in @(Get-Prop $m 'attachments')) {
                if ($null -eq $a) { continue }
                $hasAttach = $true
                Add-Count $attach (Get-FileKind ([string](Get-Prop $a 'file_name')) ([string](Get-Prop $a 'file_type')))
                $ec = Get-Prop $a 'extracted_content'
                if ($ec -is [string]) { $extractedChars += $ec.Length }
            }
            foreach ($f in @(Get-Prop $m 'files')) {
                if ($null -eq $f) { continue }
                $hasAttach = $true
                $fn = [string](Get-Prop $f 'file_name')
                if (-not $fn) { $fn = [string](Get-Prop $f 'name') }
                Add-Count $attach (Get-FileKind $fn ([string](Get-Prop $f 'file_kind')))
            }
            if ($who -ne 'human' -and $who -ne 'user') { continue }
            $txt = Get-MessageText $m
            $humanLens.Add($txt.Length)
            if ($null -eq $firstHuman -and $txt.Trim().Length -gt 0) { $firstHuman = $txt }
            if ($humanText.Length -lt 6000) { [void]$humanText.Append(' ').Append($txt) }
        }
        $totalMsgs += $nMsgs
        $msgCounts.Add($nMsgs)
        if ($hasAttach) { $convWithAttach++ }

        $title = [string](Get-Prop $c 'name')
        $all = ($title + ' ' + $humanText.ToString())
        $low = $all.ToLowerInvariant()
        foreach ($k in $script:Themes.Keys) { if ($low -match $script:Themes[$k]) { $themeCount[$k]++ } }

        $seen = @{}
        $tokens = Get-TokenList $all
        for ($i = 0; $i -lt $tokens.Count; $i++) {
            $w = $tokens[$i]
            if (-not $seen.ContainsKey($w)) { $seen[$w] = $true; Add-Count $words $w }
            if ($i + 1 -lt $tokens.Count) {
                $bg = $w + ' ' + $tokens[$i + 1]
                if (-not $seen.ContainsKey($bg)) { $seen[$bg] = $true; Add-Count $bigrams $bg }
            }
        }
        if ($firstHuman) {
            $ft = Get-TokenList $firstHuman
            if ($ft.Count -ge 2) {
                $n = [math]::Min(3, $ft.Count)
                Add-Count $openings (($ft.GetRange(0, $n)) -join ' ')
            }
        }
        $items.Add([pscustomobject]@{ date = $updated; title = $title; first = $firstHuman; msgs = $nMsgs })
    }

    $recent = @($items | Sort-Object -Property date -Descending)
    $res.conversations = $items.Count
    $res.messages = $totalMsgs
    if ($first) { $res.period = [ordered]@{ from = $first.ToString('yyyy-MM-dd', $script:Inv); to = $last.ToString('yyyy-MM-dd', $script:Inv) } }
    $res.per_month = @($months.Keys | Sort-Object | Select-Object -Last 24 | ForEach-Object { [ordered]@{ k = $_; n = $months[$_] } })
    $res.length = [ordered]@{
        msgs_median        = Get-Median $msgCounts.ToArray()
        msgs_max           = [int](($msgCounts | Measure-Object -Maximum).Maximum)
        human_chars_median = Get-Median $humanLens.ToArray()
        long_convs_over_40 = @($msgCounts | Where-Object { $_ -gt 40 }).Count
    }
    $res.attachments = [ordered]@{
        conversations_with = $convWithAttach
        extracted_kchars   = [int]($extractedChars / 1000)
        by_type            = @(Get-Top $attach 15)
    }
    $themesOut = New-Object System.Collections.Generic.List[object]
    foreach ($k in ($themeCount.Keys | Sort-Object { $themeCount[$_] } -Descending)) {
        if ($themeCount[$k] -gt 0) { $themesOut.Add([ordered]@{ k = $k; n = $themeCount[$k] }) }
    }
    $res.themes = $themesOut.ToArray()
    $res.keywords = @(Get-Top $words 40)
    $res.bigrams = @(Get-Top $bigrams 25 | Where-Object { $_.n -ge 2 })
    $res.recurring_openings = @(Get-Top $openings 15 | Where-Object { $_.n -ge 2 })
    $res.recent_titles = @($recent | Select-Object -First 40 | ForEach-Object { Protect-Text $_.title 60 } | Where-Object { $_ })
    $res.first_requests = @($recent | Where-Object { $_.first } | Select-Object -First 25 | ForEach-Object { Protect-Text $_.first 140 })
    if ($perProject.Count -gt 0) { $res.conversations_per_project = @(Get-Top $perProject 15) }

    # Projets (instructions tronquées, contenu des documents jamais recopié).
    $projOut = New-Object System.Collections.Generic.List[object]
    if ($files.proj) {
        try {
            $projs = @(ConvertFrom-ExportJson $files.proj)
            if ($projs.Count -eq 1 -and $projs[0] -is [System.Collections.IList]) { $projs = @($projs[0]) }
            foreach ($p in $projs) {
                if ($null -eq $p) { continue }
                $docs = @(Get-Prop $p 'docs') | Where-Object { $null -ne $_ }
                $docKinds = @{}
                foreach ($d in $docs) {
                    $fn = [string](Get-Prop $d 'filename'); if (-not $fn) { $fn = [string](Get-Prop $d 'file_name') }
                    Add-Count $docKinds (Get-FileKind $fn '')
                }
                $instr = [string](Get-Prop $p 'prompt_template')
                if (-not $instr) { $instr = [string](Get-Prop $p 'instructions') }
                $pid0 = [string](Get-Prop $p 'uuid')
                $projOut.Add([ordered]@{
                        name         = Protect-Text ([string](Get-Prop $p 'name')) 60
                        description  = Protect-Text ([string](Get-Prop $p 'description')) 160
                        instructions = Protect-Text $instr 400
                        docs         = @($docs).Count
                        doc_types    = @(Get-Top $docKinds 5)
                        convs        = $(if ($pid0 -and $perProject.ContainsKey($pid0)) { $perProject[$pid0] } else { $null })
                        starter      = [bool](Get-Prop $p 'is_starter_project')
                    })
            }
        } catch { Add-Note 'projects.json illisible' }
    }
    $res.projects = $projOut.ToArray()

    if ($files.mem) {
        try {
            $mem = ConvertFrom-ExportJson $files.mem
            $sb = New-Object System.Text.StringBuilder
            $stack = New-Object System.Collections.Stack
            $stack.Push($mem)
            while ($stack.Count -gt 0 -and $sb.Length -lt 3000) {
                $o = $stack.Pop()
                if ($null -eq $o) { continue }
                if ($o -is [string]) { if ($o.Length -gt 40) { [void]$sb.Append($o).Append(' | ') }; continue }
                if ($o -is [System.Collections.IDictionary]) { foreach ($x in $o.Values) { $stack.Push($x) }; continue }
                if ($o -is [System.Collections.IEnumerable]) { foreach ($x in $o) { $stack.Push($x) }; continue }
                if ($o -is [System.Management.Automation.PSCustomObject]) { foreach ($pp in $o.PSObject.Properties) { $stack.Push($pp.Value) } }
            }
            $res.memory_excerpt = Protect-Text $sb.ToString() 600
        } catch { Add-Note 'memories.json illisible' }
    }
    return $res
}

# ---------------------------------------------------------------- (b) Claude Desktop

function Get-DesktopSummary([string]$Dir) {
    $res = [ordered]@{ found = $false }
    $dirs = New-Object System.Collections.Generic.List[string]
    if ($Dir) { $dirs.Add($Dir) }
    else {
        if ($env:APPDATA) { $dirs.Add((Join-Path $env:APPDATA 'Claude')) }
        if ($env:LOCALAPPDATA) {
            $pk = Join-Path $env:LOCALAPPDATA 'Packages'
            if (Test-Path -LiteralPath $pk) {
                Get-ChildItem -LiteralPath $pk -Directory -Filter 'Claude*' -ErrorAction SilentlyContinue | ForEach-Object {
                    $dirs.Add((Join-Path $_.FullName 'LocalCache\Roaming\Claude'))
                }
            }
        }
    }
    $base = $null
    foreach ($d in $dirs) { if (Test-Path -LiteralPath (Join-Path $d 'claude_desktop_config.json')) { $base = $d; break } }
    if (-not $base) {
        foreach ($d in $dirs) { if (Test-Path -LiteralPath $d) { $base = $d; break } }
    }
    if (-not $base) { $res.reason = 'Claude Desktop non trouvé'; return $res }
    $res.found = $true
    $res.dir = Hide-HomePath $base

    $servers = New-Object System.Collections.Generic.List[object]
    $cfgPath = Join-Path $base 'claude_desktop_config.json'
    if (Test-Path -LiteralPath $cfgPath) {
        try {
            $cfg = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8))
            $ms = Get-Prop $cfg 'mcpServers'
            if ($ms) {
                foreach ($p in $ms.PSObject.Properties) {
                    $s = $p.Value
                    $cmd = [string](Get-Prop $s 'command')
                    $args0 = New-Object System.Collections.Generic.List[string]
                    $prevKey = $false
                    foreach ($a in @(Get-Prop $s 'args')) {
                        if ($null -eq $a) { continue }
                        if ($args0.Count -ge 6) { $args0.Add('...'); break }
                        $av = [string]$a
                        $pv = Protect-McpArg $av
                        if ($prevKey) { $args0.Add('<masqué>') }
                        elseif (Test-SecretFlag $av) { $args0.Add($av) }  # le nom de l'option, pas sa valeur
                        elseif ($pv -match '^--?[\w\-]+=<masqué>$') { $args0.Add($pv) }
                        elseif (Test-SecretLike $av) { $args0.Add('<masqué>') }
                        else { $args0.Add((Protect-Text $pv 80)) }
                        $prevKey = Test-SecretFlag $av
                    }
                    $envKeys = @()
                    $envObj = Get-Prop $s 'env'
                    if ($envObj) { $envKeys = @($envObj.PSObject.Properties | ForEach-Object { $_.Name }) }
                    $url = [string](Get-Prop $s 'url')
                    $host0 = $null
                    if ($url) { try { $host0 = ([uri]$url).Host } catch { $host0 = '<url>' } }
                    $cmdName = $null
                    if ($cmd) { $cmdName = @($cmd -split '[\\/]')[-1] }
                    $servers.Add([ordered]@{
                            name     = $p.Name
                            command  = $cmdName
                            args     = $args0.ToArray()
                            env_keys = $envKeys
                            url_host = $host0
                            disabled = [bool](Get-Prop $s 'disabled')
                        })
                }
            }
            $prefs = Get-Prop $cfg 'preferences'
            if ($prefs) { $res.preference_keys = @($prefs.PSObject.Properties | ForEach-Object { $_.Name } | Select-Object -First 15) }
        } catch { Add-Note 'claude_desktop_config.json illisible' }
    }
    $res.mcp_servers = $servers.ToArray()

    # Extensions (DXT / MCPB) : seulement les manifestes, jamais les dossiers de réglages.
    $exts = New-Object System.Collections.Generic.List[object]
    Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '(?i)extension' -and $_.Name -notmatch '(?i)setting' } | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                $mf = Join-Path $_.FullName 'manifest.json'
                $o = [ordered]@{ id = $_.Name }
                if (Test-Path -LiteralPath $mf) {
                    try {
                        $m = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($mf, [System.Text.Encoding]::UTF8))
                        $dn = [string](Get-Prop $m 'display_name'); if (-not $dn) { $dn = [string](Get-Prop $m 'name') }
                        $o.name = Protect-Text $dn 50
                        $o.description = Protect-Text ([string](Get-Prop $m 'description')) 100
                        $o.tools = @(Get-Prop $m 'tools' | Where-Object { $null -ne $_ }).Count
                    } catch { $o.name = '?' }
                }
                if ($exts.Count -lt 30) { $exts.Add($o) }
            }
        }
    $res.extensions = $exts.ToArray()
    return $res
}

# ---------------------------------------------------------------- (c) dossiers de travail

function Get-DefaultRoot {
    $h = Get-HomeDir
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($p in @(
            [Environment]::GetFolderPath('MyDocuments'),
            [Environment]::GetFolderPath('Desktop'),
            (Join-Path $h 'Downloads'),
            $env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer)) {
        if ($p -and (Test-Path -LiteralPath $p -PathType Container)) { $list.Add($p) }
    }
    return $list.ToArray()
}

function Get-RootLabel([string]$Root) {
    $n = Split-Path -Leaf $Root
    if ($n -match '^OneDrive') { return 'OneDrive' + $(if ($n -match ' - ') { ' (pro)' } else { '' }) }
    return $n
}

function Get-FolderSummary([string[]]$Roots, [int]$Days, [int]$FileCap, [int]$TimeCap) {
    $sep = [IO.Path]::DirectorySeparatorChar
    $norm = @($Roots | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\', '/') } | Select-Object -Unique)
    # Retire un dossier inclus dans un autre (Documents sous OneDrive, par exemple).
    $kept = @($norm | Where-Object {
            $r = $_
            -not ($norm | Where-Object { $_ -ne $r -and $r.StartsWith($_ + $sep, [System.StringComparison]::OrdinalIgnoreCase) })
        })
    $res = [ordered]@{ roots = @($kept | ForEach-Object { Hide-HomePath $_ }) }
    $byExt = @{}; $recentByExt = @{}; $active = @{}; $templates = New-Object System.Collections.Generic.List[object]
    $pptxNames = @{}
    $total = 0; $limit = (Get-Date).AddDays(-$Days)
    $sw = [System.Diagnostics.Stopwatch]::StartNew(); $truncated = $false
    $skip = '^(node_modules|\.git|\.venv|venv|__pycache__|AppData|\$RECYCLE\.BIN|System Volume Information|\.cache|Library)$'

    foreach ($root in $kept) {
        $label = Get-RootLabel $root
        $stack = New-Object System.Collections.Stack
        $stack.Push((New-Object System.IO.DirectoryInfo($root)))
        $rootDepth = ($root -split '[\\/]').Count
        while ($stack.Count -gt 0) {
            if ($total -ge $FileCap -or $sw.Elapsed.TotalSeconds -gt $TimeCap) { $truncated = $true; break }
            $dir = $stack.Pop()
            try { $subs = $dir.GetDirectories() } catch { $subs = @() }
            # Profondeur bornée : protège des boucles de jonctions ; caché / système ignorés.
            if ((($dir.FullName -split '[\\/]').Count - $rootDepth) -lt 12) {
                foreach ($s in $subs) {
                    if ($s.Name -match $skip) { continue }
                    if ($s.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) { continue }
                    $stack.Push($s)
                }
            }
            try { $fileList = $dir.GetFiles() } catch { $fileList = @() }
            $rel = $dir.FullName.Substring([math]::Min($root.Length, $dir.FullName.Length)).TrimStart('\', '/')
            $parts = @($rel -split '[\\/]' | Where-Object { $_ })
            $bucket = $label
            if ($parts.Count -gt 0) { $bucket += '\' + (($parts | Select-Object -First 2) -join '\') }
            foreach ($f in $fileList) {
                if ($f.Attributes -band [IO.FileAttributes]::Hidden) { continue }
                $total++
                $ext = $f.Extension.TrimStart('.').ToLowerInvariant()
                if (-not $ext) { $ext = '(aucune)' }
                Add-Count $byExt $ext
                if ($f.LastWriteTime -gt $limit) {
                    Add-Count $recentByExt $ext
                    Add-Count $active $bucket
                }
                $isTpl = $ext -in @('potx', 'potm', 'thmx', 'dotx', 'xltx')
                if ($ext -in @('pptx', 'pptm') -and $f.BaseName -match '(?i)template|mod[eè]le|charte|gabarit|master|masque|trame') { $isTpl = $true }
                if ($ext -in @('pptx', 'pptm', 'potx')) {
                    $key = ([regex]::Replace($f.BaseName.ToLowerInvariant(), '[\d_\-\s\.v]+$', '')).Trim()
                    if ($key) { Add-Count $pptxNames $key }
                }
                if ($isTpl -and $templates.Count -lt 40) {
                    $templates.Add([ordered]@{
                            path  = Protect-Text ((@($label) + $parts + @($f.Name)) -join '\') 140
                            ext   = $ext
                            kb    = [int]($f.Length / 1024)
                            date  = $f.LastWriteTime.ToString('yyyy-MM-dd', $script:Inv)
                        })
                }
            }
        }
    }
    $res.files_total = $total
    $res.truncated = $truncated
    $res.by_ext = @(Get-Top $byExt 25)
    $res.recent_by_ext = @(Get-Top $recentByExt 15)
    $res.recent_days = $Days
    $res.active_folders = @(Get-Top $active 15 | ForEach-Object { [ordered]@{ k = Protect-Text $_.k 90; n = $_.n } })
    $res.templates = @($templates | Sort-Object { $_.date } -Descending | Select-Object -First 12)
    $res.pptx_recurring_names = @(Get-Top $pptxNames 10 | Where-Object { $_.n -ge 3 } | ForEach-Object { [ordered]@{ k = Protect-Text $_.k 60; n = $_.n } })
    return $res
}

# ---------------------------------------------------------------- (d) logiciels

function Get-SoftwareSummary {
    $res = [ordered]@{}
    $patterns = [ordered]@{
        office      = 'Microsoft 365|Microsoft Office|Office 16|Office 15'
        visio       = 'Visio'
        project     = 'Microsoft Project|Project Professional'
        power_bi    = 'Power BI'
        minitab     = 'Minitab'
        companion   = 'Companion by Minitab'
        jmp         = '^JMP'
        python      = '^Python 3'
        r           = '^R for Windows|^R \d'
        rstudio     = 'RStudio'
        tableau     = 'Tableau'
        libreoffice = 'LibreOffice'
        vscode      = 'Visual Studio Code'
        git         = '^Git( version|$)'
        claude      = '^Claude'
        teams       = 'Teams'
        miro        = 'Miro'
        xmind       = 'XMind'
        bizagi      = 'Bizagi'
        excel_addin = 'XLSTAT|SigmaXL|QI Macros|Analyse-it'
    }
    $names = New-Object System.Collections.Generic.List[string]
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
    foreach ($k in $keys) {
        try {
            if (-not (Test-Path ($k.TrimEnd('*').TrimEnd('\')))) { continue }
            Get-ItemProperty -Path $k -ErrorAction SilentlyContinue | ForEach-Object {
                $dn = Get-Prop $_ 'DisplayName'
                if ($dn) { $names.Add([string]$dn) }
            }
        } catch { Write-Verbose ('registre illisible : ' + $k) }
    }
    foreach ($k in $patterns.Keys) {
        $hit = $names | Where-Object { $_ -match $patterns[$k] } | Select-Object -First 1
        if ($hit) { $res[$k] = Protect-Text $hit 60 }
    }
    # Office en Click-to-Run, PowerPoint / Excel présents ?
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $pf) { continue }
        foreach ($exe in @('POWERPNT.EXE', 'EXCEL.EXE')) {
            $p = Join-Path $pf ('Microsoft Office\root\Office16\' + $exe)
            if (Test-Path -LiteralPath $p) { $res[$exe.ToLowerInvariant()] = $true }
        }
    }
    $cmds = [ordered]@{}
    foreach ($c in @('py', 'python', 'python3', 'git', 'claude', 'winget', 'soffice', 'R')) {
        $g = Get-Command $c -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($g) {
            $src = [string]$g.Source
            # python.exe de WindowsApps n'est qu'un raccourci vers le Store.
            if ($src -match 'WindowsApps' -and $c -like 'python*') { $cmds[$c] = 'alias Microsoft Store (pas un vrai Python)' }
            else { $cmds[$c] = 'oui' }
        }
    }
    $res.commands = $cmds
    return $res
}

# ---------------------------------------------------------------- assemblage

if (-not $Out) { $Out = Join-Path (Get-HomeDir) '.claude-kit\state\scan.json' }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if ($WorkRoots.Count -eq 0) { $WorkRoots = Get-DefaultRoot }

# Tests : charge les fonctions sans lancer le scan.
if ($env:CLAUDE_KIT_SCAN_NOMAIN -eq '1') { return }

$summary = [ordered]@{
    scan       = [ordered]@{
        version  = 1
        date     = (Get-Date).ToString('yyyy-MM-dd HH:mm', $script:Inv)
        ps       = $PSVersionTable.PSVersion.ToString()
        complete = $false
    }
}

# Écrit scan.json sous le plafond de taille, en raccourcissant les listes les moins utiles d'abord.
function Write-Summary($Summary) {
    $Summary.notes = $script:Notes.ToArray()
    $json = ConvertTo-Json -InputObject $Summary -Depth 8 -Compress
    $cuts = @(
        @('export', 'bigrams', 10), @('export', 'recent_titles', 20), @('export', 'first_requests', 12),
        @('export', 'keywords', 25), @('folders', 'by_ext', 15), @('folders', 'templates', 6),
        @('export', 'per_month', 12), @('export', 'recent_titles', 10), @('export', 'first_requests', 6),
        @('export', 'projects', 8), @('desktop', 'extensions', 10))
    foreach ($cut in $cuts) {
        if ([System.Text.Encoding]::UTF8.GetByteCount($json) -le $MaxKb * 1024) { break }
        $sec = $Summary[$cut[0]]
        if ($sec -is [System.Collections.IDictionary] -and $sec.Contains($cut[1])) {
            $arr = @($sec[$cut[1]])
            if ($arr.Count -gt $cut[2]) {
                if ($cut[1] -eq 'per_month') { $sec[$cut[1]] = @($arr | Select-Object -Last $cut[2]) }
                else { $sec[$cut[1]] = @($arr | Select-Object -First $cut[2]) }
            }
        }
        $json = ConvertTo-Json -InputObject $Summary -Depth 8 -Compress
    }
    $dir = Split-Path -Parent $Out
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    # Fichier temporaire puis remplacement : une coupure pendant l'écriture laisse l'ancien intact.
    $tmp = $Out + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }
    Move-Item -LiteralPath $tmp -Destination $Out
    return [System.Text.Encoding]::UTF8.GetByteCount($json)
}

# Chaque section est écrite dès qu'elle est finie : un scan coupé garde l'acquis.
$sections = [ordered]@{
    export   = { Get-ExportSummary $Export $WorkRoots }
    desktop  = { Get-DesktopSummary $DesktopConfigDir }
    folders  = { Get-FolderSummary $WorkRoots $RecentDays $MaxFiles $MaxSeconds }
    software = { Get-SoftwareSummary }
}
$size = 0
foreach ($name in @($sections.Keys)) {
    try { $summary[$name] = & $sections[$name] }
    catch { $summary[$name] = [ordered]@{ found = $false; reason = 'erreur : ' + $_.Exception.Message } }
    if ($name -eq 'software') { $summary.scan.complete = $true }
    $size = Write-Summary $summary
    Write-Output ('Section {0} finie (scan.json écrit).' -f $name)
}
Write-Output ('Résumé écrit : {0} ({1} Ko)' -f $Out, [math]::Round($size / 1024, 1))
