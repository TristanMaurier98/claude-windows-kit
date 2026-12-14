<#
.SYNOPSIS
    Rend chaque slide d'un .pptx en PNG pour la vérifier à l'oeil.
.DESCRIPTION
    Utilise PowerPoint installé (automation COM, fenêtre cachée). À défaut, LibreOffice
    (soffice) convertit en PDF ; Claude peut lire ce PDF directement.
    Compatible Windows PowerShell 5.1 et PowerShell 7.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File rendre_images.ps1 -Pptx .\deck.pptx
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Pptx,
    [string]$OutDir = '',
    [int]$Largeur = 1280
)
$ErrorActionPreference = 'Stop'
$Pptx = (Resolve-Path -LiteralPath $Pptx).Path
if (-not $OutDir) { $OutDir = Join-Path (Split-Path -Parent $Pptx) ('rendu-' + [IO.Path]::GetFileNameWithoutExtension($Pptx)) }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

# Ferme seulement ce que le script a ouvert, sans jamais enregistrer. PowerPoint est mono-instance :
# s'il tournait avant (présentations de l'utilisateur ouvertes), New-Object rend cette même instance
# et Quit() la fermerait ; on ne quitte donc que l'instance démarrée par le script.
function Close-RenduPowerPoint($App, $Pres, [bool]$EtaitOuvert) {
    if ($Pres) {
        try { $Pres.Saved = -1 } catch { Write-Verbose 'Saved non modifiable' }  # msoTrue : rien à enregistrer
        try { $Pres.Close() } catch { Write-Verbose ('fermeture : ' + $_.Exception.Message) }
        try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($Pres) } catch { Write-Verbose 'pas un objet COM' }
    }
    if ($App) {
        if (-not $EtaitOuvert) {
            try { $App.Quit() } catch { Write-Verbose ('Quit : ' + $_.Exception.Message) }
        }
        try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($App) } catch { Write-Verbose 'pas un objet COM' }
    }
}

$etaitOuvert = [bool](Get-Process -Name POWERPNT -ErrorAction SilentlyContinue)
$app = $null
try { $app = New-Object -ComObject PowerPoint.Application } catch { $app = $null }
if ($app) {
    $pres = $null
    try {
        # Open(FileName, ReadOnly, Untitled, WithWindow) : lecture seule, sans fenêtre (msoTrue = -1, msoFalse = 0).
        $pres = $app.Presentations.Open($Pptx, -1, 0, 0)
        $hauteur = [int]($Largeur * $pres.PageSetup.SlideHeight / $pres.PageSetup.SlideWidth)
        $i = 0
        foreach ($s in $pres.Slides) {
            $i++
            $f = Join-Path $OutDir ('slide-{0:D2}.png' -f $i)
            $s.Export($f, 'PNG', $Largeur, $hauteur)
        }
        Write-Output ('{0} slides rendues dans {1}' -f $i, $OutDir)
    } finally {
        Close-RenduPowerPoint $app $pres $etaitOuvert
    }
    exit 0
}

$soffice = Get-Command soffice -ErrorAction SilentlyContinue
if (-not $soffice) {
    foreach ($p in @("$env:ProgramFiles\LibreOffice\program\soffice.exe", "${env:ProgramFiles(x86)}\LibreOffice\program\soffice.exe")) {
        if ($p -and (Test-Path -LiteralPath $p)) { $soffice = $p; break }
    }
} else { $soffice = $soffice.Source }
if ($soffice) {
    & $soffice --headless --convert-to pdf --outdir $OutDir $Pptx | Out-Null
    Write-Output ('PDF produit dans {0} (lis-le pour vérifier les slides)' -f $OutDir)
    exit 0
}
Write-Output 'Ni PowerPoint ni LibreOffice : vérification visuelle impossible, contrôle seulement avec verifier_pptx.py.'
exit 3
