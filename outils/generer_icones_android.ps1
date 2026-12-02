# Génère les icônes de lanceur Android de Bibliothèque perso (ticket #11).
#
# Usage (PowerShell 7, depuis n'importe quel dossier) :
#   pwsh -File "D:\Projet\Bibliotheque perso\outils\generer_icones_android.ps1"
#
# Sorties dans android/app/src/main/res/ :
#   - mipmap-<densité>/ic_launcher.png : icône classique (Android 7 et avant), réduite
#     directement depuis assets/logo/logo_1024.png (48 à 192 px) ;
#   - mipmap-<densité>/ic_launcher_foreground.png : premier plan de l'icône adaptative
#     (Android 8+), 108 dp (108 à 432 px), fond transparent ;
#   - mipmap-<densité>/ic_launcher_monochrome.png : silhouette blanche pour les icônes
#     à thème (Android 13+).
# Le fond de l'icône adaptative est un dégradé vectoriel (drawable/ic_launcher_background.xml).
#
# Le premier plan ne peut pas être découpé proprement dans logo_1024.png (le livre et la
# bulle sont posés sur le dégradé) : il est redessiné avec les mêmes coordonnées que
# outils/generer_logo.py (repère 1024 px). Si le logo change, modifier les deux scripts.
#
# Pas de paquet pub.dev : uniquement System.Drawing (Windows).

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$racine = Split-Path -Parent $PSScriptRoot
$logo = Join-Path $racine 'assets\logo\logo_1024.png'
$res = Join-Path $racine 'android\app\src\main\res'

# Taille de l'icône classique (48 dp) par densité.
$densites = [ordered]@{ 'mdpi' = 1.0; 'hdpi' = 1.5; 'xhdpi' = 2.0; 'xxhdpi' = 3.0; 'xxxhdpi' = 4.0 }

# Part du calque de 108 dp occupée par le repère 1024 px du logo. Le point du dessin le
# plus éloigné du centre (bas du marque-page) est à 460 px du centre : avec 0.61, il
# reste à environ 30 dp du centre, donc dans la zone sûre (cercle de 66 dp de diamètre).
$proportionLogo = 0.61
$tailleMaitre = 1728  # 4 x 432 px : dessin en haute définition puis réduction

function Configurer-Graphique([System.Drawing.Graphics] $g) {
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
}

function Enregistrer-Reduction([System.Drawing.Image] $source, [int] $taille, [string] $chemin) {
    $bmp = New-Object System.Drawing.Bitmap($taille, $taille, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    Configurer-Graphique $g
    $g.Clear([System.Drawing.Color]::Transparent)
    $attributs = New-Object System.Drawing.Imaging.ImageAttributes
    # Évite le liseré clair/sombre sur les bords lors du rééchantillonnage.
    $attributs.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)
    $g.DrawImage($source, (New-Object System.Drawing.Rectangle(0, 0, $taille, $taille)),
        0, 0, $source.Width, $source.Height, [System.Drawing.GraphicsUnit]::Pixel, $attributs)
    $g.Dispose()
    $attributs.Dispose()
    New-Item -ItemType Directory -Force (Split-Path -Parent $chemin) | Out-Null
    $bmp.Save($chemin, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

function Points([double[]] $coordonnees) {
    $liste = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
    for ($i = 0; $i -lt $coordonnees.Length; $i += 2) {
        $liste.Add((New-Object System.Drawing.PointF($coordonnees[$i], $coordonnees[$i + 1])))
    }
    return , $liste.ToArray()
}

function Couleur([int] $a, [int] $r, [int] $v, [int] $b) { [System.Drawing.Color]::FromArgb($a, $r, $v, $b) }

# Place le repère 1024 px du logo au centre d'un calque de $taille px.
function Placer-Repere([System.Drawing.Graphics] $g, [double] $taille) {
    $echelle = $proportionLogo * $taille / 1024.0
    $decalage = $taille * (1.0 - $proportionLogo) / 2.0
    $g.TranslateTransform($decalage, $decalage)
    $g.ScaleTransform($echelle, $echelle)
}

# Formes du dessin (coordonnées de outils/generer_logo.py).
$pageGauche = Points @(170, 530, 500, 600, 500, 860, 170, 790)
$pageDroite = Points @(854, 530, 524, 600, 524, 860, 854, 790)
$tranche = Points @(500, 600, 524, 600, 524, 860, 500, 860)
$queueBulle = Points @(430, 440, 512, 440, 450, 540)
$marquePage = Points @(700, 560, 760, 573, 760, 900, 730, 870, 700, 890)
$ombreLivre = Points @(180, 560, 512, 640, 844, 560, 844, 820, 512, 900, 180, 820)

function Dessiner-Lignes([System.Drawing.Graphics] $g, [System.Drawing.Pen] $crayon) {
    for ($i = 0; $i -lt 4; $i++) {
        $y = 640 + $i * 45
        $g.DrawLine($crayon, 215, $y - 30, 455, $y + 22)
        $g.DrawLine($crayon, 809, $y - 30, 569, $y + 22)
    }
}

function Dessiner-Points([System.Drawing.Graphics] $g, [System.Drawing.Brush] $pinceau) {
    foreach ($x in 420, 512, 604) { $g.FillEllipse($pinceau, $x - 32, 278, 64, 64) }
}

# --- Premier plan en couleur -------------------------------------------------------
function Dessiner-PremierPlan {
    $bmp = New-Object System.Drawing.Bitmap($tailleMaitre, $tailleMaitre, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    Configurer-Graphique $g
    $g.Clear([System.Drawing.Color]::Transparent)

    # Ombre douce : dessinée en basse définition puis agrandie (flou par interpolation).
    $petit = [int]($tailleMaitre / 24)
    $bmpOmbre = New-Object System.Drawing.Bitmap($petit, $petit, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gOmbre = [System.Drawing.Graphics]::FromImage($bmpOmbre)
    Configurer-Graphique $gOmbre
    $gOmbre.Clear([System.Drawing.Color]::Transparent)
    Placer-Repere $gOmbre $petit
    $pinceauOmbre = New-Object System.Drawing.SolidBrush((Couleur 90 0 0 0))
    $gOmbre.FillPolygon($pinceauOmbre, $ombreLivre)
    $gOmbre.Dispose()
    $g.DrawImage($bmpOmbre, 0, 0, $tailleMaitre, $tailleMaitre)
    $bmpOmbre.Dispose()

    Placer-Repere $g $tailleMaitre
    $clair = New-Object System.Drawing.SolidBrush((Couleur 255 248 246 240))
    $ombrePage = Couleur 255 214 210 200
    $g.FillPolygon($clair, $pageGauche)
    $g.FillPolygon($clair, $pageDroite)
    $g.FillPolygon((New-Object System.Drawing.SolidBrush($ombrePage)), $tranche)
    $crayon = New-Object System.Drawing.Pen($ombrePage, 14)
    Dessiner-Lignes $g $crayon
    $g.FillEllipse($clair, 300, 150, 424, 320)
    $g.FillPolygon($clair, $queueBulle)
    Dessiner-Points $g (New-Object System.Drawing.SolidBrush((Couleur 255 63 81 181)))
    $g.FillPolygon((New-Object System.Drawing.SolidBrush((Couleur 255 255 152 0))), $marquePage)
    $g.Dispose()
    return $bmp
}

# --- Silhouette monochrome (icônes à thème) -----------------------------------------
# Formes en blanc ; les lignes, la tranche, les points et le contour du marque-page sont
# découpés (transparents) pour garder le dessin lisible avec une seule couleur.
function Dessiner-Monochrome {
    $bmp = New-Object System.Drawing.Bitmap($tailleMaitre, $tailleMaitre, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    Configurer-Graphique $g
    $g.Clear([System.Drawing.Color]::Transparent)
    Placer-Repere $g $tailleMaitre
    $blanc = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $g.FillPolygon($blanc, $pageGauche)
    $g.FillPolygon($blanc, $pageDroite)
    $g.FillEllipse($blanc, 300, 150, 424, 320)
    $g.FillPolygon($blanc, $queueBulle)

    $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
    $transparent = [System.Drawing.Color]::FromArgb(0, 0, 0, 0)
    $g.FillPolygon((New-Object System.Drawing.SolidBrush($transparent)), $tranche)
    Dessiner-Lignes $g (New-Object System.Drawing.Pen($transparent, 14))
    Dessiner-Points $g (New-Object System.Drawing.SolidBrush($transparent))
    $g.DrawPolygon((New-Object System.Drawing.Pen($transparent, 24)), $marquePage)
    $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
    $g.FillPolygon($blanc, $marquePage)
    $g.Dispose()
    return $bmp
}

$source = [System.Drawing.Image]::FromFile($logo)
$premierPlan = Dessiner-PremierPlan
$monochrome = Dessiner-Monochrome
try {
    foreach ($densite in $densites.Keys) {
        $facteur = $densites[$densite]
        $dossier = Join-Path $res "mipmap-$densite"
        Enregistrer-Reduction $source ([int](48 * $facteur)) (Join-Path $dossier 'ic_launcher.png')
        Enregistrer-Reduction $premierPlan ([int](108 * $facteur)) (Join-Path $dossier 'ic_launcher_foreground.png')
        Enregistrer-Reduction $monochrome ([int](108 * $facteur)) (Join-Path $dossier 'ic_launcher_monochrome.png')
    }
} finally {
    $source.Dispose()
    $premierPlan.Dispose()
    $monochrome.Dispose()
}
Write-Output 'ok'
