# Publie une nouvelle version sur GitHub : compile le .exe, cree le tag et la release.
# Les applications deja installees se mettent a jour au lancement suivant.
#   powershell -ExecutionPolicy Bypass -File scripts\publier.ps1 -Notes "Ce qui change"
# A lancer apres avoir mis a jour le fichier VERSION et commit les changements.

param([Parameter(Mandatory = $true)][string]$Notes)

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root
$Version = (Get-Content VERSION -Raw).Trim()
$Tag = "v$Version"

if (git status --porcelain) { throw 'Des modifications ne sont pas commit : commit-les avant de publier.' }
if (git tag --list $Tag) { throw "La version $Version existe deja : augmente le numero dans VERSION." }

& (Join-Path $PSScriptRoot 'build.ps1')
if ($LASTEXITCODE) { throw 'Echec de la compilation.' }

git push origin HEAD
git tag -a $Tag -m "Version $Version"
git push origin $Tag
gh release create $Tag 'dist\Convertisseur-Audio.exe' 'dist\version.txt' --title "Version $Version" --notes $Notes --latest
"Version $Version publiee."
