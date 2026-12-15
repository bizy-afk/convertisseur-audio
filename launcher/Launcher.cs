// Convertisseur Audio - lanceur
// Un seul fichier .exe qui :
//   1. installe l'application dans %LOCALAPPDATA%\ConvertisseurAudio (premiere fois)
//   2. verifie s'il existe une nouvelle version sur GitHub et se met a jour
//   3. cree les raccourcis Bureau + menu Demarrer
//   4. demarre le serveur local (PowerShell, sans fenetre) qui ouvre l'interface
// Les fichiers de l'application (serveur.ps1, index.html, icone.ico) sont embarques
// dans le .exe sous forme d'archive (ressource "payload.zip").

using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("Convertisseur Audio")]
[assembly: AssemblyProduct("Convertisseur Audio")]
[assembly: AssemblyDescription("Convertit des liens SoundCloud, YouTube, Bandcamp... en fichiers audio")]

static class Program
{
    const string AppName = "Convertisseur Audio";
    const string Repo = "bizy-afk/convertisseur-audio";
    const string ExeName = "Convertisseur Audio.exe";

    static string DataDir, AppDir, InstalledExe;

    [STAThread]
    static void Main(string[] args)
    {
        try { Run(args); }
        catch (Exception e)
        {
            MessageBox.Show("Le convertisseur n'a pas pu demarrer :\n\n" + e.Message, AppName,
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    static void Run(string[] args)
    {
        // TLS 1.2 obligatoire pour GitHub (le .NET Framework ne l'active pas toujours par defaut)
        ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        DataDir = Path.Combine(local, "ConvertisseurAudio");
        AppDir = Path.Combine(DataDir, "app");
        InstalledExe = Path.Combine(DataDir, ExeName);

        // Ancienne version ("Convertisseur SoundCloud") : on recupere outils et reglages
        string oldDir = Path.Combine(local, "ConvertisseurSoundCloud");
        if (!Directory.Exists(DataDir) && Directory.Exists(oldDir))
        {
            try { Directory.Move(oldDir, DataDir); } catch { }
        }
        Directory.CreateDirectory(DataDir);
        TryDelete(InstalledExe + ".old");

        Version mine = Norm(Version.Parse(BuildInfo.Version));
        string self = Application.ExecutablePath;
        bool isInstalled = SamePath(self, InstalledExe);

        // Lance depuis un autre endroit (Telechargements, cle USB...) : on s'installe,
        // sauf si la version deja installee est plus recente
        if (!isInstalled)
        {
            Version installed = FileVersion(InstalledExe);
            if (installed != null && installed > mine)
            {
                Process.Start(InstalledExe);
                return;
            }
            // Si l'appli installee est ouverte, son .exe est verrouille : on le renomme d'abord
            TryDelete(InstalledExe + ".old");
            if (File.Exists(InstalledExe)) File.Move(InstalledExe, InstalledExe + ".old");
            File.Copy(self, InstalledExe, true);
        }

        // Mise a jour : nouvelle version publiee sur GitHub ?
        bool justUpdated = Array.IndexOf(args, "--updated") >= 0;
        if (!justUpdated)
        {
            Version remote = RemoteVersion();
            if (remote != null && remote > mine && Update(remote)) return;
        }

        // Fichiers de l'application : (re)installes si absents ou d'une autre version
        bool fresh = InstalledAppVersion() != BuildInfo.Version;
        if (fresh) ExtractPayload();

        UpdateShortcuts();

        string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        string arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File \"" +
                           Path.Combine(AppDir, "serveur.ps1") + "\"";
        if (justUpdated) arguments += " -Updated " + BuildInfo.Version;
        var psi = new ProcessStartInfo(ps, arguments)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
            WorkingDirectory = AppDir
        };
        Process.Start(psi);
    }

    // ---------- Mise a jour ----------

    static Version RemoteVersion()
    {
        try
        {
            string s = Download("https://github.com/" + Repo + "/releases/latest/download/version.txt", 6000);
            return Norm(Version.Parse(s.Trim()));
        }
        catch { return null; }   // pas d'internet, GitHub injoignable... on continue avec la version actuelle
    }

    static bool Update(Version remote)
    {
        Form splash = Splash("Mise a jour vers la version " + remote + "...");
        try
        {
            string tmp = Path.Combine(Path.GetTempPath(), "ConvertisseurAudio-" + remote + ".exe");
            using (var wc = NewClient())
                wc.DownloadFile("https://github.com/" + Repo + "/releases/latest/download/Convertisseur-Audio.exe", tmp);
            if (new FileInfo(tmp).Length < 10000) return false;

            // Un .exe en cours d'execution ne peut pas etre remplace, mais il peut etre renomme
            TryDelete(InstalledExe + ".old");
            if (File.Exists(InstalledExe)) File.Move(InstalledExe, InstalledExe + ".old");
            File.Move(tmp, InstalledExe);
            Process.Start(InstalledExe, "--updated");
            return true;
        }
        catch
        {
            // Echec : on remet l'ancien lanceur en place et on continue normalement
            if (!File.Exists(InstalledExe) && File.Exists(InstalledExe + ".old"))
                File.Move(InstalledExe + ".old", InstalledExe);
            return false;
        }
        finally { splash.Close(); }
    }

    static string Download(string url, int timeoutMs)
    {
        var req = (HttpWebRequest)WebRequest.Create(url);
        req.Timeout = timeoutMs;
        req.ReadWriteTimeout = timeoutMs;
        req.UserAgent = "ConvertisseurAudio";
        using (var res = req.GetResponse())
        using (var r = new StreamReader(res.GetResponseStream())) return r.ReadToEnd();
    }

    static WebClient NewClient()
    {
        var wc = new WebClient();
        wc.Headers.Add("User-Agent", "ConvertisseurAudio");
        return wc;
    }

    // ---------- Installation des fichiers ----------

    static string InstalledAppVersion()
    {
        try { return File.ReadAllText(Path.Combine(AppDir, "version.txt")).Trim(); } catch { return null; }
    }

    static void ExtractPayload()
    {
        Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip");
        if (s == null) throw new Exception("Fichiers de l'application introuvables dans le .exe.");
        Directory.CreateDirectory(AppDir);
        using (var zip = new ZipArchive(s, ZipArchiveMode.Read))
        {
            foreach (var entry in zip.Entries)
            {
                if (string.IsNullOrEmpty(entry.Name)) continue;
                string dest = Path.GetFullPath(Path.Combine(AppDir, entry.FullName));
                if (!dest.StartsWith(AppDir, StringComparison.OrdinalIgnoreCase)) continue;
                Directory.CreateDirectory(Path.GetDirectoryName(dest));
                entry.ExtractToFile(dest, true);
            }
        }
    }

    // ---------- Raccourcis ----------

    static void UpdateShortcuts()
    {
        string flag = Path.Combine(DataDir, "raccourcis.ok");
        bool first = !File.Exists(flag);
        string[] dirs = {
            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
            Environment.GetFolderPath(Environment.SpecialFolder.Programs)
        };
        foreach (string dir in dirs)
        {
            string lnk = Path.Combine(dir, AppName + ".lnk");
            string oldLnk = Path.Combine(dir, "Convertisseur SoundCloud.lnk");   // ancien nom
            bool hadOld = File.Exists(oldLnk);
            if (hadOld) TryDelete(oldLnk);
            // Raccourci supprime volontairement par l'utilisateur : on ne le remet pas
            if (!first && !hadOld && !File.Exists(lnk)) continue;
            try { CreateShortcut(lnk); } catch { }
        }
        try { File.WriteAllText(flag, "ok"); } catch { }
    }

    static void CreateShortcut(string path)
    {
        Type t = Type.GetTypeFromProgID("WScript.Shell");
        object shell = Activator.CreateInstance(t);
        object lnk = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { path });
        Type lt = lnk.GetType();
        lt.InvokeMember("TargetPath", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe });
        lt.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, lnk, new object[] { DataDir });
        lt.InvokeMember("IconLocation", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe + ",0" });
        lt.InvokeMember("Description", BindingFlags.SetProperty, null, lnk, new object[] { "Convertir des liens audio en fichiers" });
        lt.InvokeMember("Save", BindingFlags.InvokeMethod, null, lnk, null);
    }

    // ---------- Utilitaires ----------

    static Version FileVersion(string path)
    {
        try
        {
            if (!File.Exists(path)) return null;
            return Norm(Version.Parse(FileVersionInfo.GetVersionInfo(path).FileVersion));
        }
        catch { return null; }
    }

    // "1.2.0.0" et "1.2.0" doivent etre egales : on compare sur 3 nombres
    static Version Norm(Version v)
    {
        return new Version(v.Major, v.Minor, Math.Max(v.Build, 0));
    }

    static bool SamePath(string a, string b)
    {
        return string.Equals(Path.GetFullPath(a), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase);
    }

    static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }

    static Form Splash(string text)
    {
        var f = new Form
        {
            Text = AppName, FormBorderStyle = FormBorderStyle.FixedDialog, StartPosition = FormStartPosition.CenterScreen,
            Width = 380, Height = 120, ControlBox = false, TopMost = true, BackColor = Color.FromArgb(26, 28, 31)
        };
        try { f.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        f.Controls.Add(new Label
        {
            Text = text, Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter,
            ForeColor = Color.White, Font = new Font("Segoe UI", 10f)
        });
        f.Show();
        f.Refresh();
        return f;
    }
}
