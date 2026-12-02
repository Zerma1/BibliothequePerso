# Sauvegarde régulière de la branche dev (demande du client, 2026-12-02).
#
# Lancé chaque heure par une tâche planifiée Windows (« BibliothequePerso - push dev ») :
# s'il y a des changements sur dev, demande à GitHub Copilot CLI de les commiter et de les
# pousser (les opérations Git passent par Copilot, choix du client). Ne fait rien si la
# branche courante n'est pas dev, si rien n'a changé, ou si une fusion est en cours.
#
# Journal : %LOCALAPPDATA%\bibliotheque_perso_sauvegarde_dev.log (une erreur de ce script
# est à reporter dans docs/JOURNAL_ERREURS.md).

$ErrorActionPreference = 'Stop'
$dossierProjet = Split-Path -Parent $PSScriptRoot
$copilot = Join-Path $env:LOCALAPPDATA 'GitHubCopilotCLI\copilot.exe'
$journal = Join-Path $env:LOCALAPPDATA 'bibliotheque_perso_sauvegarde_dev.log'

function Ecrire-Journal([string] $texte) {
    $ligne = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $texte
    Add-Content -Path $journal -Value $ligne -Encoding utf8
}

try {
    Set-Location -LiteralPath $dossierProjet

    $branche = (git branch --show-current).Trim()
    if ($branche -ne 'dev') {
        Ecrire-Journal "Ignoré : branche courante « $branche » (seule dev est sauvegardée)."
        exit 0
    }
    if (Test-Path (Join-Path $dossierProjet '.git\MERGE_HEAD')) {
        Ecrire-Journal 'Ignoré : fusion en cours.'
        exit 0
    }

    # Changements utiles : on écarte les fichiers d'IntelliJ modifiés localement (.idea/,
    # *.iml) et le dossier de WebView2 créé par l'application, jamais commités par ce script.
    $changements = git status --porcelain -- . ':!.idea' ':!*.iml' ':!bibliotheque_perso.exe.WebView2'
    $commitsNonPousses = git rev-list --count 'origin/dev..dev' 2>$null
    if (-not $changements -and ($commitsNonPousses -eq '0' -or -not $commitsNonPousses)) {
        Ecrire-Journal 'Rien à sauvegarder.'
        exit 0
    }

    $consigne = @'
Dépôt Git du projet (dossier courant, branche dev). Sauvegarde automatique de la branche dev.
Utilise uniquement des commandes git. Ne change jamais de branche, ne fais ni fusion, ni rebase, ni étiquette, ni push forcé.
1. Ajoute tous les fichiers modifiés ou nouveaux SAUF .idea/, les fichiers *.iml et le dossier bibliotheque_perso.exe.WebView2/ (ne les ajoute pas, ne les annule pas).
2. S'il y a quelque chose à commiter : un commit sur dev, avec un message en français qui commence par « Sauvegarde automatique : » suivi d'un résumé court des changements (d'après git diff --cached --stat et les noms de fichiers).
3. git push origin dev (sans --force). Si le push est refusé parce que origin/dev a avancé, arrête-toi et signale-le sans rien forcer.
4. Affiche git log --oneline -1 et le résultat du push.
'@
    $sortie = & $copilot -p $consigne -s --no-ask-user --allow-tool='shell(git:*)' --deny-tool='write' --deny-tool='shell(git push --force)' --deny-tool='shell(git push -f)' 2>&1 | Out-String
    Ecrire-Journal ("Copilot (code {0}) : {1}" -f $LASTEXITCODE, ($sortie -replace '\s+', ' ').Trim())
}
catch {
    Ecrire-Journal ("ERREUR : {0}" -f $_.Exception.Message)
    exit 1
}
