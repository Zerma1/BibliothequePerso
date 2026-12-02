# Sauvegarde régulière de la branche dev (demande du client, 2026-12-02).
#
# Lancé chaque heure par la tâche planifiée Windows « BibliothequePerso - push dev » (avec
# pwsh 7) : s'il y a des changements sur dev, le script les indexe lui-même (jamais .idea/,
# *.iml ni le dossier WebView2), puis GitHub Copilot CLI fait le commit et le push (choix du
# client : les opérations Git passent par Copilot). Le script vérifie ensuite le résultat.
#
# Garanties assurées par le script lui-même (et non par la consigne donnée à Copilot) :
# - l'indexation exclut .idea/, *.iml et bibliotheque_perso.exe.WebView2/ ; Copilot n'a pas
#   le droit de lancer `git add` ;
# - après Copilot : aucun commit ajouté ne contient ces fichiers, l'ancien origin/dev est un
#   ancêtre du nouveau (aucun push forcé n'a réécrit l'historique) ;
# - délai maximal pour Copilot ; code de sortie 1 en cas d'échec (visible dans la tâche).
# LIMITE : la seule protection absolue contre un push forcé est une règle de branche sur
# GitHub (« Allow force pushes » désactivé sur dev), à régler par le client.
#
# Journal : %LOCALAPPDATA%\bibliotheque_perso_sauvegarde_dev.log ; une erreur répétée est à
# reporter dans docs/JOURNAL_ERREURS.md.

$ErrorActionPreference = 'Continue'
$dossierProjet = Split-Path -Parent $PSScriptRoot
$copilot = Join-Path $env:LOCALAPPDATA 'GitHubCopilotCLI\copilot.exe'
$journal = Join-Path $env:LOCALAPPDATA 'bibliotheque_perso_sauvegarde_dev.log'
$delaiCopilotSecondes = 900
# Chemins jamais commités par ce script (fichiers locaux d'IntelliJ, données de WebView2).
$exclusions = @(':!.idea', ':!*.iml', ':!bibliotheque_perso.exe.WebView2')

function Ecrire-Journal([string] $texte) {
    $ligne = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $texte
    Add-Content -Path $journal -Value $ligne -Encoding utf8
}

function Terminer([int] $code, [string] $texte) {
    Ecrire-Journal $texte
    exit $code
}

# Fichiers interdits dans une liste de chemins Git.
function Test-CheminsInterdits([string[]] $chemins) {
    return @($chemins | Where-Object {
        $_ -like '.idea/*' -or $_ -like '*.iml' -or $_ -like 'bibliotheque_perso.exe.WebView2/*'
    })
}

Set-Location -LiteralPath $dossierProjet

$branche = (git branch --show-current 2>$null | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { Terminer 1 'ERREUR : git branch a échoué (git introuvable ?).' }
if ($branche -ne 'dev') { Terminer 0 "Ignoré : branche courante « $branche » (seule dev est sauvegardée)." }

# Opération Git en cours : on ne touche à rien.
$dossierGit = Join-Path $dossierProjet '.git'
foreach ($marqueur in 'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply', 'index.lock') {
    if (Test-Path (Join-Path $dossierGit $marqueur)) { Terminer 0 "Ignoré : opération Git en cours ($marqueur)." }
}

git fetch --quiet origin dev 2>$null
if ($LASTEXITCODE -ne 0) { Terminer 1 'ERREUR : git fetch origin dev a échoué (réseau ?).' }
$origineAvant = (git rev-parse origin/dev 2>$null | Out-String).Trim()
$teteAvant = (git rev-parse HEAD | Out-String).Trim()

# Indexation par le script lui-même, exclusions comprises.
git add -A -- . @exclusions
if ($LASTEXITCODE -ne 0) { Terminer 1 'ERREUR : git add a échoué.' }
$indexes = @(git diff --cached --name-only)
$interdits = Test-CheminsInterdits $indexes
if ($interdits.Count -gt 0) {
    git restore --staged -- $interdits
    Terminer 1 ('ERREUR : fichiers interdits indexés, retirés de l''index : {0}' -f ($interdits -join ', '))
}

$nonPousses = (git rev-list --count "$origineAvant..HEAD" 2>$null | Out-String).Trim()
if ($indexes.Count -eq 0 -and ($nonPousses -eq '0' -or -not $nonPousses)) {
    Terminer 0 'Rien à sauvegarder.'
}

$consigne = @'
Dépôt Git du projet (dossier courant, branche dev). Sauvegarde automatique de la branche dev.
Les fichiers à sauvegarder sont DÉJÀ indexés : n'ajoute ni ne retire aucun fichier de l'index.
1. S'il y a des fichiers indexés (git diff --cached --stat) : git commit (sans -a, sans --all), avec un message en français qui commence par « Sauvegarde automatique : » suivi d'un résumé court des changements indexés.
2. git push origin dev, sans aucune option de forçage. Si le push est refusé, arrête-toi et signale-le.
Ne change jamais de branche ; pas de fusion, de rebase, d'étiquette ni de réinitialisation.
'@

$tache = Start-Job -ScriptBlock {
    param($chemin, $exe, $texte)
    Set-Location -LiteralPath $chemin
    $sortie = & $exe -p $texte -s --no-ask-user `
        --allow-tool='shell(git commit)' --allow-tool='shell(git push)' `
        --allow-tool='shell(git diff)' --allow-tool='shell(git status)' --allow-tool='shell(git log)' `
        --deny-tool='shell(git add)' --deny-tool='shell(git reset)' --deny-tool='shell(git rebase)' `
        --deny-tool='shell(git checkout)' --deny-tool='shell(git switch)' --deny-tool='write' 2>&1 | Out-String
    [pscustomobject]@{ Code = $LASTEXITCODE; Sortie = $sortie }
} -ArgumentList $dossierProjet, $copilot, $consigne

if (-not (Wait-Job $tache -Timeout $delaiCopilotSecondes)) {
    Stop-Job $tache; Remove-Job $tache -Force
    Terminer 1 "ERREUR : Copilot n'a pas fini en $delaiCopilotSecondes s (arrêté)."
}
$resultat = Receive-Job $tache | Select-Object -Last 1
Remove-Job $tache -Force
Ecrire-Journal ('Copilot (code {0}) : {1}' -f $resultat.Code, (($resultat.Sortie -replace '\s+', ' ').Trim()))

# Vérifications après coup.
$ajoutes = @(git diff --name-only "$teteAvant" HEAD)
$interditsCommites = Test-CheminsInterdits $ajoutes
if ($interditsCommites.Count -gt 0) {
    Terminer 1 ('ALERTE : fichiers interdits commités : {0}' -f ($interditsCommites -join ', '))
}
git fetch --quiet origin dev 2>$null
$origineApres = (git rev-parse origin/dev 2>$null | Out-String).Trim()
if ($origineAvant -and $origineApres -ne $origineAvant) {
    git merge-base --is-ancestor $origineAvant $origineApres
    if ($LASTEXITCODE -ne 0) { Terminer 1 'ALERTE : origin/dev a été réécrit (push forcé ?).' }
}
$restants = (git rev-list --count "origin/dev..HEAD" 2>$null | Out-String).Trim()
if ($resultat.Code -ne 0 -or $restants -ne '0') {
    Terminer 1 ("ERREUR : sauvegarde incomplète (code Copilot {0}, {1} commit(s) non poussé(s))." -f $resultat.Code, $restants)
}
Terminer 0 ('Sauvegarde faite : {0}' -f ((git log --oneline -1 | Out-String).Trim()))
