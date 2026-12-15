# Convertisseur Audio - serveur local (http://localhost:8765/, accessible uniquement depuis ce PC)
# Demarre sans fenetre par "Convertisseur Audio.exe" (qui gere aussi installation, mises a jour et raccourcis).
# S'arrete tout seul quand la fenetre de l'application est fermee.
# -Port : un autre port permet de lancer une version de test en meme temps que l'application installee.
param([string]$Updated = '', [int]$Port = 8765)

$ErrorActionPreference = 'Stop'
$Url = "http://localhost:$Port/"
$Root = $PSScriptRoot
$AppName = 'Convertisseur Audio'
$Repo = 'bizy-afk/convertisseur-audio'
$Version = try { (Get-Content (Join-Path $Root 'version.txt') -Raw).Trim() } catch { 'dev' }
$DataDir = Join-Path $env:LOCALAPPDATA 'ConvertisseurAudio'
$ToolsDir = Join-Path $DataDir 'outils'
$SettingsFile = Join-Path $DataDir 'reglages.json'
$Formats = @('wav', 'aiff', 'mp3', 'flac')
New-Item -ItemType Directory -Force $ToolsDir | Out-Null
try { Start-Transcript -Path (Join-Path $DataDir 'journal.txt') -Force | Out-Null } catch { }

Add-Type -AssemblyName System.Windows.Forms
function Show-Error([string]$text) {
    [Windows.Forms.MessageBox]::Show($text, $AppName, 'OK', 'Error') | Out-Null
}

# --- Fenetre de l'application (Edge en mode application, sinon navigateur par defaut) ---
function Open-AppWindow {
    $edge = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $edge) { Start-Process $Url; return }

    # Profil Edge propre a l'application : Edge y memorise la taille de la fenetre (plein ecran compris).
    # On efface cette memoire a chaque ouverture pour toujours repartir sur une petite fenetre centree.
    $profileDir = Join-Path $DataDir 'fenetre'
    $prefs = Join-Path $profileDir 'Default\Preferences'
    if (Test-Path $prefs) {
        try {
            $j = [IO.File]::ReadAllText($prefs) | ConvertFrom-Json
            if ($j.browser) {
                foreach ($k in 'app_window_placement', 'window_placement') { $j.browser.PSObject.Properties.Remove($k) }
                [IO.File]::WriteAllText($prefs, ($j | ConvertTo-Json -Depth 100 -Compress))
            }
        } catch { Write-Host "Taille de fenetre : $_" }
    }

    $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $w = [math]::Min(900, $wa.Width - 40); $h = [math]::Min(920, $wa.Height - 40)
    $x = $wa.X + [int](($wa.Width - $w) / 2); $y = $wa.Y + [int](($wa.Height - $h) / 2)
    Start-Process $edge @("--app=$Url", "--user-data-dir=`"$profileDir`"", '--no-first-run', '--no-default-browser-check',
        "--window-size=$w,$h", "--window-position=$x,$y")
}

# --- Outils (yt-dlp + ffmpeg) : telecharges une seule fois par PC dans %LOCALAPPDATA% ---
function Find-Tool($name) {
    $p = Join-Path $ToolsDir "$name.exe"
    if (Test-Path $p) { return $p }
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}
function Update-Tools {
    $script:YtDlp = Find-Tool 'yt-dlp'
    $script:Ffmpeg = Find-Tool 'ffmpeg'
    $script:FfmpegDir = if ($script:Ffmpeg) { Split-Path $script:Ffmpeg -Parent } else { $null }
    # Deno : moteur JavaScript dont yt-dlp a besoin pour YouTube (trouve automatiquement via le PATH)
    $script:Deno = Find-Tool 'deno'
    if ($script:Deno) {
        $denoDir = Split-Path $script:Deno -Parent
        if (($env:Path -split ';') -notcontains $denoDir) { $env:Path = $denoDir + ';' + $env:Path }
    }
}
Update-Tools

$ToolSources = @{
    'yt-dlp' = @('https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe')
    'ffmpeg' = @(
        'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip',
        'https://github.com/yt-dlp/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip'
    )
    'deno'   = @('https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip')
}
# Fichier a extraire de chaque archive .zip
$ToolZipEntry = @{ 'ffmpeg' = '(^|/)bin/ffmpeg\.exe$'; 'deno' = '(^|/)deno\.exe$' }

function Install-Tool([string]$name) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient
    $wc.Headers.Add('User-Agent', 'ConvertisseurAudio')
    $lastErr = $null
    foreach ($src in $ToolSources[$name]) {
        try {
            if ($name -eq 'yt-dlp') {
                $part = Join-Path $ToolsDir 'yt-dlp.exe.part'
                $wc.DownloadFile($src, $part)
                Move-Item -Force $part (Join-Path $ToolsDir 'yt-dlp.exe')
            } else {
                $zip = Join-Path $env:TEMP "scconv_$name.zip"
                $wc.DownloadFile($src, $zip)
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $z = [IO.Compression.ZipFile]::OpenRead($zip)
                try {
                    $entry = $z.Entries | Where-Object { $_.FullName -match $ToolZipEntry[$name] } | Select-Object -First 1
                    if (-not $entry) { throw "$name.exe introuvable dans l'archive" }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $ToolsDir "$name.exe"), $true)
                } finally { $z.Dispose(); Remove-Item $zip -Force -ErrorAction SilentlyContinue }
            }
            return
        } catch { $lastErr = $_ }
    }
    throw "Impossible de telecharger $name : $lastErr"
}

# Mise a jour silencieuse de yt-dlp (SoundCloud change souvent, une version a jour evite les erreurs)
function Start-YtDlpUpdate {
    if ($script:YtDlp -and $script:YtDlp.StartsWith($ToolsDir)) {
        try { Start-Process $script:YtDlp '-U' -WindowStyle Hidden } catch { }
    }
}

# --- Reglages (dossier de destination + format), propres a chaque PC ---
$Settings = @{ dir = (Join-Path ([Environment]::GetFolderPath('MyMusic')) 'Convertisseur Audio'); format = 'aiff' }
if (Test-Path $SettingsFile) {
    try {
        $s = Get-Content $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($s.dir) { $Settings.dir = [string]$s.dir }
        if ($Formats -contains $s.format) { $Settings.format = [string]$s.format }
    } catch { }
}
function Save-Settings { $Settings | ConvertTo-Json | Set-Content $SettingsFile -Encoding UTF8 }

# --- Utilitaires ---
function ConvertTo-Arg([string]$s) {
    if ($s -eq '') { return '""' }
    $s = $s -replace '(\\*)"', '$1$1\"'
    $s = $s -replace '(\\+)$', '$1$1'
    return '"' + $s + '"'
}

# Lance un outil sans bloquer le serveur : pendant qu'il tourne, on continue de repondre a la page
# (signal de vie, bouton "Passer"). Au-dela de $TimeoutSec, ou si on passe le son, l'outil est arrete.
function Invoke-Exe([string]$Exe, [string[]]$ArgList, [int]$TimeoutSec = 600) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = ($ArgList | ForEach-Object { ConvertTo-Arg $_ }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $timedOut = $false
    while (-not $p.WaitForExit(250)) {
        Invoke-SideRequests
        # Fenetre fermee (et aucune autre fenetre ouverte ne donne signe de vie) : on abandonne
        if ($script:ByeAt -and ([DateTime]::Now - $script:LastSeen).TotalSeconds -gt 30) { $script:Cancel = $true }
        if ($script:Cancel -or $sw.Elapsed.TotalSeconds -gt $TimeoutSec) {
            $timedOut = -not $script:Cancel
            & taskkill.exe /T /F /PID $p.Id 2>&1 | Out-Null
            $p.WaitForExit(5000) | Out-Null
            break
        }
    }
    $out = if ($outTask.Wait(3000)) { $outTask.Result } else { '' }
    $err = if ($errTask.Wait(3000)) { $errTask.Result } else { '' }
    $code = if ($p.HasExited) { $p.ExitCode } else { -1 }
    if ($script:Cancel -or $timedOut) { $code = -1 }
    return @{ Code = $code; Out = $out; Err = $err; Cancelled = [bool]$script:Cancel; TimedOut = $timedOut }
}

# Requetes recues pendant qu'un outil travaille
# Bouton "Coller" : le presse-papiers est lu ici (serveur en mode STA) plutot que par Edge,
# qui demanderait une autorisation. Le serveur n'ecoute que localhost et n'envoie pas d'en-tete CORS :
# aucun site web ne peut lire la reponse.
function Get-ClipboardText($ctx) {
    $text = ''
    try { $text = [Windows.Forms.Clipboard]::GetText() } catch { }
    Send-Json $ctx @{ text = $text }
}

function Invoke-SideRequests {
    while ($script:Pending -and $script:Pending.IsCompleted) {
        try { $ctx = $script:Pending.GetAwaiter().GetResult() } catch { $script:Pending = $null; return }
        $script:Pending = $listener.GetContextAsync()
        $path = $ctx.Request.Url.AbsolutePath
        try {
            switch ($path) {
                '/api/ping'   { Send-Json $ctx @{ ok = $true } }
                '/api/skip'   {
                    # On ne passe que le son demande (evite de passer le suivant par erreur)
                    $i = $ctx.Request.QueryString['i']
                    if (-not $i -or $i -eq [string]$script:CurrentIndex) { $script:Cancel = $true }
                    Send-Json $ctx @{ ok = $true }
                }
                '/api/bye'    { $script:ByeAt = [DateTime]::Now; Send-Json $ctx @{ ok = $true } }
                '/api/status' { Get-Status $ctx }
                '/api/clipboard' { Get-ClipboardText $ctx }
                '/'         { Send-Bytes $ctx ([IO.File]::ReadAllBytes((Join-Path $Root 'index.html'))) 'text/html; charset=utf-8' }
                '/favicon.ico' { Send-Bytes $ctx ([IO.File]::ReadAllBytes((Join-Path $Root 'icone.ico'))) 'image/x-icon' }
                default       { Send-Json $ctx @{ error = 'Un telechargement est en cours, reessaie dans un instant.' } 409 }
            }
        } catch { }
        $script:LastSeen = [DateTime]::Now
    }
}

function Get-FailReason($r, [string]$what) {
    if ($r.Cancelled) { return 'Passe' }
    if ($r.TimedOut) { return "Trop long ($what), son ignore" }
    return (Get-LastError $r.Err)
}

# Tout lien web (la page ne garde que les plateformes connues ; yt-dlp sait en lire des centaines)
function Test-MediaUrl([string]$u) {
    return $u -match '^https?://[^\s"]+$'
}

# Lien YouTube vers une video (watch?v= / youtu.be / shorts) : on ignore le "&list=" eventuel
# pour ne pas recuperer tout un mix de 50 sons quand on voulait juste la video
function Test-YouTubeVideo([string]$u) {
    return $u -match '^https?://([a-z0-9-]+\.)*(youtube\.com/(watch|shorts/|live/)|youtu\.be/)'
}

function Get-SafeName([string]$s) {
    $s = ($s -replace '[\\/:*?"<>|\x00-\x1f]', '_').Trim(' .')
    if ($s.Length -gt 120) { $s = $s.Substring(0, 120).Trim(' .') }
    return $s
}

# Retire les mentions inutiles du titre : "(FREE DL)", "(Official Video)", "[4K]", "(Lyrics)"...
# mais garde ce qui decrit la version du son : "(Extended Mix)", "(Official Remix)", "(VIP)"...
$JunkWords = 'free\s*(dl|d/l|download)|official|officiel(le)?|video|vid.o|clip|audio|lyrics?|paroles|visuali[sz]er|4k|8k|uhd|hd|hq|\d{3,4}p|music\s*video|mv'
$KeepWords = 'remix|edit|mix|bootleg|version|vip|flip|rework|remaster|cover|live|acoustic|instrumental|extended|radio|dub|club|feat|ft\.'
function Get-CleanTitle([string]$t) {
    $t = [regex]::Replace($t, '\s*[\(\[\{]([^\)\]\}]*)[\)\]\}]', {
        param($m)
        $inside = $m.Groups[1].Value
        if ($inside -match "(?i)\b($JunkWords)\b" -and $inside -notmatch "(?i)\b($KeepWords)") { '' } else { $m.Value }
    })
    $t = $t -replace '(?i)\s*[-|]?\s*free\s*(dl|d/l|download)\s*$', ''
    $t = $t -replace '\s{2,}', ' '
    return $t.Trim(' ', '-', '|')
}

# Nom de chaine/compte : "Artiste - Topic" (YouTube Music), "ArtisteVEVO" -> "Artiste"
function Get-CleanUploader([string]$u) {
    return (($u -replace '(?i)\s*-\s*Topic$', '') -replace '(?i)\s*VEVO$', '').Trim()
}

# "Artiste - Titre" -> artiste + titre ; sinon artiste = compte qui a publie le son
function Split-ArtistTitle([string]$title, [string]$uploader) {
    $m = [regex]::Match($title, '^(.+?)\s+[-' + [char]0x2013 + [char]0x2014 + ']\s+(.+)$')
    if ($m.Success) { return @{ artist = $m.Groups[1].Value.Trim(); title = $m.Groups[2].Value.Trim() } }
    return @{ artist = (Get-CleanUploader $uploader); title = $title }
}

function Get-LastError([string]$err) {
    if ($err -match 'DRM') { return 'Son protege (DRM) : impossible a convertir' }
    if ($err -match '(?i)confirm your age|age-restricted') { return 'Reserve aux adultes (connexion requise) : impossible' }
    if ($err -match '(?i)private') { return 'Contenu prive : impossible' }
    if ($err -match '(?i)sign in|log ?in|cookies|authentication|account') { return 'Connexion requise (contenu reserve) : impossible' }
    if ($err -match '(?i)unsupported url') { return 'Lien non pris en charge' }
    if ($err -match '(?i)unavailable|not available|removed|deleted|HTTP Error 404|does not exist') { return 'Indisponible (supprime ou bloque)' }
    if ($err -match '(?i)requested format|no video formats|no formats') { return 'Aucun audio disponible' }
    $lines = $err -split "`r?`n" | Where-Object { $_ -match 'ERROR' }
    if ($lines) { return ($lines | Select-Object -Last 1) -replace '^ERROR:\s*', '' }
    $lines = $err -split "`r?`n" | Where-Object { $_.Trim() }
    if ($lines) { return ($lines | Select-Object -Last 1) }
    return 'Erreur inconnue'
}

function Send-Bytes($ctx, [byte[]]$bytes, [string]$type, [int]$status = 200) {
    $res = $ctx.Response
    $res.StatusCode = $status
    $res.ContentType = $type
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
    $res.OutputStream.Close()
}

function Send-Json($ctx, $obj, [int]$status = 200) {
    $json = $obj | ConvertTo-Json -Depth 6 -Compress
    Send-Bytes $ctx ([Text.Encoding]::UTF8.GetBytes($json)) 'application/json; charset=utf-8' $status
}

function Read-JsonBody($ctx) {
    $reader = New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)
    $body = $reader.ReadToEnd()
    $reader.Close()
    if (-not $body) { return $null }
    try { return $body | ConvertFrom-Json } catch { return $null }
}

# --- Routes ---
function Get-Status($ctx) {
    $missing = @()
    if (-not $script:YtDlp) { $missing += 'yt-dlp' }
    if (-not $script:Ffmpeg) { $missing += 'ffmpeg' }
    if (-not $script:Deno) { $missing += 'deno' }
    Send-Json $ctx @{ ready = ($missing.Count -eq 0); missing = $missing; dir = $Settings.dir; format = $Settings.format
                      version = $Version; updated = $Updated; repo = $Repo }
}

function Install-Route($ctx) {
    $body = Read-JsonBody $ctx
    $name = [string]$body.tool
    if (-not $ToolSources.ContainsKey($name)) { Send-Json $ctx @{ error = 'Outil inconnu' } 400; return }
    try { Install-Tool $name } catch { Send-Json $ctx @{ error = "$_" } 502; return }
    Update-Tools
    Get-Status $ctx
}

function Get-PlaylistInfo($ctx) {
    $body = Read-JsonBody $ctx
    $url = [string]$body.url
    if (-not (Test-MediaUrl $url)) { Send-Json $ctx @{ error = 'Lien invalide.' } 400; return }

    $script:Cancel = $false
    $a = @('--flat-playlist', '-J', '--no-warnings', '--encoding', 'utf-8', '--socket-timeout', '20')
    if (Test-YouTubeVideo $url) { $a += '--no-playlist' }
    $r = Invoke-Exe $script:YtDlp ($a + @($url)) 180
    if ($r.Code -ne 0) { Send-Json $ctx @{ error = (Get-FailReason $r 'analyse') } 502; return }
    $j = $r.Out | ConvertFrom-Json

    $tracks = @()
    if ($j._type -eq 'playlist') {
        foreach ($e in $j.entries) {
            if (-not $e) { continue }
            # Lien complet de l'element (certains sites ne donnent qu'un identifiant dans "url")
            $u = @($e.url, $e.webpage_url, $e.original_url) | Where-Object { $_ -match '^https?://' } | Select-Object -First 1
            if (-not $u) { continue }
            $t = $e.title
            if (-not $t -or $t -match '^\[(Private|Deleted) video\]$') {
                if ($t) { continue }  # video YouTube privee/supprimee dans une playlist
                $slug = ($u -split '[?#]')[0].TrimEnd('/').Split('/')[-1]
                $t = ($slug -replace '-', ' ')
            }
            $tracks += @{ url = $u; title = (Get-CleanTitle $t); duration = $e.duration }
        }
        $title = $j.title
        if (-not $title) { $title = 'Playlist' }
        $folder = Get-SafeName $title
        if (-not $folder) { $folder = 'Playlist' }
        $uploader = Get-CleanUploader $j.uploader
    } else {
        $u = @($j.webpage_url, $j.original_url, $url) | Where-Object { $_ -match '^https?://' } | Select-Object -First 1
        $tracks += @{ url = $u; title = (Get-CleanTitle $j.title); duration = $j.duration }
        $title = Get-CleanTitle $j.title
        $folder = ''
        $uploader = Get-CleanUploader $j.uploader
    }
    Send-Json $ctx @{ title = $title; uploader = $uploader; site = $j.extractor_key; folder = $folder; playlist = ($j._type -eq 'playlist'); tracks = $tracks }
}

function Get-Track($ctx) {
    $body = Read-JsonBody $ctx
    $url = [string]$body.url
    if (-not (Test-MediaUrl $url)) { Send-Json $ctx @{ error = 'Lien invalide.' } 400; return }
    # Delais adaptes a la duree (un mix Mixcloud de 2 h prend plus de temps qu'un son de 3 min)
    $duration = 0
    try { $duration = [double]$body.duration } catch { }
    $dlTimeout = [int](480 + $duration * 0.5)
    $convTimeout = [int](300 + $duration * 0.2)
    $format = [string]$body.format
    if ($Formats -notcontains $format) { $format = $Settings.format }

    $dest = $Settings.dir
    $sub = Get-SafeName ([string]$body.folder)
    if ($sub) { $dest = Join-Path $dest $sub }
    New-Item -ItemType Directory -Force $dest | Out-Null

    $script:Cancel = $false
    $script:CurrentIndex = [int]$body.index
    $tmp = Join-Path $env:TEMP ('scconv_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $out = $null
    try {
        # 1. Recuperer l'audio d'origine + la pochette
        $sep = "`t"
        $r = Invoke-Exe $script:YtDlp @(
            '-f', 'bestaudio/best', '--no-playlist', '--no-warnings', '--no-progress', '--encoding', 'utf-8',
            '--socket-timeout', '20', '--retries', '3', '--fragment-retries', '3',
            '--ffmpeg-location', $script:FfmpegDir,
            '--write-thumbnail', '--convert-thumbnails', 'jpg',
            '-o', (Join-Path $tmp 'audio.%(ext)s'),
            '-o', ('thumbnail:' + (Join-Path $tmp 'cover.%(ext)s')),
            '--print', ('after_move:%(filepath)s' + $sep + '%(uploader|)s' + $sep + '%(upload_date>%Y|)s' + $sep + '%(genre|)s' + $sep +
                        '%(artist|)s' + $sep + '%(track|)s' + $sep + '%(album|)s' + $sep + '%(title)s'),
            '--no-simulate',
            $url
        ) $dlTimeout
        $line = ($r.Out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
        if ($r.Code -ne 0 -or -not $line) { Send-Json $ctx @{ error = (Get-FailReason $r 'telechargement') } 502; return }
        $parts = $line.Split([char]9, 8)
        $audio = $parts[0].Trim()
        if (-not (Test-Path -LiteralPath $audio)) { Send-Json $ctx @{ error = 'Fichier audio introuvable apres telechargement.' } 502; return }
        $uploader = $parts[1]; $year = $parts[2]; $genre = $parts[3]
        $siteArtist = $parts[4].Trim(); $siteTrack = $parts[5].Trim(); $siteAlbum = $parts[6].Trim()
        $fullTitle = Get-CleanTitle $parts[7].Trim()

        # Artiste/titre : ceux fournis par le site s'il les donne (YouTube Music, Bandcamp...), sinon "Artiste - Titre"
        if ($siteArtist -and $siteTrack) {
            $tags = @{ artist = $siteArtist; title = (Get-CleanTitle $siteTrack) }
            if ($fullTitle -notmatch [regex]::Escape($siteArtist)) { $fullTitle = "$siteArtist - $($tags.title)" }
        } else {
            $tags = Split-ArtistTitle $fullTitle $uploader
        }
        $album = if ($body.album) { [string]$body.album } else { $siteAlbum }

        # Pochette : recadree en carre (les miniatures YouTube/TikTok sont en 16:9 ou 9:16)
        $cover = Join-Path $tmp 'cover.jpg'
        if (Test-Path -LiteralPath $cover) {
            $sq = Join-Path $tmp 'cover_sq.jpg'
            $cr = Invoke-Exe $script:Ffmpeg @('-y', '-nostdin', '-loglevel', 'error', '-i', $cover, '-vf', 'crop=min(iw\,ih):min(iw\,ih)', '-q:v', '2', $sq) 60
            if ($cr.Code -eq 0 -and (Test-Path -LiteralPath $sq)) { $cover = $sq }
        }
        $hasCover = (Test-Path -LiteralPath $cover) -and $format -ne 'wav'

        # 2. Convertir avec les metadonnees
        $name = Get-SafeName $fullTitle
        if (-not $name) { $name = 'son' }
        $out = Join-Path $dest "$name.$format"

        $meta = @('-map_metadata', '-1', '-metadata', "title=$($tags.title)", '-metadata', "artist=$($tags.artist)")
        if ($album) { $meta += @('-metadata', "album=$album") }
        if ($body.index -and $sub) { $meta += @('-metadata', "track=$([int]$body.index)") }
        if ($year) { $meta += @('-metadata', "date=$year") }
        if ($genre) { $meta += @('-metadata', "genre=$genre") }
        switch ($format) {
            'wav'  { $meta += @('-c:a', 'pcm_s16le') }
            'aiff' { $meta += @('-c:a', 'pcm_s16be', '-write_id3v2', '1', '-id3v2_version', '3') }
            'mp3'  { $meta += @('-c:a', 'libmp3lame', '-b:a', '320k', '-id3v2_version', '3') }
            'flac' { $meta += @('-c:a', 'flac') }
        }

        # Avec la pochette d'abord ; si ca echoue (pochette bizarre), on recommence sans
        $attempts = if ($hasCover) { @($true, $false) } else { @($false) }
        foreach ($withCover in $attempts) {
            $a = @('-y', '-nostdin', '-loglevel', 'error', '-i', $audio)
            if ($withCover) { $a += @('-i', $cover, '-map', '0:a', '-map', '1:v', '-c:v', 'copy', '-disposition:v', 'attached_pic') }
            else { $a += @('-map', '0:a') }
            $c = Invoke-Exe $script:Ffmpeg ($a + $meta + @($out)) $convTimeout
            if ($c.Code -eq 0 -and (Test-Path -LiteralPath $out)) { break }
            if ($c.Cancelled -or $c.TimedOut) { break }
        }
        if ($c.Code -ne 0 -or -not (Test-Path -LiteralPath $out)) {
            Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
            $why = Get-FailReason $c 'conversion'
            if (-not $c.Cancelled) { $why = 'Conversion : ' + $why }
            Send-Json $ctx @{ error = $why } 502; return
        }

        Send-Json $ctx @{ file = (Split-Path $out -Leaf); artist = $tags.artist; title = $tags.title; size = (Get-Item -LiteralPath $out).Length }
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Set-SettingsRoute($ctx) {
    $body = Read-JsonBody $ctx
    if ($Formats -contains $body.format) { $Settings.format = [string]$body.format; Save-Settings }
    Get-Status $ctx
}

function Select-Folder($ctx) {
    $owner = New-Object Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; WindowState = 'Minimized' }
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Choisis le dossier ou enregistrer tes sons'
    $dlg.ShowNewFolderButton = $true
    if (Test-Path $Settings.dir) { $dlg.SelectedPath = $Settings.dir }
    $result = $dlg.ShowDialog($owner)
    $owner.Dispose()
    if ($result -eq [Windows.Forms.DialogResult]::OK -and $dlg.SelectedPath) {
        $Settings.dir = $dlg.SelectedPath
        Save-Settings
    }
    Get-Status $ctx
}

function Open-Folder($ctx) {
    $body = Read-JsonBody $ctx
    $dir = $Settings.dir
    if ($body -and $body.folder) {
        $d = Join-Path $dir (Get-SafeName ([string]$body.folder))
        if (Test-Path $d) { $dir = $d }
    }
    New-Item -ItemType Directory -Force $dir | Out-Null
    Start-Process explorer.exe (ConvertTo-Arg $dir)
    Send-Json $ctx @{ ok = $true }
}

# --- Demarrage ---
$listener = New-Object Net.HttpListener
$listener.Prefixes.Add($Url)
try {
    $listener.Start()
} catch {
    # Deja lance : on ouvre juste une fenetre de plus
    Open-AppWindow
    exit 0
}

Start-YtDlpUpdate
Open-AppWindow

# Arret automatique : la page envoie un signal regulier ; fenetre fermee => plus de signal => on s'arrete
$script:LastSeen = [DateTime]::Now
$script:Seen = $false
$script:ByeAt = $null
$script:Cancel = $false
$script:Pending = $listener.GetContextAsync()

try {
    while ($listener.IsListening) {
        $quit = $false
        while (-not $script:Pending.AsyncWaitHandle.WaitOne(500)) {
            $idle = ([DateTime]::Now - $script:LastSeen).TotalSeconds
            if (($script:Seen -and $script:ByeAt -and $idle -gt 30) -or ($script:Seen -and $idle -gt 150) -or (-not $script:Seen -and $idle -gt 120)) { $quit = $true; break }
        }
        if ($quit) { break }
        $ctx = $script:Pending.GetAwaiter().GetResult()
        $script:Pending = $listener.GetContextAsync()
        $script:ByeAt = $null
        $path = $ctx.Request.Url.AbsolutePath
        $method = $ctx.Request.HttpMethod
        try {
            if ($method -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
                Send-Bytes $ctx ([IO.File]::ReadAllBytes((Join-Path $Root 'index.html'))) 'text/html; charset=utf-8'
            } elseif ($method -eq 'GET' -and $path -eq '/favicon.ico') {
                Send-Bytes $ctx ([IO.File]::ReadAllBytes((Join-Path $Root 'icone.ico'))) 'image/x-icon'
            } elseif ($path -eq '/api/ping') {
                Send-Json $ctx @{ ok = $true }
            } elseif ($path -eq '/api/bye' -or $path -eq '/api/skip') {
                Send-Json $ctx @{ ok = $true }
            } elseif ($method -eq 'GET' -and $path -eq '/api/status') {
                Get-Status $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/install') {
                Install-Route $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/settings') {
                Set-SettingsRoute $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/pick') {
                Select-Folder $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/info') {
                Get-PlaylistInfo $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/track') {
                Get-Track $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/open') {
                Open-Folder $ctx
            } elseif ($method -eq 'POST' -and $path -eq '/api/clipboard') {
                Get-ClipboardText $ctx
            } else {
                Send-Json $ctx @{ error = 'Introuvable' } 404
            }
            Write-Host "$method $path -> $($ctx.Response.StatusCode)"
        } catch {
            Write-Host "Erreur : $_"
            try { Send-Json $ctx @{ error = "$_" } 500 } catch { }
        }
        $script:LastSeen = [DateTime]::Now
        $script:Seen = $true
        if ($path -eq '/api/bye') { $script:ByeAt = $script:LastSeen }
    }
} catch {
    Show-Error "Le convertisseur s'est arrete a cause d'une erreur :`n`n$_"
} finally {
    $listener.Stop()
    try { Stop-Transcript | Out-Null } catch { }
}
