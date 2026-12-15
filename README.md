<p align="center">
  <img src="docs/icone.png" width="96" alt="">
</p>

<h1 align="center">Convertisseur Audio</h1>

<p align="center">
  Colle des liens SoundCloud, YouTube, Bandcamp, Mixcloud… et récupère chaque morceau en fichier audio propre,<br>
  avec l'artiste, le titre et la pochette — prêt pour Rekordbox.
</p>

<p align="center">
  <a href="https://github.com/bizy-afk/convertisseur-audio/releases/latest/download/Convertisseur-Audio.exe"><b>⬇ Télécharger pour Windows</b></a>
  &nbsp;·&nbsp; <a href="#english">English</a>
</p>

<p align="center">
  <img src="docs/capture-liste.jpg" width="720" alt="La liste des morceaux en cours de téléchargement : certains sont terminés, un est protégé, les autres sont en attente">
</p>

---

## Pourquoi

Préparer un set à partir de morceaux trouvés sur SoundCloud ou YouTube, c'est souvent : un site de conversion douteux par morceau, des fichiers mal nommés, pas d'artiste dans les métadonnées, et tout à ranger à la main avant de l'importer dans son logiciel de mix.

Convertisseur Audio fait tout ça en une fois, sans terminal ni réglage compliqué : on colle ses liens, on clique, les fichiers arrivent rangés dans un dossier.

## Fonctionnalités

- **Plusieurs liens d'un coup** — sons seuls, playlists, plateformes mélangées. Les doublons sont retirés automatiquement.
- **Un fichier par morceau**, dans le format de son choix : AIFF, WAV, FLAC ou MP3 320 kbps.
- **Métadonnées propres** — artiste et titre séparés (`Artiste - Titre`), album = playlist d'origine, pochette intégrée et recadrée en carré. Les mentions parasites (« Official Video », « FREE DL », « [4K] »…) sont retirées, celles qui décrivent la version (« Extended Mix », « Remix », « feat. ») sont gardées.
- **Rien ne bloque** — un morceau protégé ou indisponible est signalé en clair et la file continue. Chaque morceau peut être lancé, passé ou relancé individuellement.
- **Réglages mémorisés** — dossier de destination et format choisis une fois pour toutes.
- **Mises à jour automatiques** — l'application vérifie au lancement si une nouvelle version existe et s'installe toute seule.

**Plateformes :** SoundCloud, YouTube, YouTube Music, Bandcamp, Mixcloud, Audiomack, Hearthis, Vimeo, Dailymotion, TikTok, Twitch, Reddit, Bilibili, Archive.org. Instagram, Facebook et X fonctionnent quand le contenu est public.
Les services protégés par DRM (Spotify, Deezer, Apple Music, Tidal, Amazon Music) ne sont pas pris en charge.

<p align="center">
  <img src="docs/capture-accueil.jpg" width="720" alt="L'écran d'accueil : dossier de destination, choix du format et zone où coller les liens">
</p>

## Installation

1. [Télécharger **Convertisseur-Audio.exe**](https://github.com/bizy-afk/convertisseur-audio/releases/latest/download/Convertisseur-Audio.exe) (Windows 10 ou 11).
2. Double-cliquer dessus. Si Windows affiche « Windows a protégé votre ordinateur », cliquer sur *Informations complémentaires* puis *Exécuter quand même* (l'application n'est pas signée numériquement).
3. C'est tout : l'application s'installe dans le profil de l'utilisateur (aucun droit administrateur), crée une icône sur le Bureau et s'ouvre. Au premier lancement, elle télécharge ses outils (≈ 170 Mo, une seule fois).

Le fichier téléchargé peut ensuite être supprimé. Pour désinstaller : supprimer le dossier `%LOCALAPPDATA%\ConvertisseurAudio` et l'icône du Bureau.

## Utilisation

1. Choisir le dossier d'enregistrement et le format (une seule fois).
2. Coller un ou plusieurs liens, puis **Analyser**.
3. Vérifier le nom du dossier proposé, puis **Tout télécharger**.

> À utiliser pour ses propres morceaux, ceux proposés en téléchargement libre, ou ceux dont on a les droits.

## Comment ça marche

L'application est volontairement légère et sans dépendance à installer :

| Élément | Rôle |
|---|---|
| `launcher/Launcher.cs` | Le `.exe` (C#, .NET Framework intégré à Windows) : installation, mises à jour depuis les *releases* GitHub, raccourcis. |
| `app/serveur.ps1` | Petit serveur local en PowerShell (`localhost` uniquement) qui pilote les outils et applique les métadonnées. |
| `app/index.html` | L'interface, affichée dans une fenêtre d'application Edge. |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) · [FFmpeg](https://ffmpeg.org) · [Deno](https://deno.com) | Téléchargés au premier lancement : récupération de l'audio, conversion, prise en charge de YouTube. |

Compiler le `.exe` : `powershell -ExecutionPolicy Bypass -File scripts\build.ps1` (aucun outil à installer, le compilateur C# est fourni avec Windows).

---

<a id="english"></a>

## English

**Convertisseur Audio** turns links from SoundCloud, YouTube, Bandcamp, Mixcloud and more into clean audio files — one file per track, with artist, title and cover art, ready for Rekordbox.

- Paste **several links at once** (single tracks, playlists, mixed platforms); duplicates are removed.
- Choose **AIFF, WAV, FLAC or MP3 320**.
- **Clean metadata**: artist/title split, playlist as album, square cover art, noise like "Official Video" or "FREE DL" removed while "Extended Mix" or "Remix" are kept.
- **Nothing blocks**: unavailable or DRM-protected tracks are reported in plain language and the queue keeps going; any track can be started, skipped or retried on its own.
- **Remembers your settings** and **updates itself** from GitHub releases.

**Install:** [download **Convertisseur-Audio.exe**](https://github.com/bizy-afk/convertisseur-audio/releases/latest/download/Convertisseur-Audio.exe) and double-click it (Windows 10/11, no admin rights needed). If SmartScreen warns, click *More info* → *Run anyway* (the app is not code-signed). The interface is in French.

DRM-protected services (Spotify, Deezer, Apple Music, Tidal, Amazon Music) are not supported. Use it for your own tracks, free downloads, or content you have the rights to.

**Under the hood:** a small C# launcher (installer + auto-updater), a local PowerShell server bound to `localhost`, an HTML interface shown in an Edge app window, and [yt-dlp](https://github.com/yt-dlp/yt-dlp), [FFmpeg](https://ffmpeg.org) and [Deno](https://deno.com) downloaded on first run.

---

<p align="center"><sub>Licence MIT · Conçu par <a href="https://github.com/bizy-afk">Bizzy</a></sub></p>
