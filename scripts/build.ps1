# Fabrique dist\Convertisseur-Audio.exe (lanceur + fichiers de l'application embarques)
# et dist\version.txt. Aucun outil a installer : utilise le compilateur C# fourni avec Windows.
#   powershell -ExecutionPolicy Bypass -File scripts\build.ps1

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
$Dist = Join-Path $Root 'dist'
$Version = (Get-Content (Join-Path $Root 'VERSION') -Raw).Trim()
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION invalide : '$Version' (attendu : 1.2.3)" }

$Fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$Csc = Join-Path $Fw 'csc.exe'
if (-not (Test-Path $Csc)) { throw "Compilateur C# introuvable : $Csc" }

if (Test-Path $Dist) { Remove-Item $Dist -Recurse -Force }
New-Item -ItemType Directory $Dist | Out-Null

# 1. Archive des fichiers de l'application (embarquee dans le .exe)
$Stage = Join-Path $Dist 'payload'
New-Item -ItemType Directory $Stage | Out-Null
Copy-Item (Join-Path $Root 'app\*') $Stage
Set-Content (Join-Path $Stage 'version.txt') $Version -NoNewline -Encoding Ascii
$Payload = Join-Path $Dist 'payload.zip'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($Stage, $Payload)

# 2. Numero de version compile dans le .exe
$BuildInfo = Join-Path $Dist 'BuildInfo.cs'
@"
using System.Reflection;
[assembly: AssemblyVersion("$Version.0")]
[assembly: AssemblyFileVersion("$Version.0")]
[assembly: AssemblyInformationalVersion("$Version")]
static class BuildInfo { public const string Version = "$Version"; }
"@ | Set-Content $BuildInfo -Encoding UTF8

# 3. Compilation
$Exe = Join-Path $Dist 'Convertisseur-Audio.exe'
& $Csc /nologo /optimize+ /target:winexe "/out:$Exe" `
    "/win32icon:$(Join-Path $Root 'app\icone.ico')" `
    "/win32manifest:$(Join-Path $Root 'launcher\app.manifest')" `
    "/resource:$Payload,payload.zip" `
    "/r:$Fw\System.IO.Compression.dll" "/r:$Fw\System.IO.Compression.FileSystem.dll" `
    "/r:$Fw\System.Windows.Forms.dll" "/r:$Fw\System.Drawing.dll" `
    (Join-Path $Root 'launcher\Launcher.cs') $BuildInfo
if ($LASTEXITCODE -ne 0) { throw 'La compilation a echoue.' }

Set-Content (Join-Path $Dist 'version.txt') $Version -NoNewline -Encoding Ascii
Remove-Item $Stage, $Payload, $BuildInfo -Recurse -Force

"Version $Version prete : $Exe ($([math]::Round((Get-Item $Exe).Length / 1KB)) Ko)"
