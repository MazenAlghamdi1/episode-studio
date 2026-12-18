@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Episode Studio
color 0E
cd /d "%~dp0"

rem ======================================================================
rem  Episode Studio  -  https://github.com/MazenAlghamdi1/episode-studio
rem   1) finds the Opening / Ending by listening (needs 2+ episodes of an arc)
rem   2) cuts OP, ED and everything after the ED, and makes a clean 720p copy
rem   3) AI-upscales to 1440p with Real-ESRGAN (anime model) on the GPU
rem   4) joins all episodes into ONE video, in order, with a chapter per episode
rem  Safe to close any time: work is saved every minute and the next run resumes.
rem  Usage: double-click (or drop the episodes folder on it). The tool opens in your browser.
rem  Output: "Upscaled 1440p No OP-ED" folder next to your episodes.
rem ======================================================================

set "TOOLS=%LOCALAPPDATA%\EpisodeStudio"
set "V2XDIR=%TOOLS%\video2x"
set "V2X=%V2XDIR%\video2x.exe"
set "V2X_URL=https://github.com/k4yt3x/video2x/releases/download/6.4.0/video2x-windows-amd64.zip"
set "VC_URL=https://aka.ms/vs/17/release/vc_redist.x64.exe"
if not exist "%TOOLS%" mkdir "%TOOLS%"

echo.
echo  =====================================================
echo                 E P I S O D E   S T U D I O
echo     cut Opening/Ending  +  AI upscale to 1440p
echo  =====================================================
echo.

rem ---------- Video2X ----------
if exist "%V2X%" goto :have_v2x
echo  First run: downloading Video2X (about 190 MB)...
curl.exe -L --fail --progress-bar -o "%TOOLS%\video2x.zip" "%V2X_URL%"
if not exist "%TOOLS%\video2x.zip" goto :dl_fail
if not exist "%V2XDIR%" mkdir "%V2XDIR%"
tar -xf "%TOOLS%\video2x.zip" -C "%V2XDIR%" >nul 2>&1
if not exist "%V2X%" powershell -NoProfile -Command "Expand-Archive -Force -LiteralPath '%TOOLS%\video2x.zip' -DestinationPath '%V2XDIR%'"
del /f /q "%TOOLS%\video2x.zip" >nul 2>&1
if not exist "%V2X%" goto :dl_fail
:have_v2x

rem ---------- ffmpeg ----------
set "FF="
for %%P in ("C:\ffmpeg\bin\ffmpeg.exe" "C:\ffmpeg\ffmpeg.exe" "%TOOLS%\ffmpeg\bin\ffmpeg.exe") do if not defined FF if exist "%%~P" set "FF=%%~P"
if not defined FF for %%X in (ffmpeg.exe) do if not "%%~$PATH:X"=="" set "FF=%%~$PATH:X"
if defined FF goto :ff_ok
echo  Downloading ffmpeg (about 200 MB, first time only)...
curl.exe -L --fail --progress-bar -o "%TOOLS%\ffmpeg.zip" "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip"
if not exist "%TOOLS%\ffmpeg.zip" goto :dl_fail
if not exist "%TOOLS%\ffx" mkdir "%TOOLS%\ffx"
tar -xf "%TOOLS%\ffmpeg.zip" -C "%TOOLS%\ffx" >nul 2>&1
for /d %%D in ("%TOOLS%\ffx\ffmpeg-*") do if exist "%%~D\bin\ffmpeg.exe" move "%%~D" "%TOOLS%\ffmpeg" >nul
del /f /q "%TOOLS%\ffmpeg.zip" >nul 2>&1
set "FF=%TOOLS%\ffmpeg\bin\ffmpeg.exe"
if not exist "%FF%" goto :dl_fail
:ff_ok
set "FP=%FF:ffmpeg.exe=ffprobe.exe%"
if not exist "%FP%" goto :dl_fail

rem ---------- GPU ----------
call :detect_gpu
if defined GPU_OK goto :gpu_ready
echo  Installing Microsoft Visual C++ runtime (press Yes if Windows asks)...
curl.exe -L --fail -s -o "%TOOLS%\vc_redist.x64.exe" "%VC_URL%"
if exist "%TOOLS%\vc_redist.x64.exe" start /wait "" "%TOOLS%\vc_redist.x64.exe" /install /passive /norestart
call :detect_gpu
if defined GPU_OK goto :gpu_ready
echo.
echo  [!] No usable GPU found. Update your graphics driver, then run this again.
pause
exit /b 1
:gpu_ready
echo  GPU: %GPU_NAME%

rem ---------- build the analyser (built-in Windows C# compiler) ----------
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" goto :csc_fail
set "LN="
for /f "delims=:" %%N in ('findstr /n /b /c:"//##CSHARP##" "%~f0"') do set "LN=%%N"
if not defined LN goto :csc_fail
more +%LN% "%~f0" > "%TOOLS%\EpisodeStudio.cs"
"%CSC%" /nologo /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll /out:"%TOOLS%\EpisodeStudio.exe" "%TOOLS%\EpisodeStudio.cs" > "%TOOLS%\build.log" 2>&1
if errorlevel 1 goto :csc_fail

rem ---------- open the tool in the browser ----------
echo.
echo  Opening the tool in your browser...
if not "%~1"=="" "%TOOLS%\EpisodeStudio.exe" "%FF%" "%FP%" "%V2X%" %GPU% "%~1"
if "%~1"=="" "%TOOLS%\EpisodeStudio.exe" "%FF%" "%FP%" "%V2X%" %GPU%
echo.
pause
exit /b 0

:dl_fail
echo.
echo  [!] Download failed. Check your internet and run this again.
pause
exit /b 1

:csc_fail
echo.
echo  [!] Could not build the tool. Please open an issue on GitHub with a screenshot of this window.
if exist "%TOOLS%\build.log" type "%TOOLS%\build.log"
pause
exit /b 1

:detect_gpu
set "GPU="
set "GPU_NAME="
set "GPU_OK="
"%V2X%" -l > "%TOOLS%\gpus.txt" 2>&1
for /f "usebackq tokens=1* delims=." %%A in (`findstr /i "NVIDIA GeForce RTX" "%TOOLS%\gpus.txt"`) do if not defined GPU (set "GPU=%%A" & set "GPU_NAME=%%B")
if defined GPU goto :gpu_check
findstr /i "GPU" "%TOOLS%\gpus.txt" >nul 2>&1 || goto :eof
set "GPU=0"
set "GPU_NAME=device 0"
:gpu_check
echo %GPU%| findstr /r "^[0-9][0-9]*$" >nul || set "GPU=0"
set "GPU_OK=1"
goto :eof

rem ======================================================================
rem  Everything below is generated by build.py from src/. Edit src/, not this file.
rem ======================================================================
//##CSHARP##
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net.Sockets;
using System.Net;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using System;


public class Ep
{
    public string Path, Name;
    public double Dur;
    public uint[] FpStart, FpEnd;
    public float[] EnvStart, EnvEnd;
    public double EndOff;
    public double OpS = -1, OpE = -1, EdS = -1;
    public bool Analyzed;
    public bool OpKept;           // opening found but kept on purpose
    public string Status = "waiting";
    public double P;              // 0..1 progress of this episode
    public int PartsDone, PartsTotal;
}

public class Job
{
    public Process P;
    public int K;
    public string In, Out, Tmp;
    public long Total;
    public volatile int Cur;      // live frame counter parsed from video2x (if it prints one)
}

// ======================================================================
//  Shared state (read by the web page, written by the engine)
// ======================================================================
public static class S
{
    public static readonly object L = new object();
    public static string Folder = "";
    public static string Phase = "idle";     // idle analyzing working joining done stopped error
    public static string Msg = "";
    public static List<Ep> Eps = new List<Ep>();
    public static double Fps = 0, Eta = -1;
    public static string Joined = "";
    public static string OutDir = "";
    public static List<string> Log = new List<string>();
    public static bool CutOp = true, CutEd = true, Join = true;
    public static string KeepOp = "";
    public static int Workers = 2;
    public static bool Cloud = false;
    public static volatile bool Running = false;
    public static volatile bool StopReq = false;
    public static List<Process> Procs = new List<Process>();

    public static void Add(string line)
    {
        lock (L)
        {
            Log.Add(DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture) + "  " + line);
            if (Log.Count > 400) Log.RemoveRange(0, Log.Count - 400);
        }
        Console.WriteLine("  " + line);
    }
}

public static class Engine
{
    public static string FF, FP, V2X, GPU;
    public const string OUTNAME = "Upscaled 1440p No OP-ED";
    public const string FINNAME = "Finished";
    public const string CLOUDNAME = "Cloud upload";
    static CultureInfo IC = CultureInfo.InvariantCulture;
    const double REGION = 480, MINLEN = 50, MAXLEN = 160;

    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint esFlags);
    static void Awake(bool on)
    {
        try { SetThreadExecutionState(on ? 0x80000001u : 0x80000000u); } catch { }
    }

    public static string F(double v) { return v.ToString("0.000", IC); }
    public static string T(double s)
    {
        if (s < 0) return "--:--";
        int m = (int)(s / 60); double r = s - m * 60;
        return m.ToString("00", IC) + ":" + r.ToString("00.0", IC);
    }
    public static string Q(string s) { return "\"" + s + "\""; }

    // ---------------- process helpers (every process is registered so Stop can kill it) ----------------
    static void Reg(Process p) { lock (S.L) S.Procs.Add(p); }
    static void Unreg(Process p) { lock (S.L) S.Procs.Remove(p); }

    public static byte[] RunBytes(string exe, string args)
    {
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true; psi.CreateNoWindow = true;
        using (Process p = Process.Start(psi))
        {
            p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs a) { };
            p.BeginErrorReadLine();
            MemoryStream ms = new MemoryStream();
            p.StandardOutput.BaseStream.CopyTo(ms);
            p.WaitForExit();
            return ms.ToArray();
        }
    }

    // runs a process with hidden output, logs its last error lines
    public static int Run(string exe, string args)
    {
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
        Process p = Process.Start(psi);
        Reg(p);
        List<string> errs = new List<string>();
        p.OutputDataReceived += delegate (object o, DataReceivedEventArgs a) { };
        p.ErrorDataReceived += delegate (object o, DataReceivedEventArgs a)
        {
            if (a.Data == null) return;
            string d = a.Data.Trim();
            if (d.Length == 0 || d.StartsWith("frame=") || d.StartsWith("size=")) return;
            lock (errs) { errs.Add(d); if (errs.Count > 6) errs.RemoveAt(0); }
        };
        p.BeginOutputReadLine(); p.BeginErrorReadLine();
        p.WaitForExit();
        Unreg(p);
        int rc = p.ExitCode;
        if (rc != 0 && !S.StopReq) lock (errs) foreach (string e in errs) S.Add("    " + e);
        p.Dispose();
        return rc;
    }

    static Job StartV2X(string args, Job j)
    {
        ProcessStartInfo psi = new ProcessStartInfo(V2X, args);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
        j.P = Process.Start(psi);
        Reg(j.P);
        j.P.OutputDataReceived += delegate (object o, DataReceivedEventArgs a) { };
        j.P.BeginOutputReadLine();
        Process pp = j.P;
        Thread t = new Thread(delegate ()
        {
            // progress bar uses \r, so read raw characters
            Regex rx = new Regex(@"frame=(\d+)/(\d+)");
            StringBuilder sb = new StringBuilder();
            try
            {
                StreamReader r = pp.StandardError;
                int c;
                while ((c = r.Read()) >= 0)
                {
                    if (c == '\r' || c == '\n')
                    {
                        if (sb.Length > 0)
                        {
                            Match m = rx.Match(sb.ToString());
                            int v; if (m.Success && int.TryParse(m.Groups[1].Value, out v)) j.Cur = v;
                            sb.Length = 0;
                        }
                    }
                    else if (sb.Length < 400) sb.Append((char)c);
                }
            }
            catch { }
        });
        t.IsBackground = true; t.Start();
        return j;
    }

    static void KillAll()
    {
        List<Process> ps;
        lock (S.L) ps = new List<Process>(S.Procs);
        foreach (Process p in ps) { try { if (!p.HasExited) p.Kill(); } catch { } }
    }

    public static void RequestStop()
    {
        if (!S.Running) return;
        S.StopReq = true;
        S.Add("Stopping... finished parts are kept.");
        KillAll();
    }

    // ---------------- probing ----------------
    public static string ProbeStr(string file, string args)
    {
        return Encoding.UTF8.GetString(RunBytes(FP, "-v error " + args + " " + Q(file))).Trim();
    }
    public static double DurationOf(string file)
    {
        if (!File.Exists(file)) return -1;
        double d;
        return double.TryParse(ProbeStr(file, "-show_entries format=duration -of csv=p=0"), NumberStyles.Float, IC, out d) ? d : -1;
    }
    public static long Frames(string file)
    {
        if (!File.Exists(file)) return -1;
        long n;
        string v = ProbeStr(file, "-select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0");
        return long.TryParse(v.Split('\n')[0].Trim(), out n) ? n : -1;
    }
    static short[] Pcm(string file, double ss, double t)
    {
        string a = "-nostdin -v error " + (ss > 0 ? "-ss " + F(ss) + " " : "") + "-t " + F(t) + " -i " + Q(file) +
                   " -map 0:a:0 -ac 1 -ar 8000 -f s16le -";
        byte[] b = RunBytes(FF, a);
        short[] s = new short[b.Length / 2];
        Buffer.BlockCopy(b, 0, s, 0, s.Length * 2);
        return s;
    }
    static float[] Envelope(short[] pcm)
    {
        int hop = 160, w = 400;
        int n = pcm.Length < w ? 0 : (pcm.Length - w) / hop + 1;
        float[] e = new float[n];
        for (int k = 0; k < n; k++)
        {
            double acc = 0; int o = k * hop;
            for (int i = 0; i < w; i++) { double v = pcm[o + i]; acc += v * v; }
            e[k] = (float)Math.Sqrt(acc / w);
        }
        return e;
    }
    static double Snap(float[] env, double c, double radius)
    {
        double hop = 0.02, half = 0.025;
        int lo = (int)Math.Floor((c - radius) / hop), hi = (int)Math.Ceiling((c + radius) / hop);
        if (lo < 0) lo = 0; if (hi > env.Length - 1) hi = env.Length - 1;
        if (hi < lo) return c;
        double best = double.MaxValue, pos = c;
        for (int k = lo; k <= hi; k++)
        {
            double t = k * hop + half;
            double v = env[k] * (1.0 + 0.05 * Math.Abs(t - c) / radius);
            if (v < best) { best = v; pos = t; }
        }
        return pos;
    }

    static string SortKey(string name)
    {
        return Regex.Replace(name.ToLowerInvariant(), @"\d+", delegate (Match m) { return m.Value.PadLeft(8, '0'); });
    }
    static bool IsVideo(string f)
    {
        string e = System.IO.Path.GetExtension(f).ToLowerInvariant();
        if (f.IndexOf(".part.", StringComparison.OrdinalIgnoreCase) >= 0) return false;
        return e == ".mp4" || e == ".mkv" || e == ".avi" || e == ".m4v" || e == ".webm" || e == ".mov";
    }

    // list the episodes of a folder (called when a folder is picked)
    public static void Scan(string folder)
    {
        List<Ep> eps = new List<Ep>();
        if (Directory.Exists(folder))
        {
            List<string> files = new List<string>();
            foreach (string f in Directory.GetFiles(folder)) if (IsVideo(f)) files.Add(f);
            files.Sort(delegate (string x, string y) { return string.CompareOrdinal(SortKey(System.IO.Path.GetFileName(x)), SortKey(System.IO.Path.GetFileName(y))); });
            string od = System.IO.Path.Combine(folder, OUTNAME);
            foreach (string f in files)
            {
                Ep e = new Ep(); e.Path = f; e.Name = System.IO.Path.GetFileName(f);
                if (File.Exists(System.IO.Path.Combine(od, System.IO.Path.GetFileNameWithoutExtension(f) + ".mp4"))) { e.Status = "done"; e.P = 1; }
                eps.Add(e);
            }
        }
        lock (S.L)
        {
            S.Folder = folder; S.Eps = eps; S.Phase = "idle"; S.Joined = ""; S.Fps = 0; S.Eta = -1; S.Msg = "";
            S.OutDir = System.IO.Path.Combine(folder, OUTNAME);
            string j = FindJoined(folder, eps); if (j != null) S.Joined = j;
        }
    }

    // episode number from a file name such as "Show - 54 [1080p]" or "[Group] Show - 54"
    public static int EpisodeNumber(string name)
    {
        Match m = Regex.Match(name, @"-\s*(\d{1,4})(?!\d)");
        if (!m.Success) m = Regex.Match(name, @"(?<!\d)(\d{1,4})(?!\d)");
        return m.Success ? int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) : -1;
    }

    // "Keep opening in episodes", e.g. "54-77, 90": these episodes keep their opening
    static bool KeepOpening(string name)
    {
        int n = EpisodeNumber(name);
        if (n < 0 || string.IsNullOrEmpty(S.KeepOp)) return false;
        foreach (string raw in S.KeepOp.Split(new char[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries))
        {
            string[] ab = raw.Split(new char[] { '-', '\u2013', '~' }, StringSplitOptions.RemoveEmptyEntries);
            int a, b;
            if (ab.Length == 1 && int.TryParse(ab[0], out a) && n == a) return true;
            if (ab.Length == 2 && int.TryParse(ab[0], out a) && int.TryParse(ab[1], out b) && n >= Math.Min(a, b) && n <= Math.Max(a, b)) return true;
        }
        return false;
    }

    // the joined video of exactly these episodes: in "Finished", or where older versions saved it
    static string FindJoined(string folder, List<Ep> eps)
    {
        if (eps.Count < 2) return null;
        string name = JoinName(eps);
        foreach (string d in new string[] { System.IO.Path.Combine(folder, FINNAME), System.IO.Path.Combine(folder, OUTNAME) })
        {
            string f = System.IO.Path.Combine(d, name);
            if (File.Exists(f)) return f;
        }
        return null;
    }

    public static void Start(bool cutOp, bool cutEd, bool join, int workers, string keepOp, bool cloud)
    {
        if (S.Running) return;
        lock (S.L)
        {
            S.Cloud = cloud; S.KeepOp = keepOp ?? ""; S.CutOp = cutOp; S.CutEd = cutEd; S.Join = join; S.Workers = Math.Max(1, Math.Min(3, workers));
            S.Running = true; S.StopReq = false; S.Msg = "";
        }
        Thread t = new Thread(delegate ()
        {
            Awake(true);
            Clock.Reset(); Clock.Start(); EtaGuess = true;
            try { RunAll(); }
            catch (Exception ex) { S.Add("ERROR: " + ex.Message); lock (S.L) { S.Phase = "error"; S.Msg = ""; } }
            finally
            {
                Awake(false);
                lock (S.L)
                {
                    if (S.StopReq && S.Phase != "error")
                    {
                        S.Phase = "stopped";
                        foreach (Ep e in S.Eps) if (e.Status != "done" && e.Status != "failed" && e.Status != "waiting") e.Status = "stopped";
                    }
                    S.Running = false; S.Fps = 0; S.Eta = -1;
                }
            }
        });
        t.IsBackground = true;
        t.Start();
    }

    // ======================================================================
    //  The work
    // ======================================================================
    static void RunAll()
    {
        Scan(S.Folder);   // fresh list (picks up files added since)
        List<Ep> eps; lock (S.L) eps = S.Eps;
        if (eps.Count == 0) { lock (S.L) S.Phase = "idle"; return; }
        bool wantCut = (S.CutOp || S.CutEd) && eps.Count >= 2;

        // ---- 1) listen ----
        lock (S.L) S.Phase = "analyzing";
        S.Add("Finding Opening/Ending in " + eps.Count + " episode(s)...");
        foreach (Ep e in eps)
        {
            if (S.StopReq) return;
            string prev = e.Status;
            e.Status = "listening";
            e.Dur = DurationOf(e.Path);
            if (wantCut && e.Dur >= 300)
            {
                double reg = Math.Min(REGION, e.Dur / 2);
                short[] s = Pcm(e.Path, 0, reg);
                e.FpStart = NFp.Fingerprint(s); e.EnvStart = Envelope(s);
                e.EndOff = Math.Max(0, e.Dur - reg);
                short[] t = Pcm(e.Path, e.EndOff, reg + 1);
                e.FpEnd = NFp.Fingerprint(t); e.EnvEnd = Envelope(t);
            }
            e.Status = prev == "done" ? "done" : "waiting";
        }
        if (S.StopReq) return;
        for (int i = 0; i < eps.Count; i++)
        {
            Ep e = eps[i];
            if (e.FpStart == null) continue;
            double bestOp = 0, bestEd = 0;
            for (int d = -2; d <= 2; d++)
            {
                int j = i + d;
                if (d == 0 || j < 0 || j >= eps.Count || eps[j].FpStart == null) continue;
                int[] m = NFp.Match(e.FpStart, eps[j].FpStart, MINLEN);
                if (m != null)
                {
                    double s0 = m[0] * NFp.FrameSec, s1 = m[1] * NFp.FrameSec, L = s1 - s0;
                    if (L >= MINLEN && L <= MAXLEN && L > bestOp) { bestOp = L; e.OpS = s0; e.OpE = s1; }
                }
                m = NFp.Match(e.FpEnd, eps[j].FpEnd, MINLEN);
                if (m != null)
                {
                    double s0 = m[0] * NFp.FrameSec, s1 = m[1] * NFp.FrameSec, L = s1 - s0;
                    if (L >= MINLEN && L <= MAXLEN && L > bestEd) { bestEd = L; e.EdS = s0; }
                }
            }
            if (e.OpS >= 0) { e.OpS = Snap(e.EnvStart, e.OpS, 1.0); e.OpE = Snap(e.EnvStart, e.OpE, 1.0); }
            if (e.EdS >= 0) e.EdS = Snap(e.EnvEnd, e.EdS, 1.0) + e.EndOff;
            if (e.OpS >= 0 && e.EdS >= 0 && e.OpE > e.EdS) e.EdS = -1;
            if (e.OpS >= 0 && e.OpS < 1.0) e.OpS = 0;
            e.OpKept = false;
            if (!S.CutOp) { e.OpS = -1; e.OpE = -1; }
            else if (e.OpS >= 0 && KeepOpening(e.Name)) { e.OpS = -1; e.OpE = -1; e.OpKept = true; }
            if (!S.CutEd) e.EdS = -1;
        }
        foreach (Ep e in eps)
        {
            e.Analyzed = wantCut;
            e.FpStart = null; e.FpEnd = null; e.EnvStart = null; e.EnvEnd = null;   // free memory (only after ALL matching is done)
        }

        // ---- 2) episodes ----
        lock (S.L) S.Phase = "working";
        GuessEta(eps);
        string dir = System.IO.Path.Combine(S.Folder, OUTNAME);
        Directory.CreateDirectory(dir);
        long framesDoneRun = 0; Stopwatch runClock = new Stopwatch();
        int failed = 0, sent = 0;
        string cloudDir = System.IO.Path.Combine(S.Folder, CLOUDNAME);
        if (S.Cloud) Directory.CreateDirectory(cloudDir);
        foreach (Ep e in eps)
        {
            if (S.StopReq) return;
            string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
            string outF = System.IO.Path.Combine(dir, bn + ".mp4");
            if (File.Exists(outF))
            {
                e.Status = "done"; e.P = 1;
                // an episode upscaled elsewhere (in the cloud) leaves its prepared copy behind
                string work = System.IO.Path.Combine(dir, "_work " + bn);
                if (Directory.Exists(work)) { try { Directory.Delete(work, true); } catch { } }
                continue;
            }
            if (S.Cloud)
            {
                if (CloudPrep(e, dir, cloudDir)) { e.Status = "cloud"; e.P = 1; sent++; }
                else if (!S.StopReq) { e.Status = "failed"; failed++; }
                if (S.StopReq) return;
                continue;
            }
            S.Add("[" + e.Name + "]  OP " + (e.OpS >= 0 ? T(e.OpS) + "-" + T(e.OpE) : (e.OpKept ? "kept" : "none")) + "  ED " + (e.EdS >= 0 ? T(e.EdS) + "-end" : "none"));
            bool ok = DoEpisode(e, dir, outF, eps, ref framesDoneRun, runClock);
            if (S.StopReq) return;
            if (ok) { e.Status = "done"; e.P = 1; }
            else { e.Status = "failed"; failed++; }
        }

        if (S.Cloud)
        {
            S.Add(sent + " episode(s) ready in \"" + CLOUDNAME + "\". Upload that folder to the cloud server, then put what it makes into \"" + OUTNAME + "\" and press Start again.");
            lock (S.L) { S.Phase = "cloud"; if (failed > 0) S.Msg = "failed"; }
            return;
        }

        // ---- 3) join ----
        bool allOk = failed == 0 && eps.Count >= 2 && S.Join;
        if (allOk)
        {
            string fin = System.IO.Path.Combine(S.Folder, FINNAME);
            Directory.CreateDirectory(fin);
            lock (S.L) S.Phase = "joining";
            List<List<Ep>> groups = new List<List<Ep>>();
            groups.Add(eps);
            string first = null;
            foreach (List<Ep> g in groups)
            {
                if (S.StopReq) return;
                if (g.Count < 2) { S.Add("[" + g[0].Name + "] has a picture shape of its own - kept as a single episode."); continue; }
                List<string> outs = new List<string>(), titles = new List<string>();
                foreach (Ep e in g)
                {
                    string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
                    outs.Add(System.IO.Path.Combine(dir, bn + ".mp4")); titles.Add(bn);
                }
                string joined = System.IO.Path.Combine(fin, JoinName(g));
                string older = System.IO.Path.Combine(dir, JoinName(g));
                if (!File.Exists(joined) && File.Exists(older)) { try { File.Move(older, joined); } catch { joined = older; } }
                if (File.Exists(joined)) S.Add("Already joined: " + System.IO.Path.GetFileName(joined));
                else
                {
                    S.Add("Joining " + g.Count + " episodes into one video...");
                    if (!JoinFiles(outs, titles, joined, dir)) { S.Add("Joining failed (single episodes are fine)."); joined = null; }
                    else S.Add("Joined: " + System.IO.Path.GetFileName(joined));
                }
                if (joined != null && first == null) first = joined;
            }
            if (S.StopReq) return;
            lock (S.L) S.Joined = first ?? "";
        }
        lock (S.L)
        {
            S.Phase = "done";
            if (failed > 0) S.Msg = "failed";
        }
        S.Add("Finished. Failed: " + failed);
    }

    static double Expected(Ep e)
    {
        return e.Dur - (e.OpS >= 0 ? e.OpE - e.OpS : 0) - (e.EdS >= 0 ? e.Dur - e.EdS : 0);
    }

    public static Stopwatch Clock = new Stopwatch();
    public static bool EtaGuess = true;

    // before the real speed is known, guess it (RTX 4060: ~11 fps with 1 part, more with 2-3)
    static void GuessEta(List<Ep> eps)
    {
        double fps = S.Workers <= 1 ? 11 : (S.Workers == 2 ? 15 : 17);
        double min = 0;
        foreach (Ep e in eps)
            if (e.Status != "done") min += (Expected(e) > 0 ? Expected(e) : 1200) * 24.0 / fps / 60.0 + 2.0;
        lock (S.L) { S.Eta = min; EtaGuess = true; }
    }

    static void UpdateEta(List<Ep> eps, Ep cur, long curLeft, double fps)
    {
        if (fps <= 0) return;
        EtaGuess = false;
        double frames = curLeft;
        bool after = false;
        foreach (Ep e in eps)
        {
            if (e == cur) { after = true; continue; }
            if (after && e.Status != "done") frames += Expected(e) * 24.0 + fps * 120;   // + ~2 min (cut, split, assemble) each
        }
        lock (S.L) { S.Fps = fps; S.Eta = frames / fps / 60.0; }
    }

    static bool Prep(Ep e, string temp, bool gpu)
    {
        List<string> cuts = new List<string>();
        if (e.OpS >= 0) cuts.Add("between(t," + F(e.OpS) + "," + F(e.OpE) + ")");
        if (e.EdS >= 0) cuts.Add("between(t," + F(e.EdS) + "," + F(e.Dur + 5) + ")");
        string vf, af;
        if (cuts.Count > 0)
        {
            string expr = "not(" + string.Join("+", cuts.ToArray()) + ")";
            vf = "select='" + expr + "',setpts=N/FRAME_RATE/TB,";
            af = "aselect='" + expr + "',asetpts=N/SR/TB";
        }
        else { vf = ""; af = "anull"; }
        string filt = "[0:v:0]" + vf + "scale=-2:720:flags=lanczos[v];[0:a:0]" + af + "[a]";
        string enc = gpu ? "-c:v h264_nvenc -preset p4 -tune hq -rc constqp -qp 14 -bf 0" : "-c:v libx264 -crf 10 -preset veryfast -bf 0";
        if (File.Exists(temp)) File.Delete(temp);
        Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(e.Path) + " -filter_complex \"" + filt +
                "\" -map [v] -map [a] " + enc + " -pix_fmt yuv420p -c:a aac -b:a 192k " + Q(temp));
        if (!File.Exists(temp) || new FileInfo(temp).Length == 0) return false;
        double d = DurationOf(temp);
        return d > 0.5 && Math.Abs(d - Expected(e)) <= 3;
    }

    static bool prepGpu = true;
    const int PAD = 8;

    static double FpsOf(string file)
    {
        string r = ProbeStr(file, "-select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0").Split('\n')[0].Trim();
        string[] q = r.Split('/');
        double a, b;
        if (q.Length == 2 && double.TryParse(q[0], NumberStyles.Float, IC, out a) && double.TryParse(q[1], NumberStyles.Float, IC, out b) && b > 0) return a / b;
        return 24.0;
    }

    static double FirstPts(string file)
    {
        string r = ProbeStr(file, "-select_streams v:0 -read_intervals %+#1 -show_entries frame=pts_time -of csv=p=0").Split('\n')[0].Trim();
        double v; return double.TryParse(r, NumberStyles.Float, IC, out v) ? v : 0;
    }

    static bool PartOk(long got, long n, bool last)
    {
        return last ? (got >= n && got <= n + PAD) : got == n + PAD;
    }

    // keep exactly n frames of an upscaled part (copy when there are no B-frames, otherwise re-encode).
    // If it is up to 3 frames short (only possible for the episode's very last part), repeat its last frame.
    static bool TrimTo(string src, string dst, long n)
    {
        string tmp = dst + ".trim.mp4";
        if (File.Exists(tmp)) File.Delete(tmp);
        long have = Frames(src);
        if (have < n)
        {
            string vf = "-vf \"tpad=stop=" + (n - have) + ":stop_mode=clone,setpts=N/FRAME_RATE/TB\" ";
            Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 " + vf + "-frames:v " + n +
                    " -c:v hevc_nvenc -preset p6 -tune hq -rc vbr -cq 19 -b:v 0 -bf 0 -pix_fmt p010le " + Q(tmp));
            if (Frames(tmp) != n)
            {
                if (File.Exists(tmp)) File.Delete(tmp);
                Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 " + vf + "-frames:v " + n +
                        " -c:v libx264 -crf 17 -preset medium -bf 0 -pix_fmt yuv420p " + Q(tmp));
            }
            if (Frames(tmp) != n) { if (File.Exists(tmp)) File.Delete(tmp); return false; }
            File.Move(tmp, dst);
            return true;
        }
        string hb = ProbeStr(src, "-select_streams v:0 -show_entries stream=has_b_frames -of csv=p=0").Split('\n')[0].Trim();
        if (hb == "0")
            Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 -c copy -frames:v " + n + " " + Q(tmp));
        if (Frames(tmp) != n)
        {
            if (File.Exists(tmp)) File.Delete(tmp);
            Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 -frames:v " + n +
                    " -c:v hevc_nvenc -preset p6 -tune hq -rc vbr -cq 19 -b:v 0 -bf 0 -pix_fmt p010le " + Q(tmp));
            if (Frames(tmp) != n)
            {
                if (File.Exists(tmp)) File.Delete(tmp);
                Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 -frames:v " + n +
                        " -c:v libx264 -crf 17 -preset medium -bf 0 -pix_fmt yuv420p " + Q(tmp));
            }
        }
        if (Frames(tmp) != n) { if (File.Exists(tmp)) File.Delete(tmp); return false; }
        File.Move(tmp, dst);
        return true;
    }
    const string ENC_GPU = "-c hevc_nvenc --pix-fmt p010le -e preset=p6 -e tune=hq -e rc=vbr -e cq=19 -e bf=0";
    const string ENC_CPU = "-c libx264 --pix-fmt yuv420p -e crf=17 -e preset=medium -e bf=0";
    const string PROC = "-p realesrgan -s 2 --realesrgan-model realesr-animevideov3";

    // cut and prepare one episode, then copy it into the folder that goes to the cloud server
    static bool CloudPrep(Ep e, string dir, string cloudDir)
    {
        string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
        string work = System.IO.Path.Combine(dir, "_work " + bn);
        string sigFile = System.IO.Path.Combine(work, "cut.txt");
        string sig = "v4|" + F(e.OpS) + "|" + F(e.OpE) + "|" + F(e.EdS);
        if (Directory.Exists(work) && (!File.Exists(sigFile) || File.ReadAllText(sigFile) != sig)) Directory.Delete(work, true);
        Directory.CreateDirectory(work);
        File.WriteAllText(sigFile, sig);
        string temp = System.IO.Path.Combine(work, "prep720.mp4");
        string up = System.IO.Path.Combine(cloudDir, bn + ".mp4");
        e.Status = "prep"; e.P = 0;
        if (!(File.Exists(temp) && Math.Abs(DurationOf(temp) - Expected(e)) <= 3))
        {
            S.Add("[" + e.Name + "]  OP " + (e.OpS >= 0 ? T(e.OpS) + "-" + T(e.OpE) : (e.OpKept ? "kept" : "none")) + "  ED " + (e.EdS >= 0 ? T(e.EdS) + "-end" : "none"));
            if (File.Exists(up)) File.Delete(up);
            bool ok = Prep(e, temp, prepGpu);
            if (S.StopReq) return false;
            if (!ok && prepGpu) { S.Add("GPU not available for preparing - using CPU"); prepGpu = false; ok = Prep(e, temp, false); }
            if (S.StopReq) return false;
            if (!ok) { S.Add("Failed while cutting/preparing."); return false; }
        }
        if (!File.Exists(up) || new FileInfo(up).Length != new FileInfo(temp).Length) File.Copy(temp, up, true);
        return true;
    }

    static bool DoEpisode(Ep e, string dir, string outF, List<Ep> eps, ref long framesDoneRun, Stopwatch runClock)
    {
        string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
        string work = System.IO.Path.Combine(dir, "_work " + bn);
        string sigFile = System.IO.Path.Combine(work, "cut.txt");
        string sig = "v4|" + F(e.OpS) + "|" + F(e.OpE) + "|" + F(e.EdS);
        if (Directory.Exists(work) && (!File.Exists(sigFile) || File.ReadAllText(sigFile) != sig)) Directory.Delete(work, true);
        Directory.CreateDirectory(work);
        File.WriteAllText(sigFile, sig);
        string temp = System.IO.Path.Combine(work, "prep720.mp4");
        string cdir = System.IO.Path.Combine(work, "parts-in");
        string udir = System.IO.Path.Combine(work, "parts-out");

        // step 1: cut + 720p
        e.Status = "prep"; e.P = 0;
        if (!(File.Exists(temp) && Math.Abs(DurationOf(temp) - Expected(e)) <= 3))
        {
            if (Directory.Exists(cdir)) Directory.Delete(cdir, true);
            if (Directory.Exists(udir)) Directory.Delete(udir, true);
            bool ok = Prep(e, temp, prepGpu);
            if (S.StopReq) return false;
            if (!ok && prepGpu) { S.Add("GPU not available for preparing - using CPU"); prepGpu = false; ok = Prep(e, temp, false); }
            if (S.StopReq) return false;
            if (!ok) { S.Add("Failed while cutting/preparing."); return false; }
        }

        // split into 1-minute parts. Each part gets PAD extra frames at the end, because
        // Video2X drops the last frame(s) of every file; after upscaling we keep exactly n frames.
        e.Status = "split";
        string splitDone = System.IO.Path.Combine(cdir, "split-done.txt");
        long totalIn = Frames(temp);
        if (totalIn <= 0) { S.Add("Could not read the prepared episode."); return false; }
        double fps = FpsOf(temp);
        double t0 = FirstPts(temp);
        int C = (int)Math.Round(60 * fps);
        int nParts = (int)((totalIn + C - 1) / C);
        long[] need = new long[nParts];
        string[] parts = new string[nParts];
        for (int k = 0; k < nParts; k++)
        {
            need[k] = Math.Min(C, totalIn - (long)k * C);
            parts[k] = System.IO.Path.Combine(cdir, "p" + k.ToString("0000", IC) + ".mp4");
        }
        if (!File.Exists(splitDone))
        {
            if (Directory.Exists(cdir)) Directory.Delete(cdir, true);
            if (Directory.Exists(udir)) Directory.Delete(udir, true);
            Directory.CreateDirectory(cdir);
            for (int k = 0; k < nParts; k++)
            {
                if (S.StopReq) return false;
                e.P = 0.02 * k / nParts; e.PartsTotal = nParts; e.PartsDone = k;
                long start = (long)k * C;
                // the padding is made of the next part's real frames; only the last part repeats its last frame
                bool last = k == nParts - 1;
                double ts = t0 + (start - 0.5) / fps, te = t0 + (start + need[k] + (last ? 0 : PAD) - 0.5) / fps;
                double seek = Math.Max(0, ts - 5);
                string vf = "select='gte(t," + F(ts) + ")*lt(t," + F(te) + ")'" +
                            (last ? ",tpad=stop=" + PAD + ":stop_mode=clone" : "") + ",setpts=N/FRAME_RATE/TB";
                string baseArgs = "-nostdin -hide_banner -v error -y " + (seek > 0 ? "-ss " + F(seek) + " " : "") + "-t " + F(te - seek + 1.0) +
                    " -copyts -i " + Q(temp) + " -map 0:v:0 -an -vf \"" + vf + "\" -frames:v " + (need[k] + PAD) + " ";
                bool ok = false;
                if (prepGpu)
                {
                    Run(FF, baseArgs + "-c:v h264_nvenc -preset p4 -rc constqp -qp 14 -bf 0 -pix_fmt yuv420p " + Q(parts[k]));
                    ok = PartOk(Frames(parts[k]), need[k], last);
                }
                if (!ok && !S.StopReq)
                {
                    Run(FF, baseArgs + "-c:v libx264 -crf 10 -preset veryfast -bf 0 -pix_fmt yuv420p " + Q(parts[k]));
                    ok = PartOk(Frames(parts[k]), need[k], last);
                }
                if (S.StopReq) return false;
                if (!ok) { S.Add("Could not make part " + (k + 1) + " (" + Frames(parts[k]) + " frames, wanted " + (need[k] + PAD) + ")."); return false; }
            }
            File.WriteAllText(splitDone, "ok");
        }
        long[] pf = need;
        Directory.CreateDirectory(udir);
        foreach (string f in Directory.GetFiles(udir, "working-*.mp4")) File.Delete(f);

        // step 2: upscale parts, N at a time
        e.Status = "upscale"; e.PartsTotal = parts.Length; e.PartsDone = 0;
        string encFile = System.IO.Path.Combine(work, "encoder.txt");
        string mode = File.Exists(encFile) ? File.ReadAllText(encFile).Trim() : "gpu";
        List<int> queue = new List<int>();
        long epDone = 0;
        for (int k = 0; k < parts.Length; k++)
        {
            if (File.Exists(System.IO.Path.Combine(udir, System.IO.Path.GetFileName(parts[k])))) epDone += pf[k];
            else queue.Add(k);
        }
        e.PartsDone = parts.Length - queue.Count;
        e.P = 0.98 * epDone / totalIn;
        if (queue.Count < parts.Length) S.Add("Resuming: " + e.PartsDone + " of " + parts.Length + " parts already done.");
        int workers = S.Workers;
        int[] fails = new int[parts.Length];
        List<Job> running = new List<Job>();
        while (queue.Count > 0 || running.Count > 0)
        {
            if (S.StopReq) { KillAll(); return false; }
            while (running.Count < workers && queue.Count > 0)
            {
                int k = queue[0]; queue.RemoveAt(0);
                Job j = new Job();
                j.K = k; j.In = parts[k]; j.Total = pf[k];
                j.Out = System.IO.Path.Combine(udir, System.IO.Path.GetFileName(parts[k]));
                j.Tmp = System.IO.Path.Combine(udir, "working-" + k.ToString("0000", IC) + ".mp4");
                if (File.Exists(j.Tmp)) File.Delete(j.Tmp);
                StartV2X("-i " + Q(j.In) + " -o " + Q(j.Tmp) + " -d " + GPU + " " + PROC + " " + (mode == "cpu" ? ENC_CPU : ENC_GPU), j);
                running.Add(j);
                if (!runClock.IsRunning) runClock.Start();
            }
            Thread.Sleep(1000);
            bool restart = false;
            for (int r = running.Count - 1; r >= 0; r--)
            {
                Job j = running[r];
                if (!j.P.HasExited) continue;
                running.RemoveAt(r); Unreg(j.P);
                if (S.StopReq) continue;
                long fo = File.Exists(j.Tmp) ? Frames(j.Tmp) : -1;
                if (fo >= j.Total - 3 && j.Total > 0 && TrimTo(j.Tmp, j.Out, j.Total))
                {
                    try { File.Delete(j.Tmp); } catch { }
                    epDone += j.Total; framesDoneRun += j.Total; e.PartsDone++;
                    continue;
                }
                if (File.Exists(j.Tmp)) File.Delete(j.Tmp);
                fails[j.K]++;
                S.Add("Part " + (j.K + 1) + " check failed (" + fo + " frames, needed at least " + j.Total + ").");
                if (fails[j.K] == 1)
                {
                    if (workers > 1) { workers = 1; S.Add("Going back to 1 part at a time."); }
                    queue.Insert(0, j.K);
                }
                else if (mode == "gpu")
                {
                    S.Add("Switching to CPU encoder for this episode and redoing its parts.");
                    mode = "cpu"; File.WriteAllText(encFile, "cpu");
                    foreach (Job o in running) { try { o.P.Kill(); o.P.WaitForExit(); } catch { } Unreg(o.P); }
                    running.Clear();
                    foreach (string f in Directory.GetFiles(udir)) File.Delete(f);
                    queue.Clear(); epDone = 0; e.PartsDone = 0;
                    for (int k = 0; k < parts.Length; k++) { queue.Add(k); fails[k] = 0; }
                    restart = true; break;
                }
                else
                {
                    foreach (Job o in running) { try { o.P.Kill(); o.P.WaitForExit(); } catch { } Unreg(o.P); }
                    S.Add("Upscaling failed for this episode.");
                    return false;
                }
            }
            if (restart) continue;
            long live = 0; foreach (Job j in running) live += Math.Min(j.Cur, j.Total);
            e.P = 0.98 * (epDone + live) / totalIn;
            double secs = runClock.Elapsed.TotalSeconds;
            long liveRun = framesDoneRun + live;
            if (secs > 20 && liveRun > 0) UpdateEta(eps, e, totalIn - epDone - live, liveRun / secs);
        }
        if (S.StopReq) return false;

        // assemble
        e.Status = "assemble";
        StringBuilder lb = new StringBuilder();
        foreach (string pIn in parts) lb.Append("file '" + System.IO.Path.GetFileName(pIn) + "'\n");
        string listF = System.IO.Path.Combine(udir, "list.txt");
        File.WriteAllText(listF, lb.ToString(), new UTF8Encoding(false));
        string vid = System.IO.Path.Combine(work, "video-only.mp4");
        string part = System.IO.Path.Combine(dir, bn + ".part.mp4");
        if (File.Exists(vid)) File.Delete(vid);
        if (File.Exists(part)) File.Delete(part);
        Run(FF, "-nostdin -hide_banner -v error -y -f concat -safe 0 -i " + Q(listF) + " -c copy " + Q(vid));
        Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(vid) + " -i " + Q(temp) + " -map 0:v:0 -map 1:a:0 -c copy -movflags +faststart " + Q(part));
        if (S.StopReq) return false;
        if (File.Exists(part) && Frames(part) == totalIn && Math.Abs(DurationOf(part) - DurationOf(temp)) <= 1)
        {
            File.Move(part, outF);
            try { Directory.Delete(work, true); } catch { }
            File.AppendAllText(System.IO.Path.Combine(dir, "cuts.txt"),
                e.Name + "  |  OP " + (e.OpS >= 0 ? T(e.OpS) + "-" + T(e.OpE) : (e.OpKept ? "kept" : "none")) +
                "  |  ED+after " + (e.EdS >= 0 ? T(e.EdS) + "-end" : "none") + Environment.NewLine);
            S.Add("Saved: " + System.IO.Path.GetFileName(outF));
            return true;
        }
        if (File.Exists(part)) File.Delete(part);
        S.Add("Failed while putting the parts together (parts are kept - start again).");
        return false;
    }

    static string EscMeta(string v)
    {
        StringBuilder b = new StringBuilder();
        foreach (char c in v) { if (c == '=' || c == ';' || c == '#' || c == '\\' || c == '\n') b.Append('\\'); b.Append(c); }
        return b.ToString();
    }

    static string JoinName(List<Ep> eps)
    {
        Match a = Regex.Match(System.IO.Path.GetFileNameWithoutExtension(eps[0].Path), @"^(.*?)\s*-\s*(\d+)");
        Match b = Regex.Match(System.IO.Path.GetFileNameWithoutExtension(eps[eps.Count - 1].Path), @"^(.*?)\s*-\s*(\d+)");
        if (a.Success && b.Success && a.Groups[1].Value.Trim().Length > 0)
            return a.Groups[1].Value.Trim() + " - " + a.Groups[2].Value + " to " + b.Groups[2].Value + " - ALL 1440p.mp4";
        // names like "EP 72 FHD": use the first number in the name
        string fa = System.IO.Path.GetFileNameWithoutExtension(eps[0].Path);
        Match na = Regex.Match(fa, @"^(.*?)(\d{1,4})(?!\d)");
        Match nb = Regex.Match(System.IO.Path.GetFileNameWithoutExtension(eps[eps.Count - 1].Path), @"(\d{1,4})(?!\d)");
        if (na.Success && nb.Success)
        {
            string pre = na.Groups[1].Value.Trim().TrimEnd('-', '_', '.').Trim();
            return (pre.Length > 0 ? pre + " " : "") + na.Groups[2].Value + " to " + nb.Groups[1].Value + " - ALL 1440p.mp4";
        }
        return "ALL EPISODES 1440p.mp4";
    }

    static bool JoinFiles(List<string> parts, List<string> titles, string outF, string dir)
    {
        string list = System.IO.Path.Combine(dir, "join-list.txt");
        string meta = System.IO.Path.Combine(dir, "join-chapters.txt");
        StringBuilder mb = new StringBuilder();
        mb.Append(";FFMETADATA1\n");
        long t = 0;
        string[] vs = new string[parts.Count], au = new string[parts.Count];
        Dictionary<string, int> votes = new Dictionary<string, int>();
        for (int i = 0; i < parts.Count; i++)
        {
            string p = parts[i];
            long ms = (long)(DurationOf(p) * 1000);
            mb.Append("[CHAPTER]\nTIMEBASE=1/1000\nSTART=" + t + "\nEND=" + (t + ms) + "\ntitle=" + EscMeta(titles[i]) + "\n");
            t += ms;
            vs[i] = ProbeStr(p, "-select_streams v:0 -show_entries stream=codec_name,width,height,pix_fmt,r_frame_rate -of csv=p=0").Trim();
            au[i] = ProbeStr(p, "-select_streams a:0 -show_entries stream=codec_name,sample_rate,channels -of csv=p=0").Trim();
            string k = vs[i] + "|" + au[i];
            votes[k] = (votes.ContainsKey(k) ? votes[k] : 0) + 1;
        }
        // the format most episodes share; any episode that differs is converted to it first,
        // so the join itself is always a fast, lossless copy
        string major = null; int best = -1;
        foreach (KeyValuePair<string, int> kv in votes) if (kv.Value > best) { best = kv.Value; major = kv.Key; }
        string mv = major.Split('|')[0], ma = major.Split('|')[1];
        string[] v = mv.Split(','), a = ma.Split(',');
        // when picture shapes differ (a series that goes from 4:3 to 16:9), use the largest frame:
        // smaller episodes get black bars at the sides and are never shrunk
        int cw = 0, ch = 0;
        foreach (string s in vs)
        {
            string[] f = s.Split(','); int w, h;
            if (f.Length > 2 && int.TryParse(f[1], out w) && int.TryParse(f[2], out h)) { cw = Math.Max(cw, w); ch = Math.Max(ch, h); }
        }
        if (v.Length > 2 && cw > 0 && ch > 0 && (v[1] != cw.ToString() || v[2] != ch.ToString()))
        {
            S.Add("Episodes come in different picture shapes - the joined video uses " + cw + "x" + ch + ".");
            v[1] = cw.ToString(); v[2] = ch.ToString();
            mv = string.Join(",", v);
            major = mv + "|" + ma;
        }
        List<string> temps = new List<string>();
        StringBuilder sb = new StringBuilder();
        // an episode that had to be converted carries different codec headers; joining through
        // MPEG-TS puts those headers into the stream itself, so every episode decodes correctly.
        // Each episode is converted and then turned into TS right away, so little extra disk is used.
        bool needTs = false;
        for (int i = 0; i < parts.Count; i++) if (vs[i] + "|" + au[i] != major) needTs = true;
        string bsf = v.Length > 0 && v[0] == "h264" ? "h264_mp4toannexb" : "hevc_mp4toannexb";
        if (needTs) S.Add("Preparing the episodes for joining...");
        for (int i = 0; i < parts.Count && !S.StopReq; i++)
        {
            string use = parts[i], tmp = null;
            if (vs[i] + "|" + au[i] != major)
            {
                tmp = System.IO.Path.Combine(dir, "_match " + i + ".mp4");
                temps.Add(tmp);
                S.Add("Matching the format of " + System.IO.Path.GetFileName(parts[i]) + " (" + (i + 1) + " of " + parts.Count + ")...");
                if (!MatchFormat(parts[i], tmp, vs[i], au[i], v, a)) { S.Add("Could not convert " + System.IO.Path.GetFileName(parts[i]) + "."); }
                else use = tmp;
            }
            if (needTs && !S.StopReq)
            {
                string ts = System.IO.Path.Combine(dir, "_join " + i + ".ts");
                temps.Add(ts);
                if (Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(use) +
                            " -map 0:v:0 -map 0:a:0 -c copy -bsf:v " + bsf + " -f mpegts " + Q(ts)) != 0) { S.Add("Could not prepare " + System.IO.Path.GetFileName(parts[i]) + "."); }
                if (tmp != null) { try { File.Delete(tmp); } catch { } }
                use = ts;
            }
            sb.Append("file '" + System.IO.Path.GetFileName(use).Replace("'", "'\\''") + "'\n");
        }
        File.WriteAllText(list, sb.ToString(), new UTF8Encoding(false));
        File.WriteAllText(meta, mb.ToString(), new UTF8Encoding(false));
        string part = System.IO.Path.Combine(dir, System.IO.Path.GetFileNameWithoutExtension(outF) + ".part.mp4");
        if (File.Exists(part)) File.Delete(part);
        int rc = -1;
        if (!S.StopReq)
            rc = Run(FF, "-nostdin -hide_banner -v error -y -f concat -safe 0 -i " + Q(list) + " -i " + Q(meta) +
                         " -map 0:v:0 -map 0:a:0 -map_metadata 1 -map_chapters 1 -c copy" + (v.Length > 0 && v[0] == "hevc" ? " -tag:v hvc1" : "") + " -movflags +faststart " + Q(part));
        try { File.Delete(list); File.Delete(meta); } catch { }
        foreach (string f in temps) { try { File.Delete(f); } catch { } }
        double sum = t / 1000.0;
        if (rc == 0 && File.Exists(part) && Math.Abs(DurationOf(part) - sum) <= 5) { File.Move(part, outF); return true; }
        if (File.Exists(part)) { S.Add("Joined video was " + DurationOf(part).ToString("0.0", CultureInfo.InvariantCulture) + " s, expected " + sum.ToString("0.0", CultureInfo.InvariantCulture) + " s."); File.Delete(part); }
        return false;
    }

    // re-encode one episode to the codec, size, frame rate and audio format of the others
    static bool MatchFormat(string src, string dst, string srcV, string srcA, string[] v, string[] a)
    {
        string mv = string.Join(",", v), ma = string.Join(",", a);
        string vcodec = v.Length > 0 ? v[0] : "hevc", W = v.Length > 2 ? v[1] : "1920", H = v.Length > 2 ? v[2] : "1440";
        string pf = v.Length > 3 ? v[3] : "yuv420p", fps = v.Length > 4 ? v[4] : "24000/1001";
        string vf = "-vf \"scale=" + W + ":" + H + ":force_original_aspect_ratio=decrease,pad=" + W + ":" + H + ":(ow-iw)/2:(oh-ih)/2,setsar=1\" -r " + fps + " -pix_fmt " + pf + " ";
        string audio = (srcA == ma) ? "-c:a copy " :
            "-c:a aac -b:a 192k" + (a.Length > 1 && a[1].Length > 0 ? " -ar " + a[1] : "") + (a.Length > 2 && a[2].Length > 0 ? " -ac " + a[2] : "") + " ";
        string head = "-nostdin -hide_banner -v error -y -i " + Q(src) + " -map 0:v:0 -map 0:a:0 -map_metadata -1 -map_chapters -1 ";
        double want = DurationOf(src);
        List<string> tries = new List<string>();
        if (srcV == mv) tries.Add("-c:v copy ");
        if (vcodec == "hevc")
        {
            tries.Add(vf + "-c:v hevc_nvenc -preset p5 -tune hq -rc vbr -cq 19 -b:v 0 -bf 0 -tag:v hvc1 ");
            tries.Add(vf + "-c:v libx265 -crf 18 -preset fast -tag:v hvc1 ");
        }
        else
        {
            tries.Add(vf + "-c:v h264_nvenc -preset p5 -tune hq -rc vbr -cq 17 -b:v 0 -bf 0 ");
            tries.Add(vf + "-c:v libx264 -crf 17 -preset fast ");
        }
        foreach (string vt in tries)
        {
            if (S.StopReq) return false;
            if (File.Exists(dst)) File.Delete(dst);
            int rc = Run(FF, head + vt + audio + "-movflags +faststart " + Q(dst));
            if (rc == 0 && File.Exists(dst) && Math.Abs(DurationOf(dst) - want) <= 1) return true;
        }
        if (File.Exists(dst)) File.Delete(dst);
        return false;
    }
}


public static class Server
{
    static byte[] Page;
    static CultureInfo IC = CultureInfo.InvariantCulture;

    public static int Main(string[] args)
    {
        try { Console.OutputEncoding = Encoding.UTF8; } catch { }
        if (args.Length < 4) { Console.WriteLine("usage: EpisodeStudio <ffmpeg> <ffprobe> <video2x> <gpu> [folder]"); return 2; }
        Engine.FF = args[0]; Engine.FP = args[1]; Engine.V2X = args[2]; Engine.GPU = args[3];
        Page = Convert.FromBase64String(PageData.B64);

        string folder = args.Length > 4 ? args[4].Trim().Trim('"') : "";
        if (folder.Length > 0 && File.Exists(folder)) folder = Path.GetDirectoryName(folder);
        if (folder.Length > 0 && Directory.Exists(folder)) Engine.Scan(folder);

        TcpListener l = null; int port = 0;
        for (int p = 47811; p < 47851; p++)
        {
            try { l = new TcpListener(IPAddress.Loopback, p); l.Start(); port = p; break; }
            catch { l = null; }
        }
        if (l == null) { Console.WriteLine("  [!] Could not open a local port."); return 1; }
        string url = "http://127.0.0.1:" + port + "/";
        Console.WriteLine();
        Console.WriteLine("  The tool is open in your browser:  " + url);
        Console.WriteLine("  Keep this window open (you can minimize it). Closing it stops the tool.");
        Console.WriteLine();
        if (Environment.GetEnvironmentVariable("EPISODE_STUDIO_NO_BROWSER") == null)
        {
            try { ProcessStartInfo psi = new ProcessStartInfo(url); psi.UseShellExecute = true; Process.Start(psi); }
            catch { Console.WriteLine("  Open this address in your browser: " + url); }
        }
        if (Environment.GetEnvironmentVariable("EPISODE_STUDIO_AUTOSTART") == "1" && Directory.Exists(S.Folder))
        {
            Console.WriteLine("  Auto-start: working on " + S.Folder);
            Engine.Start(true, true, true, 2, "", false);
        }
        while (true)
        {
            TcpClient c = l.AcceptTcpClient();
            ThreadPool.QueueUserWorkItem(Handle, c);
        }
    }

    static void Handle(object o)
    {
        TcpClient c = (TcpClient)o;
        try
        {
            c.ReceiveTimeout = 5000;
            NetworkStream ns = c.GetStream();
            MemoryStream head = new MemoryStream();
            int b, state = 0;
            while (head.Length < 65536 && (b = ns.ReadByte()) >= 0)
            {
                head.WriteByte((byte)b);
                state = (b == '\r' || b == '\n') ? state + 1 : 0;
                if (state == 4) break;
            }
            string h = Encoding.ASCII.GetString(head.ToArray());
            string[] lines = h.Split(new string[] { "\r\n" }, StringSplitOptions.None);
            string[] first = lines[0].Split(' ');
            if (first.Length < 2) return;
            string method = first[0], path = first[1];
            int len = 0;
            foreach (string ln in lines)
                if (ln.StartsWith("Content-Length:", StringComparison.OrdinalIgnoreCase)) int.TryParse(ln.Substring(15).Trim(), out len);
            byte[] body = new byte[Math.Max(0, Math.Min(len, 65536))];
            int got = 0;
            while (got < body.Length) { int r = ns.Read(body, got, body.Length - got); if (r <= 0) break; got += r; }
            string bodyS = Encoding.UTF8.GetString(body, 0, got);

            if (method == "GET" && (path == "/" || path.StartsWith("/?"))) { Send(ns, "text/html; charset=utf-8", Page); return; }
            if (path == "/api/state") { SendJson(ns); return; }
            if (method == "POST" && path == "/api/pick")
            {
                if (!S.Running)
                {
                    string f = Picker.Pick(S.Folder);
                    if (f != null && Directory.Exists(f)) Engine.Scan(f);
                }
                SendJson(ns); return;
            }
            if (method == "POST" && path == "/api/start")
            {
                Dictionary<string, string> q = Form(bodyS);
                if (!S.Running && Directory.Exists(S.Folder))
                    Engine.Start(Get(q, "cutop", "1") == "1", Get(q, "cuted", "1") == "1", Get(q, "join", "1") == "1",
                                 int.Parse(Get(q, "workers", "2"), IC), Get(q, "keepop", ""), Get(q, "cloud", "0") == "1");
                Thread.Sleep(300);
                SendJson(ns); return;
            }
            if (method == "POST" && path == "/api/stop") { Engine.RequestStop(); Thread.Sleep(500); SendJson(ns); return; }
            if (method == "POST" && path == "/api/open")
            {
                string cd = System.IO.Path.Combine(S.Folder, Engine.CLOUDNAME);
                string d = (S.Cloud && Directory.Exists(cd)) ? cd : File.Exists(S.Joined) ? System.IO.Path.GetDirectoryName(S.Joined) : (Directory.Exists(S.OutDir) ? S.OutDir : S.Folder);
                if (Directory.Exists(d)) { try { Process.Start("explorer.exe", "\"" + d + "\""); } catch { } }
                SendJson(ns); return;
            }
            if (method == "POST" && path == "/api/play")
            {
                if (File.Exists(S.Joined)) { try { ProcessStartInfo psi = new ProcessStartInfo(S.Joined); psi.UseShellExecute = true; Process.Start(psi); } catch { } }
                SendJson(ns); return;
            }
            byte[] nf = Encoding.UTF8.GetBytes("not found");
            string hdr = "HTTP/1.1 404 Not Found\r\nContent-Length: " + nf.Length + "\r\nConnection: close\r\n\r\n";
            byte[] hb = Encoding.ASCII.GetBytes(hdr); ns.Write(hb, 0, hb.Length); ns.Write(nf, 0, nf.Length);
        }
        catch { }
        finally { try { c.Close(); } catch { } }
    }

    static string Get(Dictionary<string, string> q, string k, string d) { string v; return q.TryGetValue(k, out v) ? v : d; }
    static Dictionary<string, string> Form(string s)
    {
        Dictionary<string, string> d = new Dictionary<string, string>();
        foreach (string kv in s.Split('&'))
        {
            int i = kv.IndexOf('='); if (i <= 0) continue;
            d[Uri.UnescapeDataString(kv.Substring(0, i))] = Uri.UnescapeDataString(kv.Substring(i + 1));
        }
        return d;
    }

    static void Send(NetworkStream ns, string type, byte[] data)
    {
        string hdr = "HTTP/1.1 200 OK\r\nContent-Type: " + type + "\r\nContent-Length: " + data.Length +
                     "\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
        byte[] hb = Encoding.ASCII.GetBytes(hdr);
        ns.Write(hb, 0, hb.Length); ns.Write(data, 0, data.Length);
    }

    static void SendJson(NetworkStream ns) { Send(ns, "application/json; charset=utf-8", Encoding.UTF8.GetBytes(StateJson())); }

    static string J(string s)
    {
        if (s == null) return "\"\"";
        StringBuilder b = new StringBuilder("\"");
        foreach (char c in s)
        {
            if (c == '"') b.Append("\\\"");
            else if (c == '\\') b.Append("\\\\");
            else if (c < 0x20) b.Append("\\u" + ((int)c).ToString("x4"));
            else b.Append(c);
        }
        return b.Append('"').ToString();
    }
    static string N(double v) { return (double.IsNaN(v) || double.IsInfinity(v)) ? "0" : v.ToString("0.###", IC); }

    static string StateJson()
    {
        StringBuilder sb = new StringBuilder();
        lock (S.L)
        {
            sb.Append("{\"phase\":").Append(J(S.Phase));
            sb.Append(",\"msg\":").Append(J(S.Msg));
            sb.Append(",\"running\":").Append(S.Running ? "true" : "false");
            sb.Append(",\"folder\":").Append(J(S.Folder));
            sb.Append(",\"joined\":").Append(J(File.Exists(S.Joined) ? Path.GetFileName(S.Joined) : ""));
            sb.Append(",\"fps\":").Append(N(S.Fps));
            sb.Append(",\"eta\":").Append(N(S.Eta));
            sb.Append(",\"guess\":").Append(Engine.EtaGuess ? "true" : "false");
            sb.Append(",\"elapsed\":").Append(N(S.Running ? Engine.Clock.Elapsed.TotalSeconds : 0));
            sb.Append(",\"opts\":{\"cutop\":").Append(S.CutOp ? "true" : "false")
              .Append(",\"cuted\":").Append(S.CutEd ? "true" : "false")
              .Append(",\"join\":").Append(S.Join ? "true" : "false")
              .Append(",\"workers\":").Append(S.Workers)
              .Append(",\"keepop\":").Append(J(S.KeepOp))
              .Append(",\"cloud\":").Append(S.Cloud ? "true" : "false").Append("}");
            sb.Append(",\"eps\":[");
            for (int i = 0; i < S.Eps.Count; i++)
            {
                Ep e = S.Eps[i];
                if (i > 0) sb.Append(',');
                sb.Append("{\"name\":").Append(J(e.Name))
                  .Append(",\"status\":").Append(J(e.Status))
                  .Append(",\"p\":").Append(N(e.P))
                  .Append(",\"dur\":").Append(N(e.Dur))
                  .Append(",\"pd\":").Append(e.PartsDone).Append(",\"pt\":").Append(e.PartsTotal)
                  .Append(",\"analyzed\":").Append(e.Analyzed ? "true" : "false")
                  .Append(",\"op\":").Append(e.OpS >= 0 ? "[" + N(e.OpS) + "," + N(e.OpE) + "]" : "null")
                  .Append(",\"ed\":").Append(e.EdS >= 0 ? N(e.EdS) : "null")
                  .Append(",\"kept\":").Append(e.OpKept ? "true" : "false")
                  .Append('}');
            }
            sb.Append("],\"log\":[");
            int start = Math.Max(0, S.Log.Count - 80);
            for (int i = start; i < S.Log.Count; i++) { if (i > start) sb.Append(','); sb.Append(J(S.Log[i])); }
            sb.Append("]}");
        }
        return sb.ToString();
    }
}


public static class Picker
{
    // Native "choose folder" window, shown on top of the browser.
    public static string Pick(string start)
    {
        string result = null;
        Thread t = new Thread(delegate ()
        {
            try
            {
                using (Form owner = new Form())
                {
                    owner.TopMost = true; owner.ShowInTaskbar = false;
                    owner.StartPosition = FormStartPosition.Manual;
                    owner.Location = new System.Drawing.Point(-3000, -3000);
                    owner.Size = new System.Drawing.Size(1, 1);
                    owner.Show(); owner.Activate();
                    using (FolderBrowserDialog d = new FolderBrowserDialog())
                    {
                        d.Description = "Choose the episodes folder";
                        d.ShowNewFolderButton = false;
                        if (!string.IsNullOrEmpty(start) && Directory.Exists(start)) d.SelectedPath = start;
                        if (d.ShowDialog(owner) == DialogResult.OK) result = d.SelectedPath;
                    }
                    owner.Close();
                }
            }
            catch { }
        });
        t.SetApartmentState(ApartmentState.STA);
        t.Start(); t.Join();
        return result;
    }
}


public static class NFp
{
    public const int SR = 8000;
    public const int N = 2048;
    public const int HOP = 256;
    public const double FrameSec = 256.0 / 8000.0;

    public static short[] ReadPcm(string path)
    {
        byte[] b = File.ReadAllBytes(path);
        short[] s = new short[b.Length / 2];
        Buffer.BlockCopy(b, 0, s, 0, s.Length * 2);
        return s;
    }

    static void Fft(double[] re, double[] im)
    {
        int n = re.Length;
        for (int i = 1, j = 0; i < n; i++)
        {
            int bit = n >> 1;
            for (; (j & bit) != 0; bit >>= 1) j ^= bit;
            j ^= bit;
            if (i < j)
            {
                double t = re[i]; re[i] = re[j]; re[j] = t;
                t = im[i]; im[i] = im[j]; im[j] = t;
            }
        }
        for (int len = 2; len <= n; len <<= 1)
        {
            double ang = -2 * Math.PI / len;
            double wr = Math.Cos(ang), wi = Math.Sin(ang);
            for (int i = 0; i < n; i += len)
            {
                double cr = 1, ci = 0;
                for (int k = 0; k < len / 2; k++)
                {
                    int a = i + k, c = i + k + len / 2;
                    double xr = re[c] * cr - im[c] * ci;
                    double xi = re[c] * ci + im[c] * cr;
                    re[c] = re[a] - xr; im[c] = im[a] - xi;
                    re[a] += xr; im[a] += xi;
                    double t = cr * wr - ci * wi;
                    ci = cr * wi + ci * wr; cr = t;
                }
            }
        }
    }

    // 32-bit Haitsma-Kalker style fingerprint, one per HOP
    public static uint[] Fingerprint(short[] pcm)
    {
        int frames = pcm.Length < N ? 0 : (pcm.Length - N) / HOP + 1;
        uint[] fp = new uint[frames];
        if (frames == 0) return fp;
        double[] win = new double[N];
        for (int i = 0; i < N; i++) win[i] = 0.5 - 0.5 * Math.Cos(2 * Math.PI * i / (N - 1));
        int[] edge = new int[34];
        for (int b = 0; b < 34; b++)
        {
            double f = 300.0 * Math.Pow(2000.0 / 300.0, b / 33.0);
            edge[b] = (int)Math.Round(f * N / SR);
        }
        double[] re = new double[N], im = new double[N];
        double[] prev = new double[33], cur = new double[33];
        for (int t = 0; t < frames; t++)
        {
            int off = t * HOP;
            for (int i = 0; i < N; i++) { re[i] = pcm[off + i] * win[i]; im[i] = 0; }
            Fft(re, im);
            for (int b = 0; b < 33; b++)
            {
                double e = 1e-9;
                for (int k = edge[b]; k < edge[b + 1]; k++) e += re[k] * re[k] + im[k] * im[k];
                cur[b] = e;
            }
            uint v = 0;
            if (t > 0)
            {
                for (int b = 0; b < 32; b++)
                {
                    double d = (cur[b] - cur[b + 1]) - (prev[b] - prev[b + 1]);
                    if (d > 0) v |= (1u << b);
                }
            }
            fp[t] = v;
            double[] tmp = prev; prev = cur; cur = tmp;
        }
        return fp;
    }

    static int Pop(uint x)
    {
        x = x - ((x >> 1) & 0x55555555u);
        x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
        return (int)((((x + (x >> 4)) & 0x0F0F0F0Fu) * 0x01010101u) >> 24);
    }

    // Find the longest shared audio segment between a and b.
    // Returns { aStartFrame, aEndFrame, bStartFrame, bEndFrame } or null.
    public static int[] Match(uint[] a, uint[] b, double minSec)
    {
        int na = a.Length, nb = b.Length;
        if (na < 100 || nb < 100) return null;
        int step = 4;
        int minOff = -(na - 1), maxOff = nb - 1;
        int[] score = new int[maxOff - minOff + 1];
        for (int off = minOff; off <= maxOff; off++)
        {
            int i0 = Math.Max(0, -off), i1 = Math.Min(na, nb - off);
            int s = 0;
            for (int i = i0; i < i1; i += step)
                if (Pop(a[i] ^ b[i + off]) <= 8) s++;
            score[off - minOff] = s;
        }
        // top candidate offsets (non-adjacent)
        List<int> cands = new List<int>();
        for (int r = 0; r < 5; r++)
        {
            int best = -1, bestS = 0;
            for (int k = 0; k < score.Length; k++)
            {
                if (score[k] <= bestS) continue;
                bool near = false;
                foreach (int c in cands) if (Math.Abs(c - k) < 40) { near = true; break; }
                if (!near) { bestS = score[k]; best = k; }
            }
            if (best < 0 || bestS < 20) break;
            cands.Add(best);
        }
        int W = 63; // ~2 s smoothing
        int[] result = null; int bestLen = 0;
        foreach (int k in cands)
        {
            int off = k + minOff;
            int i0 = Math.Max(0, -off), i1 = Math.Min(na, nb - off);
            int len = i1 - i0;
            if (len <= W) continue;
            double[] ber = new double[len];
            for (int i = 0; i < len; i++) ber[i] = Pop(a[i0 + i] ^ b[i0 + i + off]) / 32.0;
            double[] sm = new double[len];
            int h = W / 2;
            // centered moving average
            double[] cs = new double[len + 1];
            for (int i = 0; i < len; i++) cs[i + 1] = cs[i] + ber[i];
            for (int i = 0; i < len; i++)
            {
                int lo = Math.Max(0, i - h), hi = Math.Min(len, i + h + 1);
                sm[i] = (cs[hi] - cs[lo]) / (hi - lo);
            }
            int runS = -1, bs = -1, be = -1;
            for (int i = 0; i <= len; i++)
            {
                bool good = i < len && sm[i] < 0.33;
                if (good && runS < 0) runS = i;
                if (!good && runS >= 0)
                {
                    if (i - runS > be - bs) { bs = runS; be = i; }
                    runS = -1;
                }
            }
            if (bs < 0) continue;
            // trim smoothing spill: tighten edges using raw ber
            while (bs < be && ber[bs] > 0.30) bs++;
            while (be > bs && ber[be - 1] > 0.30) be--;
            int L = be - bs;
            if (L > bestLen)
            {
                bestLen = L;
                result = new int[] { i0 + bs, i0 + be, i0 + bs + off, i0 + be + off };
            }
        }
        if (result == null) return null;
        if (bestLen * FrameSec < minSec) return null;
        return result;
    }

    // Position (seconds) of the quietest 50 ms inside [centerSec-radius, centerSec+radius]
    public static double Quietest(short[] pcm, double centerSec, double radius)
    {
        int w = SR / 20;
        int lo = (int)((centerSec - radius) * SR), hi = (int)((centerSec + radius) * SR);
        if (lo < 0) lo = 0;
        if (hi > pcm.Length - w) hi = pcm.Length - w;
        if (hi <= lo) return centerSec;
        double best = double.MaxValue; int bestPos = (int)(centerSec * SR);
        for (int p = lo; p <= hi; p += w / 4)
        {
            double e = 0;
            for (int i = 0; i < w; i++) { double v = pcm[p + i]; e += v * v; }
            // tiny bias toward the detected point so equal-silence prefers it
            e *= 1.0 + 0.02 * Math.Abs(p - centerSec * SR) / (radius * SR);
            if (e < best) { best = e; bestPos = p + w / 2; }
        }
        return (double)bestPos / SR;
    }
}

public static class PageData
{
    public const string B64 =
        "PCFET0NUWVBFIGh0bWw+CjxodG1sIGxhbmc9ImVuIj4KPGhlYWQ+CjxtZXRhIGNoYXJzZXQ9InV0Zi04Ij4KPG1ldGEgbmFtZT0idmlld3BvcnQiIGNvbnRl" +
        "bnQ9IndpZHRoPWRldmljZS13aWR0aCwgaW5pdGlhbC1zY2FsZT0xIj4KPHRpdGxlPkVwaXNvZGUgU3R1ZGlvPC90aXRsZT4KPGxpbmsgcmVsPSJwcmVjb25u" +
        "ZWN0IiBocmVmPSJodHRwczovL2ZvbnRzLmdvb2dsZWFwaXMuY29tIj4KPGxpbmsgcmVsPSJwcmVjb25uZWN0IiBocmVmPSJodHRwczovL2ZvbnRzLmdzdGF0" +
        "aWMuY29tIiBjcm9zc29yaWdpbj4KPGxpbmsgaHJlZj0iaHR0cHM6Ly9mb250cy5nb29nbGVhcGlzLmNvbS9jc3MyP2ZhbWlseT1OdW5pdG86d2dodEA0MDA7" +
        "NjAwOzcwMDs4MDAmZGlzcGxheT1zd2FwIiByZWw9InN0eWxlc2hlZXQiPgo8c3R5bGU+CiAgOnJvb3R7CiAgICAtLWJnOiMxRDIwMzA7CiAgICAtLWNhcmQ6" +
        "IzI1MjkzODsKICAgIC0tY2FyZDI6IzJCMzA0MjsKICAgIC0tbGluZTojMzYzQjUwOwogICAgLS10ZXh0OiNFNEUyRUM7CiAgICAtLWRpbTojOUI5REIyOwog" +
        "ICAgLS10cmFjazojMzUzQTRGOwogICAgLS1hY2NlbnQ6IzlEQjdFODsKICAgIC0tYWNjZW50LWluazojMUQyMDMwOwogICAgLS1jdXQ6I0M5OEI5ODsKICAg" +
        "IC0tb2s6IzkzQzVBNDsKICAgIC0td2FybjojRDlBMDdDOwogICAgLS1yOjE0cHg7CiAgfQogICp7Ym94LXNpemluZzpib3JkZXItYm94fQogIFtoaWRkZW5d" +
        "e2Rpc3BsYXk6bm9uZSFpbXBvcnRhbnR9CiAgaHRtbHtiYWNrZ3JvdW5kOnZhcigtLWJnKX0KICBib2R5e21hcmdpbjowO2NvbG9yOnZhcigtLXRleHQpO2Zv" +
        "bnQtZmFtaWx5OiJOdW5pdG8iLCJTZWdvZSBVSSIsc3lzdGVtLXVpLHNhbnMtc2VyaWY7Zm9udC1zaXplOjE1cHg7bGluZS1oZWlnaHQ6MS42OwogICAgICAg" +
        "Zm9udC12YXJpYW50LW51bWVyaWM6dGFidWxhci1udW1zOy13ZWJraXQtZm9udC1zbW9vdGhpbmc6YW50aWFsaWFzZWQ7bWluLWhlaWdodDoxMDB2aDsKICAg" +
        "ICAgIGJhY2tncm91bmQ6cmFkaWFsLWdyYWRpZW50KHJnYmEoMjU1LDI1NSwyNTUsLjAzNSkgMXB4LCB0cmFuc3BhcmVudCAxLjVweCkgMCAwLzE2cHggMTZw" +
        "eCwgdmFyKC0tYmcpO2JhY2tncm91bmQtYXR0YWNobWVudDpmaXhlZH0KICBib2R5OjpiZWZvcmV7Y29udGVudDoiIjtwb3NpdGlvbjpmaXhlZDtyaWdodDo4" +
        "MHB4O3RvcDo1MnB4O3dpZHRoOjkycHg7aGVpZ2h0OjkycHg7Ym9yZGVyLXJhZGl1czo1MCU7cG9pbnRlci1ldmVudHM6bm9uZTsKICAgICAgIGJveC1zaGFk" +
        "b3c6MThweCAxMnB4IDAgMCByZ2JhKDIzNiwyMjYsMjA2LC41NSksIDE4cHggMTJweCA1MHB4IDZweCByZ2JhKDIzNiwyMjYsMjA2LC4wOCl9CiAgLndyYXB7" +
        "bWF4LXdpZHRoOjgwMHB4O21hcmdpbjowIGF1dG87cGFkZGluZzo0OHB4IDIycHggOTBweH0KICBidXR0b257Zm9udDppbmhlcml0O2N1cnNvcjpwb2ludGVy" +
        "O2JvcmRlcjowO2NvbG9yOmluaGVyaXQ7YmFja2dyb3VuZDpub25lO2JvcmRlci1yYWRpdXM6MTBweH0KICBidXR0b246Zm9jdXMtdmlzaWJsZSwudG9nIGlu" +
        "cHV0OmZvY3VzLXZpc2libGUrc3BhbixzdW1tYXJ5OmZvY3VzLXZpc2libGV7b3V0bGluZToycHggc29saWQgdmFyKC0tYWNjZW50KTtvdXRsaW5lLW9mZnNl" +
        "dDozcHh9CiAgYnV0dG9uOmRpc2FibGVke2N1cnNvcjpub3QtYWxsb3dlZDtvcGFjaXR5Oi40NX0KCiAgaGVhZGVye21hcmdpbi1ib3R0b206MjhweH0KICBo" +
        "MXtmb250LXNpemU6NDBweDtsaW5lLWhlaWdodDoxLjE7Zm9udC13ZWlnaHQ6ODAwO21hcmdpbjowO2xldHRlci1zcGFjaW5nOi0uMDFlbX0KICAuc3Vie2Nv" +
        "bG9yOnZhcigtLWRpbSk7bWFyZ2luOjEwcHggMCAwO21heC13aWR0aDo1NmNofQoKICAuY2FyZHtiYWNrZ3JvdW5kOnZhcigtLWNhcmQpO2JvcmRlcjoxcHgg" +
        "c29saWQgdmFyKC0tbGluZSk7Ym9yZGVyLXJhZGl1czp2YXIoLS1yKX0KCiAgLyogc2V0dGluZ3MgKi8KICAuc2V0dXB7cGFkZGluZzoxOHB4IDIycHggMjBw" +
        "eH0KICAuZm9sZGVye2Rpc3BsYXk6ZmxleDtnYXA6MTRweDthbGlnbi1pdGVtczpjZW50ZXI7anVzdGlmeS1jb250ZW50OnNwYWNlLWJldHdlZW47ZmxleC13" +
        "cmFwOndyYXB9CiAgLmZvbGRlcj5kaXZ7ZmxleDoxO21pbi13aWR0aDoyMDBweH0KICAubGFie2ZvbnQtc2l6ZToxMi41cHg7Y29sb3I6dmFyKC0tZGltKTtk" +
        "aXNwbGF5OmJsb2NrfQogIC5wYXRoe2ZvbnQtd2VpZ2h0OjcwMDt3b3JkLWJyZWFrOmJyZWFrLWFsbH0KICAucGF0aC5lbXB0eXtjb2xvcjp2YXIoLS1kaW0p" +
        "O2ZvbnQtd2VpZ2h0OjQwMH0KICAuYnRuLWxpbmV7Ym9yZGVyOjEuNXB4IHNvbGlkIHZhcigtLWxpbmUpO3BhZGRpbmc6OHB4IDE2cHg7Zm9udC13ZWlnaHQ6" +
        "NzAwO3RyYW5zaXRpb246YmFja2dyb3VuZCAuMTVzLGJvcmRlci1jb2xvciAuMTVzfQogIC5idG4tbGluZTpob3Zlcjpub3QoOmRpc2FibGVkKXtiYWNrZ3Jv" +
        "dW5kOnZhcigtLWNhcmQyKTtib3JkZXItY29sb3I6dmFyKC0tZGltKX0KICAub3B0c3tkaXNwbGF5OmZsZXg7ZmxleC13cmFwOndyYXA7Z2FwOjEycHggMjZw" +
        "eDttYXJnaW4tdG9wOjE2cHg7cGFkZGluZy10b3A6MTZweDtib3JkZXItdG9wOjFweCBzb2xpZCB2YXIoLS1saW5lKX0KICAudG9ne2Rpc3BsYXk6ZmxleDth" +
        "bGlnbi1pdGVtczpjZW50ZXI7Z2FwOjEwcHg7Y3Vyc29yOnBvaW50ZXI7dXNlci1zZWxlY3Q6bm9uZX0KICAudG9nIGlucHV0e3Bvc2l0aW9uOmFic29sdXRl" +
        "O29wYWNpdHk6MDt3aWR0aDoxcHg7aGVpZ2h0OjFweH0KICAudG9nIHNwYW4uYm94e3dpZHRoOjM4cHg7aGVpZ2h0OjIycHg7Ym9yZGVyLXJhZGl1czoyMnB4" +
        "O2JhY2tncm91bmQ6dmFyKC0tdHJhY2spO3Bvc2l0aW9uOnJlbGF0aXZlO3RyYW5zaXRpb246YmFja2dyb3VuZCAuMTVzfQogIC50b2cgc3Bhbi5ib3g6OmFm" +
        "dGVye2NvbnRlbnQ6IiI7cG9zaXRpb246YWJzb2x1dGU7dG9wOjNweDtsZWZ0OjNweDt3aWR0aDoxNnB4O2hlaWdodDoxNnB4O2JvcmRlci1yYWRpdXM6NTAl" +
        "O2JhY2tncm91bmQ6dmFyKC0tdGV4dCk7dHJhbnNpdGlvbjpsZWZ0IC4xNXN9CiAgLnRvZyBpbnB1dDpjaGVja2VkK3NwYW4uYm94e2JhY2tncm91bmQ6dmFy" +
        "KC0tYWNjZW50KX0KICAudG9nIGlucHV0OmNoZWNrZWQrc3Bhbi5ib3g6OmFmdGVye2xlZnQ6MTlweDtiYWNrZ3JvdW5kOnZhcigtLWFjY2VudC1pbmspfQog" +
        "IC50b2cgaW5wdXQ6ZGlzYWJsZWQrc3Bhbi5ib3h7b3BhY2l0eTouNX0KICAua2VlcHtkaXNwbGF5OmZsZXg7YWxpZ24taXRlbXM6Y2VudGVyO2dhcDoxMHB4" +
        "O2ZsZXgtYmFzaXM6MTAwJTtjb2xvcjp2YXIoLS10ZXh0KX0KICAua2VlcCBpbnB1dHt3aWR0aDoxNTBweDtiYWNrZ3JvdW5kOnZhcigtLWJnKTtib3JkZXI6" +
        "MS41cHggc29saWQgdmFyKC0tbGluZSk7Ym9yZGVyLXJhZGl1czo4cHg7Y29sb3I6dmFyKC0tdGV4dCk7CiAgICAgICAgICAgICAgZm9udDppbmhlcml0O3Bh" +
        "ZGRpbmc6NXB4IDEwcHh9CiAgLmtlZXAgaW5wdXQ6OnBsYWNlaG9sZGVye2NvbG9yOnZhcigtLWRpbSl9CiAgLmtlZXAgaW5wdXQ6Zm9jdXMtdmlzaWJsZXtv" +
        "dXRsaW5lOjJweCBzb2xpZCB2YXIoLS1hY2NlbnQpO291dGxpbmUtb2Zmc2V0OjJweH0KICAua2VlcCBpbnB1dDpkaXNhYmxlZHtvcGFjaXR5Oi40NX0KICAu" +
        "a2VlcD5zcGFue3doaXRlLXNwYWNlOm5vd3JhcH0KICAua2VlcCBzbWFsbHtjb2xvcjp2YXIoLS1kaW0pO2ZvbnQtc2l6ZToxM3B4fQogIC5zcGVlZHtkaXNw" +
        "bGF5OmZsZXg7YWxpZ24taXRlbXM6Y2VudGVyO2dhcDoxMHB4O21hcmdpbi1sZWZ0OmF1dG99CiAgLnNlZ3tkaXNwbGF5OmZsZXg7YmFja2dyb3VuZDp2YXIo" +
        "LS1iZyk7Ym9yZGVyLXJhZGl1czoxMHB4O3BhZGRpbmc6M3B4fQogIC5zZWcgYnV0dG9ue3dpZHRoOjM0cHg7aGVpZ2h0OjI4cHg7Ym9yZGVyLXJhZGl1czo4" +
        "cHg7Zm9udC13ZWlnaHQ6NzAwO2NvbG9yOnZhcigtLWRpbSl9CiAgLnNlZyBidXR0b25bYXJpYS1wcmVzc2VkPSJ0cnVlIl17YmFja2dyb3VuZDp2YXIoLS1j" +
        "YXJkMik7Y29sb3I6dmFyKC0tdGV4dCk7Ym94LXNoYWRvdzowIDAgMCAxcHggdmFyKC0tbGluZSl9CgogIC8qIGhlcm8gKi8KICAuaGVyb3ttYXJnaW4tdG9w" +
        "OjIycHg7cGFkZGluZzoyNnB4IDI2cHggMjRweH0KICAubGluZXtmb250LXNpemU6MjRweDtmb250LXdlaWdodDo4MDA7bGluZS1oZWlnaHQ6MS4zNTttYXJn" +
        "aW46MCAwIDE4cHg7bWluLWhlaWdodDoxLjM1ZW19CiAgLmdhdWdlLXJvd3tkaXNwbGF5OmZsZXg7YWxpZ24taXRlbXM6Y2VudGVyO2dhcDoxNnB4fQogIC5i" +
        "YXJ7ZmxleDoxO2hlaWdodDoxMnB4O2JvcmRlci1yYWRpdXM6MTJweDtiYWNrZ3JvdW5kOnZhcigtLXRyYWNrKTtvdmVyZmxvdzpoaWRkZW59CiAgLmJhcj5p" +
        "e2Rpc3BsYXk6YmxvY2s7aGVpZ2h0OjEwMCU7d2lkdGg6MDtib3JkZXItcmFkaXVzOjEycHg7YmFja2dyb3VuZDp2YXIoLS1hY2NlbnQpO3RyYW5zaXRpb246" +
        "d2lkdGggLjhzIGVhc2V9CiAgLnBjdHtmb250LXNpemU6MjBweDtmb250LXdlaWdodDo4MDA7bWluLXdpZHRoOjMuMmVtO3RleHQtYWxpZ246cmlnaHR9CiAg" +
        "Lm1ldGF7ZGlzcGxheTpmbGV4O2ZsZXgtd3JhcDp3cmFwO2dhcDo2cHggMjJweDtjb2xvcjp2YXIoLS1kaW0pO21hcmdpbi10b3A6MTJweH0KICAubWV0YSBi" +
        "e2NvbG9yOnZhcigtLXRleHQpO2ZvbnQtd2VpZ2h0OjcwMH0KICAuc3RlcHN7ZGlzcGxheTpmbGV4O2dhcDo4cHg7ZmxleC13cmFwOndyYXA7bWFyZ2luOjIw" +
        "cHggMCAwO3BhZGRpbmc6MDtsaXN0LXN0eWxlOm5vbmV9CiAgLnN0ZXBzIGxpe2Rpc3BsYXk6ZmxleDthbGlnbi1pdGVtczpjZW50ZXI7Z2FwOjhweDtwYWRk" +
        "aW5nOjVweCAxM3B4IDVweCA2cHg7Ym9yZGVyLXJhZGl1czo5OTlweDtiYWNrZ3JvdW5kOnZhcigtLWJnKTtjb2xvcjp2YXIoLS1kaW0pO2ZvbnQtc2l6ZTox" +
        "NHB4fQogIC5zdGVwcyBsaSBie2Rpc3BsYXk6aW5saW5lLWdyaWQ7cGxhY2UtaXRlbXM6Y2VudGVyO3dpZHRoOjIycHg7aGVpZ2h0OjIycHg7Ym9yZGVyLXJh" +
        "ZGl1czo1MCU7YmFja2dyb3VuZDp2YXIoLS10cmFjayk7Y29sb3I6dmFyKC0tdGV4dCk7Zm9udC1zaXplOjEycHh9CiAgLnN0ZXBzIGxpLm5vd3tiYWNrZ3Jv" +
        "dW5kOnZhcigtLWNhcmQyKTtjb2xvcjp2YXIoLS10ZXh0KTtib3gtc2hhZG93OjAgMCAwIDFweCB2YXIoLS1hY2NlbnQpfQogIC5zdGVwcyBsaS5ub3cgYnti" +
        "YWNrZ3JvdW5kOnZhcigtLWFjY2VudCk7Y29sb3I6dmFyKC0tYWNjZW50LWluayl9CiAgLnN0ZXBzIGxpLmRvbmV7Y29sb3I6dmFyKC0tb2spfQogIC5zdGVw" +
        "cyBsaS5kb25lIGJ7YmFja2dyb3VuZDp2YXIoLS1vayk7Y29sb3I6dmFyKC0tYWNjZW50LWluayl9CiAgLnN0ZXBub3Rle2NvbG9yOnZhcigtLWRpbSk7Zm9u" +
        "dC1zaXplOjE0cHg7bWFyZ2luOjEwcHggMCAwO21heC13aWR0aDo2NGNofQogIC5hY3Rpb25ze2Rpc3BsYXk6ZmxleDtnYXA6MTJweDttYXJnaW4tdG9wOjIy" +
        "cHg7ZmxleC13cmFwOndyYXA7YWxpZ24taXRlbXM6Y2VudGVyfQogIC5idG4tbWFpbntiYWNrZ3JvdW5kOnZhcigtLWFjY2VudCk7Y29sb3I6dmFyKC0tYWNj" +
        "ZW50LWluayk7Zm9udC1zaXplOjE2cHg7Zm9udC13ZWlnaHQ6ODAwO3BhZGRpbmc6MTFweCAzMHB4O3RyYW5zaXRpb246ZmlsdGVyIC4xNXN9CiAgLmJ0bi1t" +
        "YWluOmhvdmVyOm5vdCg6ZGlzYWJsZWQpe2ZpbHRlcjpicmlnaHRuZXNzKDEuMDgpfQogIC5idG4tc3RvcHtiYWNrZ3JvdW5kOnZhcigtLWNhcmQyKTtjb2xv" +
        "cjp2YXIoLS10ZXh0KTtib3gtc2hhZG93Omluc2V0IDAgMCAwIDEuNXB4IHZhcigtLWN1dCl9CiAgLmJ0bi1zb2Z0e2JvcmRlcjoxLjVweCBzb2xpZCB2YXIo" +
        "LS1saW5lKTtwYWRkaW5nOjlweCAxOHB4O2ZvbnQtd2VpZ2h0OjcwMH0KICAuYnRuLXNvZnQ6aG92ZXJ7YmFja2dyb3VuZDp2YXIoLS1jYXJkMil9CgogIC8q" +
        "IGVwaXNvZGVzICovCiAgLmVwcy1oZWFke2Rpc3BsYXk6ZmxleDtqdXN0aWZ5LWNvbnRlbnQ6c3BhY2UtYmV0d2VlbjthbGlnbi1pdGVtczpmbGV4LWVuZDtt" +
        "YXJnaW46NDBweCAwIDEycHg7Z2FwOjEycHg7ZmxleC13cmFwOndyYXB9CiAgLmVwcy1oZWFkIGgye2ZvbnQtc2l6ZToyMHB4O2ZvbnQtd2VpZ2h0OjgwMDtt" +
        "YXJnaW46MH0KICAubGVnZW5ke2Rpc3BsYXk6ZmxleDtnYXA6MTZweDtjb2xvcjp2YXIoLS1kaW0pO2ZvbnQtc2l6ZToxM3B4fQogIC5sZWdlbmQgaXtkaXNw" +
        "bGF5OmlubGluZS1ibG9jazt3aWR0aDoxOHB4O2hlaWdodDo5cHg7Ym9yZGVyLXJhZGl1czo1cHg7dmVydGljYWwtYWxpZ246bWlkZGxlO21hcmdpbi1yaWdo" +
        "dDo2cHh9CiAgLmxnLWtlZXB7YmFja2dyb3VuZDp2YXIoLS1hY2NlbnQpfQogIC5sZy1jdXR7YmFja2dyb3VuZDpyZXBlYXRpbmctbGluZWFyLWdyYWRpZW50" +
        "KDEzNWRlZyx2YXIoLS1jdXQpIDAgMnB4LHRyYW5zcGFyZW50IDJweCA1cHgpO2JveC1zaGFkb3c6aW5zZXQgMCAwIDAgMXB4IHZhcigtLWN1dCl9CiAgLmVw" +
        "bGlzdHtkaXNwbGF5OmdyaWQ7Z2FwOjhweH0KICAuZXB7ZGlzcGxheTpncmlkO2dyaWQtdGVtcGxhdGUtY29sdW1uczo2NHB4IDFmciAxNzBweDtnYXA6MnB4" +
        "IDE2cHg7YWxpZ24taXRlbXM6Y2VudGVyO3BhZGRpbmc6MTJweCAxOHB4IDEycHggMTBweDsKICAgICAgYmFja2dyb3VuZDp2YXIoLS1jYXJkKTtib3JkZXI6" +
        "MXB4IHNvbGlkIHZhcigtLWxpbmUpO2JvcmRlci1yYWRpdXM6MTJweH0KICAuZXAuaXMtbm93e2JhY2tncm91bmQ6dmFyKC0tY2FyZDIpO2JvcmRlci1jb2xv" +
        "cjojNEE1NTc2fQogIC5lcCAubnVte2dyaWQtcm93OjEvMztmb250LXNpemU6MjZweDtmb250LXdlaWdodDo4MDA7bGluZS1oZWlnaHQ6MTt0ZXh0LWFsaWdu" +
        "OmNlbnRlcjtjb2xvcjp2YXIoLS1kaW0pfQogIC5lcC5pcy1ub3cgLm51bXtjb2xvcjp2YXIoLS1hY2NlbnQpfQogIC5lcC5pcy1vayAubnVte2NvbG9yOnZh" +
        "cigtLXRleHQpfQogIC5lcCAuc3R7Zm9udC1zaXplOjEzLjVweDtjb2xvcjp2YXIoLS1kaW0pO3RleHQtYWxpZ246cmlnaHR9CiAgLmVwIC5zdC5va3tjb2xv" +
        "cjp2YXIoLS1vayk7Zm9udC13ZWlnaHQ6NzAwfQogIC5lcCAuc3QuYmFke2NvbG9yOnZhcigtLXdhcm4pO2ZvbnQtd2VpZ2h0OjcwMH0KICAuZXAgLnN0Lm5v" +
        "d3tjb2xvcjp2YXIoLS1hY2NlbnQpO2ZvbnQtd2VpZ2h0OjcwMH0KICAuc3RyaXB7cG9zaXRpb246cmVsYXRpdmU7aGVpZ2h0OjlweDtib3JkZXItcmFkaXVz" +
        "OjlweDtiYWNrZ3JvdW5kOnZhcigtLWJnKTtvdmVyZmxvdzpoaWRkZW59CiAgLnN0cmlwIC5zZWcta2VlcHtwb3NpdGlvbjphYnNvbHV0ZTt0b3A6MDtib3R0" +
        "b206MDtiYWNrZ3JvdW5kOnZhcigtLXRyYWNrKX0KICAuc3RyaXAgLnNlZy1rZWVwPml7cG9zaXRpb246YWJzb2x1dGU7dG9wOjA7Ym90dG9tOjA7bGVmdDow" +
        "O2JhY2tncm91bmQ6dmFyKC0tYWNjZW50KTt0cmFuc2l0aW9uOndpZHRoIC44cyBlYXNlfQogIC5zdHJpcCAuc2VnLWN1dHtwb3NpdGlvbjphYnNvbHV0ZTt0" +
        "b3A6MDtib3R0b206MDtiYWNrZ3JvdW5kOnJlcGVhdGluZy1saW5lYXItZ3JhZGllbnQoMTM1ZGVnLHZhcigtLWN1dCkgMCAycHgscmdiYSgyMDEsMTM5LDE1" +
        "MiwuMTUpIDJweCA1cHgpfQogIC5lcCAudGltZXN7Z3JpZC1jb2x1bW46Mi80O2ZvbnQtc2l6ZToxMi41cHg7Y29sb3I6dmFyKC0tZGltKTtkaXNwbGF5OmZs" +
        "ZXg7Z2FwOjE0cHg7ZmxleC13cmFwOndyYXB9CiAgLmVtcHR5LWVwc3tjb2xvcjp2YXIoLS1kaW0pO3BhZGRpbmc6MjJweCAyMHB4O2JvcmRlcjoxLjVweCBk" +
        "YXNoZWQgdmFyKC0tbGluZSk7Ym9yZGVyLXJhZGl1czoxMnB4O21hcmdpbjowfQoKICBkZXRhaWxze21hcmdpbi10b3A6MzZweH0KICBzdW1tYXJ5e2N1cnNv" +
        "cjpwb2ludGVyO2NvbG9yOnZhcigtLWRpbSk7Zm9udC13ZWlnaHQ6NjAwfQogIHByZXtiYWNrZ3JvdW5kOiMxODFBMjc7Ym9yZGVyOjFweCBzb2xpZCB2YXIo" +
        "LS1saW5lKTtib3JkZXItcmFkaXVzOjEwcHg7cGFkZGluZzoxMnB4O2ZvbnQtc2l6ZToxMnB4O2NvbG9yOiNCOUJCQ0Y7CiAgICAgIG1heC1oZWlnaHQ6MjYw" +
        "cHg7b3ZlcmZsb3c6YXV0bzt3aGl0ZS1zcGFjZTpwcmUtd3JhcDttYXJnaW46MTBweCAwIDA7Zm9udC1mYW1pbHk6Q29uc29sYXMsbW9ub3NwYWNlfQogIC5n" +
        "b25le3Bvc2l0aW9uOmZpeGVkO2luc2V0OmF1dG8gMjBweCAyMHB4IDIwcHg7YmFja2dyb3VuZDp2YXIoLS1jYXJkMik7Y29sb3I6dmFyKC0tdGV4dCk7Ym9y" +
        "ZGVyOjFweCBzb2xpZCB2YXIoLS13YXJuKTsKICAgICAgICBib3JkZXItcmFkaXVzOjEycHg7cGFkZGluZzoxNHB4IDE4cHg7Zm9udC13ZWlnaHQ6NjAwO2Rp" +
        "c3BsYXk6bm9uZX0KICBAbWVkaWEgKG1heC13aWR0aDo2NDBweCl7CiAgICBoMXtmb250LXNpemU6MzJweH0KICAgIGJvZHk6OmJlZm9yZXtkaXNwbGF5Om5v" +
        "bmV9CiAgICAuZXB7Z3JpZC10ZW1wbGF0ZS1jb2x1bW5zOjQ4cHggMWZyfQogICAgLmVwIC5udW17Zm9udC1zaXplOjIycHh9CiAgICAuZXAgLnN0e2dyaWQt" +
        "Y29sdW1uOjIvMzt0ZXh0LWFsaWduOmxlZnR9CiAgICAuZXAgLnRpbWVze2dyaWQtY29sdW1uOjEvLTF9CiAgICAuc3BlZWR7bWFyZ2luLWxlZnQ6MH0KICB9" +
        "CiAgQG1lZGlhIChwcmVmZXJzLXJlZHVjZWQtbW90aW9uOnJlZHVjZSl7Knt0cmFuc2l0aW9uOm5vbmUhaW1wb3J0YW50fX0KPC9zdHlsZT4KPC9oZWFkPgo8" +
        "Ym9keT4KPG1haW4gY2xhc3M9IndyYXAiPgogIDxoZWFkZXI+CiAgICA8aDE+RXBpc29kZSBTdHVkaW88L2gxPgogICAgPHAgY2xhc3M9InN1YiI+Q3V0cyB0" +
        "aGUgb3BlbmluZyBhbmQgZW5kaW5nLCB1cHNjYWxlcyBldmVyeSBlcGlzb2RlIHRvIDE0NDBwIHdpdGggQUksIGFuZCBqb2lucyB0aGVtIGludG8gb25lIHZp" +
        "ZGVvIGluIG9yZGVyLiBTdG9wIGFueXRpbWU7IGl0IHBpY2tzIHVwIHdoZXJlIGl0IGxlZnQgb2ZmLjwvcD4KICA8L2hlYWRlcj4KCiAgPHNlY3Rpb24gY2xh" +
        "c3M9ImNhcmQgc2V0dXAiIGFyaWEtbGFiZWw9IlNldHRpbmdzIj4KICAgIDxkaXYgY2xhc3M9ImZvbGRlciI+CiAgICAgIDxkaXY+PHNwYW4gY2xhc3M9Imxh" +
        "YiI+RXBpc29kZXMgZm9sZGVyPC9zcGFuPjxkaXYgaWQ9InBhdGgiIGNsYXNzPSJwYXRoIGVtcHR5Ij5ObyBmb2xkZXIgY2hvc2VuPC9kaXY+PC9kaXY+CiAg" +
        "ICAgIDxidXR0b24gaWQ9InBpY2siIGNsYXNzPSJidG4tbGluZSI+Q2hvb3NlIGZvbGRlcjwvYnV0dG9uPgogICAgPC9kaXY+CiAgICA8ZGl2IGNsYXNzPSJv" +
        "cHRzIj4KICAgICAgPGxhYmVsIGNsYXNzPSJ0b2ciPjxpbnB1dCB0eXBlPSJjaGVja2JveCIgaWQ9Im8tb3AiIGNoZWNrZWQ+PHNwYW4gY2xhc3M9ImJveCI+" +
        "PC9zcGFuPkN1dCBvcGVuaW5nPC9sYWJlbD4KICAgICAgPGxhYmVsIGNsYXNzPSJ0b2ciPjxpbnB1dCB0eXBlPSJjaGVja2JveCIgaWQ9Im8tZWQiIGNoZWNr" +
        "ZWQ+PHNwYW4gY2xhc3M9ImJveCI+PC9zcGFuPkN1dCBlbmRpbmcgJmFtcDsgYWZ0ZXI8L2xhYmVsPgogICAgICA8bGFiZWwgY2xhc3M9InRvZyI+PGlucHV0" +
        "IHR5cGU9ImNoZWNrYm94IiBpZD0iby1qb2luIiBjaGVja2VkPjxzcGFuIGNsYXNzPSJib3giPjwvc3Bhbj5Kb2luIGludG8gb25lIHZpZGVvPC9sYWJlbD4K" +
        "ICAgICAgPGxhYmVsIGNsYXNzPSJ0b2ciIHRpdGxlPSJDdXRzIGFuZCBwcmVwYXJlcyB0aGUgZXBpc29kZXMgaGVyZSwgZm9yIHVwc2NhbGluZyBvbiBhIHJl" +
        "bnRlZCBjbG91ZCBHUFUiPjxpbnB1dCB0eXBlPSJjaGVja2JveCIgaWQ9Im8tY2xvdWQiPjxzcGFuIGNsYXNzPSJib3giPjwvc3Bhbj5VcHNjYWxlIGluIHRo" +
        "ZSBjbG91ZDwvbGFiZWw+CiAgICAgIDxkaXYgY2xhc3M9InNwZWVkIj4KICAgICAgICA8c3Bhbj5QYXJ0cyBhdCBvbmNlPC9zcGFuPgogICAgICAgIDxkaXYg" +
        "Y2xhc3M9InNlZyIgcm9sZT0iZ3JvdXAiIGFyaWEtbGFiZWw9IlBhcnRzIGF0IG9uY2UiPgogICAgICAgICAgPGJ1dHRvbiBkYXRhLXc9IjEiIGFyaWEtcHJl" +
        "c3NlZD0iZmFsc2UiPjE8L2J1dHRvbj4KICAgICAgICAgIDxidXR0b24gZGF0YS13PSIyIiBhcmlhLXByZXNzZWQ9InRydWUiPjI8L2J1dHRvbj4KICAgICAg" +
        "ICAgIDxidXR0b24gZGF0YS13PSIzIiBhcmlhLXByZXNzZWQ9ImZhbHNlIj4zPC9idXR0b24+CiAgICAgICAgPC9kaXY+CiAgICAgIDwvZGl2PgogICAgICA8" +
        "bGFiZWwgY2xhc3M9ImtlZXAiPjxzcGFuPktlZXAgb3BlbmluZyBpbiBlcGlzb2Rlczwvc3Bhbj4KICAgICAgICA8aW5wdXQgaWQ9Im8ta2VlcCIgdHlwZT0i" +
        "dGV4dCIgaW5wdXRtb2RlPSJudW1lcmljIiBwbGFjZWhvbGRlcj0iZS5nLiA1NC03NyIgYXV0b2NvbXBsZXRlPSJvZmYiIHNwZWxsY2hlY2s9ImZhbHNlIj4K" +
        "ICAgICAgICA8c21hbGw+Rm9yIGFuIG9wZW5pbmcgeW91IGxpa2UuIFVzZSByYW5nZXMgYW5kIGNvbW1hcywgbGlrZSA1NC03NywgOTAuPC9zbWFsbD4KICAg" +
        "ICAgPC9sYWJlbD4KICAgIDwvZGl2PgogIDwvc2VjdGlvbj4KCiAgPHNlY3Rpb24gY2xhc3M9ImNhcmQgaGVybyIgYXJpYS1saXZlPSJwb2xpdGUiPgogICAg" +
        "PHAgaWQ9ImxpbmUiIGNsYXNzPSJsaW5lIj5DaG9vc2UgeW91ciBlcGlzb2RlcyBmb2xkZXIgdG8gYmVnaW48L3A+CiAgICA8ZGl2IGNsYXNzPSJnYXVnZS1y" +
        "b3ciPgogICAgICA8ZGl2IGNsYXNzPSJiYXIiIHJvbGU9InByb2dyZXNzYmFyIiBhcmlhLWxhYmVsPSJPdmVyYWxsIHByb2dyZXNzIiBhcmlhLXZhbHVlbWlu" +
        "PSIwIiBhcmlhLXZhbHVlbWF4PSIxMDAiIGlkPSJnYXVnZSI+PGkgaWQ9Im9iYXIiPjwvaT48L2Rpdj4KICAgICAgPGRpdiBjbGFzcz0icGN0IiBpZD0icGN0" +
        "Ij4wJTwvZGl2PgogICAgPC9kaXY+CiAgICA8ZGl2IGNsYXNzPSJtZXRhIiBpZD0ibWV0YSI+PC9kaXY+CiAgICA8b2wgY2xhc3M9InN0ZXBzIiBpZD0ic3Rl" +
        "cHMiIGhpZGRlbj4KICAgICAgPGxpPjxiPjE8L2I+Q3V0ICZhbXA7IHByZXBhcmU8L2xpPgogICAgICA8bGk+PGI+MjwvYj5TcGxpdCBpbnRvIHBhcnRzPC9s" +
        "aT4KICAgICAgPGxpPjxiPjM8L2I+VXBzY2FsZTwvbGk+CiAgICAgIDxsaT48Yj40PC9iPkFzc2VtYmxlICZhbXA7IHNhdmU8L2xpPgogICAgPC9vbD4KICAg" +
        "IDxwIGNsYXNzPSJzdGVwbm90ZSIgaWQ9InN0ZXBub3RlIj48L3A+CiAgICA8ZGl2IGNsYXNzPSJhY3Rpb25zIj4KICAgICAgPGJ1dHRvbiBpZD0iZ28iIGNs" +
        "YXNzPSJidG4tbWFpbiIgZGlzYWJsZWQ+U3RhcnQ8L2J1dHRvbj4KICAgICAgPGJ1dHRvbiBpZD0icGxheSIgY2xhc3M9ImJ0bi1zb2Z0IiBoaWRkZW4+UGxh" +
        "eSB2aWRlbzwvYnV0dG9uPgogICAgICA8YnV0dG9uIGlkPSJvcGVuIiBjbGFzcz0iYnRuLXNvZnQiIGhpZGRlbj5PcGVuIGZvbGRlcjwvYnV0dG9uPgogICAg" +
        "PC9kaXY+CiAgPC9zZWN0aW9uPgoKICA8ZGl2IGNsYXNzPSJlcHMtaGVhZCI+CiAgICA8aDI+RXBpc29kZXM8L2gyPgogICAgPGRpdiBjbGFzcz0ibGVnZW5k" +
        "Ij48c3Bhbj48aSBjbGFzcz0ibGcta2VlcCI+PC9pPktlcHQ8L3NwYW4+PHNwYW4+PGkgY2xhc3M9ImxnLWN1dCI+PC9pPkN1dDwvc3Bhbj48L2Rpdj4KICA8" +
        "L2Rpdj4KICA8c2VjdGlvbiBpZD0iZXBzIiBjbGFzcz0iZXBsaXN0Ij48cCBjbGFzcz0iZW1wdHktZXBzIj5Zb3VyIGVwaXNvZGVzIHdpbGwgc2hvdyB1cCBo" +
        "ZXJlIG9uY2UgeW91IGNob29zZSBhIGZvbGRlci48L3A+PC9zZWN0aW9uPgoKICA8ZGV0YWlscz48c3VtbWFyeT5EZXRhaWxzPC9zdW1tYXJ5PjxwcmUgaWQ9" +
        "ImxvZyI+PC9wcmU+PC9kZXRhaWxzPgo8L21haW4+CjxkaXYgY2xhc3M9ImdvbmUiIGlkPSJnb25lIj5UaGUgdG9vbCBpcyBjbG9zZWQuIFJ1biB0aGUgdG9v" +
        "bCBmaWxlIGFnYWluIHRvIGNvbnRpbnVlLjwvZGl2PgoKPHNjcmlwdD4KY29uc3QgJCA9IHMgPT4gZG9jdW1lbnQucXVlcnlTZWxlY3RvcihzKTsKbGV0IFMg" +
        "PSBudWxsLCB3b3JrZXJzID0gMiwgYnVzeSA9IGZhbHNlOwp0cnl7ICQoIiNvLWtlZXAiKS52YWx1ZSA9IGxvY2FsU3RvcmFnZS5nZXRJdGVtKCJrZWVwb3Ai" +
        "KSB8fCAiIjsgfWNhdGNoKGUpe30KJCgiI28ta2VlcCIpLmFkZEV2ZW50TGlzdGVuZXIoImlucHV0IiwgKCkgPT4geyB0cnl7IGxvY2FsU3RvcmFnZS5zZXRJ" +
        "dGVtKCJrZWVwb3AiLCAkKCIjby1rZWVwIikudmFsdWUpOyB9Y2F0Y2goZSl7fSB9KTsKCmNvbnN0IFNUID0gewogIHdhaXRpbmc6ICBbIldhaXRpbmciLCAi" +
        "Il0sCiAgbGlzdGVuaW5nOlsiTGlzdGVuaW5nIiwgIm5vdyJdLAogIHByZXA6ICAgICBbIkN1dHRpbmcgJiBwcmVwYXJpbmciLCAibm93Il0sCiAgc3BsaXQ6" +
        "ICAgIFsiU3BsaXR0aW5nIiwgIm5vdyJdLAogIHVwc2NhbGU6ICBbIlVwc2NhbGluZyIsICJub3ciXSwKICBhc3NlbWJsZTogWyJBc3NlbWJsaW5nIiwgIm5v" +
        "dyJdLAogIGRvbmU6ICAgICBbIlJlYWR5IiwgIm9rIl0sCiAgZmFpbGVkOiAgIFsiRmFpbGVkIiwgImJhZCJdLAogIHN0b3BwZWQ6ICBbIlBhdXNlZCIsICIi" +
        "XSwKICBjbG91ZDogICAgWyJSZWFkeSBmb3IgdGhlIGNsb3VkIiwgIm9rIl0KfTsKCmZ1bmN0aW9uIGZtdCh0KXsgaWYodD09bnVsbHx8dDwwKSByZXR1cm4g" +
        "Ii0tIjsgY29uc3QgbT1NYXRoLmZsb29yKHQvNjApLCBzPU1hdGguZmxvb3IodCU2MCk7IHJldHVybiBtKyI6IitTdHJpbmcocykucGFkU3RhcnQoMiwiMCIp" +
        "OyB9CmZ1bmN0aW9uIG1pbnMobSl7IGlmKG09PW51bGx8fG08MCkgcmV0dXJuIG51bGw7IGlmKG08NjApIHJldHVybiBNYXRoLmNlaWwobSkrIiBtaW4iOyBj" +
        "b25zdCBoPU1hdGguZmxvb3IobS82MCksIHI9TWF0aC5yb3VuZChtJTYwKTsgcmV0dXJuIGgrIiBoIisocj8iICIrcisiIG1pbiI6IiIpOyB9CmZ1bmN0aW9u" +
        "IGVwTnVtKG4peyBjb25zdCBtPW4ubWF0Y2goLy1ccyooXGQrKS8pIHx8IG4ubWF0Y2goLyhcZHsxLDR9KSg/IVxkKS8pOyByZXR1cm4gbT8gbVsxXSA6IG4u" +
        "cmVwbGFjZSgvXC5bXi5dKyQvLCIiKTsgfQpmdW5jdGlvbiBlc2Mocyl7IHJldHVybiBTdHJpbmcocykucmVwbGFjZSgvWyY8PiJdL2csYz0+KHsiJiI6IiZh" +
        "bXA7IiwiPCI6IiZsdDsiLCI+IjoiJmd0OyIsJyInOiImcXVvdDsifVtjXSkpOyB9Cgphc3luYyBmdW5jdGlvbiBhcGkocGF0aCwgYm9keSl7CiAgY29uc3Qg" +
        "ciA9IGF3YWl0IGZldGNoKHBhdGgsIHttZXRob2Q6IGJvZHk9PT11bmRlZmluZWQ/IkdFVCI6IlBPU1QiLCBib2R5OiBib2R5PT09dW5kZWZpbmVkP3VuZGVm" +
        "aW5lZDpib2R5fSk7CiAgcmV0dXJuIHIuanNvbigpOwp9CgpmdW5jdGlvbiBzdHJpcChlKXsKICBjb25zdCBkID0gZS5kdXI+MCA/IGUuZHVyIDogMSwgcGN0" +
        "ID0geCA9PiAoeC9kKjEwMCk7CiAgY29uc3Qgc2VncyA9IFtdOwogIGNvbnN0IG9wUyA9IGUub3AgPyBlLm9wWzBdIDogLTEsIG9wRSA9IGUub3AgPyBlLm9w" +
        "WzFdIDogLTEsIGVkUyA9IGUuZWQhPW51bGwgPyBlLmVkIDogLTE7CiAgbGV0IHQgPSAwOwogIGlmKG9wUz49MCl7IHNlZ3MucHVzaChbMCxvcFMsImsiXSk7" +
        "IHNlZ3MucHVzaChbb3BTLG9wRSwiYyJdKTsgdD1vcEU7IH0KICBpZihlZFM+PTApeyBzZWdzLnB1c2goW3QsZWRTLCJrIl0pOyBzZWdzLnB1c2goW2VkUyxk" +
        "LCJjIl0pOyB9IGVsc2Ugc2Vncy5wdXNoKFt0LGQsImsiXSk7CiAgY29uc3Qga2VwdCA9IHNlZ3MuZmlsdGVyKHM9PnNbMl09PT0iayIpLnJlZHVjZSgoYSxz" +
        "KT0+YSsoc1sxXS1zWzBdKSwwKSB8fCAxOwogIGxldCBsZWZ0ID0gKGUuc3RhdHVzPT09ImRvbmUiPzE6KGUucHx8MCkpKmtlcHQsIGh0bWwgPSAiIjsKICBm" +
        "b3IoY29uc3QgW2EsYixrXSBvZiBzZWdzKXsKICAgIGlmKGI8PWEpIGNvbnRpbnVlOwogICAgY29uc3Qgc3R5bGUgPSBgbGVmdDoke3BjdChhKX0lO3dpZHRo" +
        "OiR7cGN0KGItYSl9JWA7CiAgICBpZihrPT09ImMiKSBodG1sICs9IGA8ZGl2IGNsYXNzPSJzZWctY3V0IiBzdHlsZT0iJHtzdHlsZX0iPjwvZGl2PmA7CiAg" +
        "ICBlbHNlIHsgY29uc3QgbGVuPWItYSwgZj1NYXRoLm1heCgwLE1hdGgubWluKGxlbixsZWZ0KSk7IGxlZnQtPWY7CiAgICAgICAgICAgaHRtbCArPSBgPGRp" +
        "diBjbGFzcz0ic2VnLWtlZXAiIHN0eWxlPSIke3N0eWxlfSI+PGkgc3R5bGU9IndpZHRoOiR7Zi9sZW4qMTAwfSUiPjwvaT48L2Rpdj5gOyB9CiAgfQogIHJl" +
        "dHVybiBgPGRpdiBjbGFzcz0ic3RyaXAiIGFyaWEtaGlkZGVuPSJ0cnVlIj4ke2h0bWx9PC9kaXY+YDsKfQoKZnVuY3Rpb24gcmVuZGVyKCl7CiAgaWYoIVMp" +
        "IHJldHVybjsKICBjb25zdCBydW5uaW5nID0gUy5ydW5uaW5nOwogICQoIiNwYXRoIikudGV4dENvbnRlbnQgPSBTLmZvbGRlciB8fCAiTm8gZm9sZGVyIGNo" +
        "b3NlbiI7CiAgJCgiI3BhdGgiKS5jbGFzc0xpc3QudG9nZ2xlKCJlbXB0eSIsICFTLmZvbGRlcik7CiAgJCgiI3BpY2siKS5kaXNhYmxlZCA9IHJ1bm5pbmc7" +
        "CiAgZm9yKGNvbnN0IGlkIG9mIFsiI28tb3AiLCIjby1lZCIsIiNvLWpvaW4iLCIjby1jbG91ZCJdKSAkKGlkKS5kaXNhYmxlZCA9IHJ1bm5pbmc7CiAgJCgi" +
        "I28ta2VlcCIpLmRpc2FibGVkID0gcnVubmluZyB8fCAhJCgiI28tb3AiKS5jaGVja2VkOwogIGlmKHJ1bm5pbmcgJiYgZG9jdW1lbnQuYWN0aXZlRWxlbWVu" +
        "dCAhPT0gJCgiI28ta2VlcCIpKSAkKCIjby1rZWVwIikudmFsdWUgPSBTLm9wdHMua2VlcG9wIHx8ICIiOwogIGRvY3VtZW50LnF1ZXJ5U2VsZWN0b3JBbGwo" +
        "Ii5zZWcgYnV0dG9uIikuZm9yRWFjaChiPT57IGIuZGlzYWJsZWQgPSBydW5uaW5nOwogICAgYi5zZXRBdHRyaWJ1dGUoImFyaWEtcHJlc3NlZCIsIFN0cmlu" +
        "ZygrYi5kYXRhc2V0LncgPT09IChydW5uaW5nID8gUy5vcHRzLndvcmtlcnMgOiB3b3JrZXJzKSkpOyB9KTsKICBpZihydW5uaW5nKXsgJCgiI28tb3AiKS5j" +
        "aGVja2VkPVMub3B0cy5jdXRvcDsgJCgiI28tZWQiKS5jaGVja2VkPVMub3B0cy5jdXRlZDsgJCgiI28tam9pbiIpLmNoZWNrZWQ9Uy5vcHRzLmpvaW47ICQo" +
        "IiNvLWNsb3VkIikuY2hlY2tlZD0hIVMub3B0cy5jbG91ZDsgfQoKICBjb25zdCBuID0gUy5lcHMubGVuZ3RoLCBkb25lID0gUy5lcHMuZmlsdGVyKGU9PmUu" +
        "c3RhdHVzPT09ImRvbmUiKS5sZW5ndGg7CiAgY29uc3QgY3VyID0gUy5lcHMuZmluZEluZGV4KGU9PlNUW2Uuc3RhdHVzXSAmJiBTVFtlLnN0YXR1c11bMV09" +
        "PT0ibm93Iik7CiAgbGV0IGxpbmU7CiAgc3dpdGNoKFMucGhhc2UpewogICAgY2FzZSAiYW5hbHl6aW5nIjogbGluZSA9ICJGaW5kaW5nIHRoZSBvcGVuaW5n" +
        "IGFuZCBlbmRpbmcgaW4gZWFjaCBlcGlzb2RlIjsgYnJlYWs7CiAgICBjYXNlICJ3b3JraW5nIjogICBsaW5lID0gY3VyPj0wID8gYEVwaXNvZGUgJHtlcE51" +
        "bShTLmVwc1tjdXJdLm5hbWUpfSDCtyAke1NUW1MuZXBzW2N1cl0uc3RhdHVzXVswXX1gIDogYCR7ZG9uZX0gb2YgJHtufSByZWFkeWA7IGJyZWFrOwogICAg" +
        "Y2FzZSAiam9pbmluZyI6ICAgbGluZSA9ICJKb2luaW5nIGV2ZXJ5dGhpbmcgaW50byBvbmUgdmlkZW8iOyBicmVhazsKICAgIGNhc2UgImRvbmUiOiAgICAg" +
        "IGxpbmUgPSBTLmpvaW5lZCA/ICJBbGwgZG9uZS4gRXZlcnkgZXBpc29kZSBpcyBpbiBvbmUgdmlkZW8iIDogYEFsbCBkb25lLiAke2RvbmV9IG9mICR7bn0g" +
        "cmVhZHlgOyBicmVhazsKICAgIGNhc2UgInN0b3BwZWQiOiAgIGxpbmUgPSAiUGF1c2VkLiBQcmVzcyBDb250aW51ZSB0byBwaWNrIHVwIHdoZXJlIGl0IGxl" +
        "ZnQgb2ZmIjsgYnJlYWs7CiAgICBjYXNlICJjbG91ZCI6ICAgICBsaW5lID0gYCR7Uy5lcHMuZmlsdGVyKGU9PmUuc3RhdHVzPT09ImNsb3VkIikubGVuZ3Ro" +
        "fSBlcGlzb2RlcyByZWFkeSBpbiB0aGUgIkNsb3VkIHVwbG9hZCIgZm9sZGVyLiBVcHNjYWxlIHRoZW0gb24gdGhlIGNsb3VkIHNlcnZlciwgcHV0IHRoZSBy" +
        "ZXN1bHRzIGluICJVcHNjYWxlZCAxNDQwcCBObyBPUC1FRCIsIHRoZW4gcHJlc3MgU3RhcnQgYWdhaW4gd2l0aCB0aGUgY2xvdWQgb3B0aW9uIG9mZmA7IGJy" +
        "ZWFrOwogICAgY2FzZSAiZXJyb3IiOiAgICAgbGluZSA9IChTLm1zZyAmJiBTLm1zZyE9PSJmYWlsZWQiKSA/IFMubXNnIDogIlNvbWV0aGluZyB3ZW50IHdy" +
        "b25nLiBDaGVjayBEZXRhaWxzIGJlbG93IjsgYnJlYWs7CiAgICBkZWZhdWx0OiAgICAgICAgICBsaW5lID0gIVMuZm9sZGVyID8gIkNob29zZSB5b3VyIGVw" +
        "aXNvZGVzIGZvbGRlciB0byBiZWdpbiIKICAgICAgICAgICAgICAgICAgICAgICAgIDogbj09PTAgPyAiTm8gZXBpc29kZXMgZm91bmQgaW4gdGhpcyBmb2xk" +
        "ZXIiCiAgICAgICAgICAgICAgICAgICAgICAgICA6IG49PT0xID8gIk9ubHkgb25lIGVwaXNvZGUuIEN1dHRpbmcgbmVlZHMgdHdvIG9yIG1vcmUgZnJvbSB0" +
        "aGUgc2FtZSBhcmMiCiAgICAgICAgICAgICAgICAgICAgICAgICA6IGAke259IGVwaXNvZGVzIHJlYWR5IHRvIGdvYDsKICB9CiAgJCgiI2xpbmUiKS50ZXh0" +
        "Q29udGVudCA9IGxpbmU7CiAgY29uc3QgdG90YWxQID0gUy5waGFzZT09PSJkb25lIiA/IDEgOiAobiA/IFMuZXBzLnJlZHVjZSgoYSxlKT0+YSsoZS5zdGF0" +
        "dXM9PT0iZG9uZSI/MTooZS5wfHwwKSksMCkvbiA6IDApOwogIGNvbnN0IHBjID0gTWF0aC5mbG9vcih0b3RhbFAqMTAwKTsKICAkKCIjb2JhciIpLnN0eWxl" +
        "LndpZHRoID0gKHRvdGFsUCoxMDApKyIlIjsKICAkKCIjcGN0IikudGV4dENvbnRlbnQgPSBwYysiJSI7CiAgJCgiI2dhdWdlIikuc2V0QXR0cmlidXRlKCJh" +
        "cmlhLXZhbHVlbm93IiwgcGMpOwoKICBjb25zdCBtZXRhID0gW107CiAgaWYocnVubmluZyAmJiBtaW5zKFMuZXRhKSkgbWV0YS5wdXNoKGBBYm91dCA8Yj4k" +
        "e21pbnMoUy5ldGEpfTwvYj4gbGVmdCR7Uy5ndWVzcyA/ICIgKGZpcnN0IGd1ZXNzLCBnZXRzIHNoYXJwZXIgYWZ0ZXIgYSBmZXcgcGFydHMpIiA6ICIifWAp" +
        "OwogIGlmKHJ1bm5pbmcgJiYgUy5lbGFwc2VkPjYwKSBtZXRhLnB1c2goYFJ1bm5pbmcgZm9yIDxiPiR7bWlucyhTLmVsYXBzZWQvNjApfTwvYj5gKTsKICBp" +
        "ZihydW5uaW5nICYmIFMuZnBzPjApIG1ldGEucHVzaChgPGI+JHtTLmZwcy50b0ZpeGVkKDEpfTwvYj4gZnJhbWVzL3NgKTsKICBpZihuKSBtZXRhLnB1c2go" +
        "YDxiPiR7ZG9uZX08L2I+IG9mIDxiPiR7bn08L2I+IGVwaXNvZGVzIHJlYWR5YCk7CiAgJCgiI21ldGEiKS5pbm5lckhUTUwgPSBtZXRhLm1hcChtPT5gPHNw" +
        "YW4+JHttfTwvc3Bhbj5gKS5qb2luKCIiKTsKCiAgY29uc3QgdyA9IHJ1bm5pbmcgPyBTLm9wdHMud29ya2VycyA6IHdvcmtlcnM7CiAgY29uc3QgTk9URSA9" +
        "IHsKICAgIGxpc3RlbmluZzogIkxpc3RlbmluZyB0byB0aGUgZmlyc3QgYW5kIGxhc3QgOCBtaW51dGVzIG9mIGVhY2ggZXBpc29kZSB0byBmaW5kIHRoZSBv" +
        "cGVuaW5nIGFuZCBlbmRpbmcuIiwKICAgIHByZXA6ICJSZW1vdmluZyB0aGUgb3BlbmluZywgdGhlIGVuZGluZyBhbmQgZXZlcnl0aGluZyBhZnRlciBpdCwg" +
        "dGhlbiBwcmVwYXJpbmcgYSBjbGVhbiA3MjBwIGNvcHkuIEFib3V0IGEgbWludXRlLiIsCiAgICBzcGxpdDogIlNwbGl0dGluZyB0aGUgZXBpc29kZSBpbnRv" +
        "IG9uZS1taW51dGUgcGFydHMsIHNvIGEgc3RvcCBvbmx5IGxvc2VzIHRoZSBwYXJ0IGluIHByb2dyZXNzLiBBYm91dCBhIG1pbnV0ZS4iLAogICAgdXBzY2Fs" +
        "ZTogYEFJIHJlZHJhd3MgZXZlcnkgZnJhbWUgYXQgMTQ0MHAsICR7dz09PTE/Im9uZSBwYXJ0Ijp3KyIgcGFydHMifSBhdCBhIHRpbWUuIFRoaXMgaXMgdGhl" +
        "IGxvbmdlc3Qgc3RlcC5gLAogICAgYXNzZW1ibGU6ICJQdXR0aW5nIHRoZSBwYXJ0cyBiYWNrIHRvZ2V0aGVyLCBhZGRpbmcgdGhlIGF1ZGlvLCBjaGVja2lu" +
        "ZyB0aGUgZXBpc29kZSBpcyBjb21wbGV0ZSwgdGhlbiBzYXZpbmcuIgogIH07CiAgY29uc3Qgb3JkZXIgPSBbInByZXAiLCJzcGxpdCIsInVwc2NhbGUiLCJh" +
        "c3NlbWJsZSJdOwogIGNvbnN0IGN1ckVwID0gY3VyPj0wID8gUy5lcHNbY3VyXSA6IG51bGw7CiAgY29uc3Qgc2hvd1N0ZXBzID0gcnVubmluZyAmJiBjdXJF" +
        "cCAmJiBvcmRlci5pbmNsdWRlcyhjdXJFcC5zdGF0dXMpOwogICQoIiNzdGVwcyIpLmhpZGRlbiA9ICFzaG93U3RlcHM7CiAgaWYoc2hvd1N0ZXBzKXsKICAg" +
        "IGNvbnN0IGkgPSBvcmRlci5pbmRleE9mKGN1ckVwLnN0YXR1cyk7CiAgICBkb2N1bWVudC5xdWVyeVNlbGVjdG9yQWxsKCIjc3RlcHMgbGkiKS5mb3JFYWNo" +
        "KChsaSxrKT0+eyBsaS5jbGFzc05hbWUgPSBrPGkgPyAiZG9uZSIgOiAoaz09PWkgPyAibm93IiA6ICIiKTsgfSk7CiAgfQogICQoIiNzdGVwbm90ZSIpLnRl" +
        "eHRDb250ZW50ID0gcnVubmluZyAmJiBjdXJFcCA/IChOT1RFW2N1ckVwLnN0YXR1c118fCIiKSA6IChydW5uaW5nICYmIFMucGhhc2U9PT0iYW5hbHl6aW5n" +
        "IiA/IE5PVEUubGlzdGVuaW5nIDogIiIpOwoKICBjb25zdCBnbyA9ICQoIiNnbyIpOwogIGdvLnRleHRDb250ZW50ID0gcnVubmluZyA/ICJTdG9wIiA6IChT" +
        "LnBoYXNlPT09InN0b3BwZWQiID8gIkNvbnRpbnVlIiA6ICJTdGFydCIpOwogIGdvLmNsYXNzTGlzdC50b2dnbGUoImJ0bi1zdG9wIiwgcnVubmluZyk7CiAg" +
        "Z28uZGlzYWJsZWQgPSBidXN5IHx8ICghcnVubmluZyAmJiAoIVMuZm9sZGVyIHx8IG49PT0wKSk7CiAgY29uc3QgYWxsRG9uZSA9ICFydW5uaW5nICYmIG4+" +
        "MCAmJiBkb25lPT09biAmJiAoUy5qb2luZWQgfHwgIVMub3B0cy5qb2luIHx8IG48Mik7CiAgZ28uaGlkZGVuID0gYWxsRG9uZTsKICAkKCIjcGxheSIpLmNs" +
        "YXNzTmFtZSA9IGFsbERvbmUgPyAiYnRuLW1haW4iIDogImJ0bi1zb2Z0IjsKICAkKCIjb3BlbiIpLmhpZGRlbiA9ICFTLmZvbGRlciB8fCAhKGRvbmU+MCB8" +
        "fCBTLnBoYXNlPT09ImRvbmUiIHx8IFMucGhhc2U9PT0iY2xvdWQiKTsKICAkKCIjcGxheSIpLmhpZGRlbiA9ICFTLmpvaW5lZDsKCiAgaWYoIW4peyAkKCIj" +
        "ZXBzIikuaW5uZXJIVE1MID0gYDxwIGNsYXNzPSJlbXB0eS1lcHMiPiR7Uy5mb2xkZXIgPyAiTm8gdmlkZW8gZmlsZXMgaW4gdGhpcyBmb2xkZXIuIiA6ICJZ" +
        "b3VyIGVwaXNvZGVzIHdpbGwgc2hvdyB1cCBoZXJlIG9uY2UgeW91IGNob29zZSBhIGZvbGRlci4ifTwvcD5gOyB9CiAgZWxzZSAkKCIjZXBzIikuaW5uZXJI" +
        "VE1MID0gUy5lcHMubWFwKGU9PnsKICAgIGNvbnN0IFt0eHQsIGNsc10gPSBTVFtlLnN0YXR1c10gfHwgW2Uuc3RhdHVzLCIiXTsKICAgIGxldCBzdCA9IHR4" +
        "dDsKICAgIGlmKGUuc3RhdHVzPT09InVwc2NhbGUiICYmIGUucHQpIHN0ICs9IGAgJHtlLnBkfS8ke2UucHR9YDsKICAgIGlmKGUuc3RhdHVzPT09InNwbGl0" +
        "IiAmJiBlLnB0KSBzdCArPSBgICR7ZS5wZH0vJHtlLnB0fWA7CiAgICBjb25zdCB0aW1lcyA9IFtdOwogICAgaWYoZS5vcCkgdGltZXMucHVzaChgT3Blbmlu" +
        "ZyAke2ZtdChlLm9wWzBdKX3igJMke2ZtdChlLm9wWzFdKX1gKTsKICAgIGVsc2UgaWYoZS5rZXB0KSB0aW1lcy5wdXNoKCJPcGVuaW5nIGtlcHQiKTsKICAg" +
        "IGVsc2UgaWYoZS5hbmFseXplZCAmJiBTLm9wdHMuY3V0b3ApIHRpbWVzLnB1c2goIk5vIG9wZW5pbmcgZm91bmQiKTsKICAgIGlmKGUuZWQhPW51bGwpIHRp" +
        "bWVzLnB1c2goYEVuZGluZyBmcm9tICR7Zm10KGUuZWQpfWApOwogICAgZWxzZSBpZihlLmFuYWx5emVkICYmIFMub3B0cy5jdXRlZCkgdGltZXMucHVzaCgi" +
        "Tm8gZW5kaW5nIGZvdW5kIik7CiAgICByZXR1cm4gYDxkaXYgY2xhc3M9ImVwICR7Y2xzPyJpcy0iK2NsczoiIn0iIHRpdGxlPSIke2VzYyhlLm5hbWUpfSI+" +
        "CiAgICAgIDxkaXYgY2xhc3M9Im51bSI+JHtlc2MoZXBOdW0oZS5uYW1lKSl9PC9kaXY+JHtzdHJpcChlKX08ZGl2IGNsYXNzPSJzdCAke2Nsc30iPiR7c3R9" +
        "PC9kaXY+CiAgICAgIDxkaXYgY2xhc3M9InRpbWVzIj4ke3RpbWVzLm1hcCh0PT5gPHNwYW4+JHt0fTwvc3Bhbj5gKS5qb2luKCIiKX08L2Rpdj48L2Rpdj5g" +
        "OwogIH0pLmpvaW4oIiIpOwoKICBjb25zdCBsb2cgPSAkKCIjbG9nIiksIGF0RW5kID0gbG9nLnNjcm9sbFRvcCArIGxvZy5jbGllbnRIZWlnaHQgPj0gbG9n" +
        "LnNjcm9sbEhlaWdodCAtIDQ7CiAgbG9nLnRleHRDb250ZW50ID0gUy5sb2cuam9pbigiXG4iKTsKICBpZihhdEVuZCkgbG9nLnNjcm9sbFRvcCA9IGxvZy5z" +
        "Y3JvbGxIZWlnaHQ7Cn0KCmFzeW5jIGZ1bmN0aW9uIHBvbGwoKXsKICB0cnl7IFMgPSBhd2FpdCBhcGkoIi9hcGkvc3RhdGUiKTsgJCgiI2dvbmUiKS5zdHls" +
        "ZS5kaXNwbGF5PSJub25lIjsgcmVuZGVyKCk7IH0KICBjYXRjaChlKXsgJCgiI2dvbmUiKS5zdHlsZS5kaXNwbGF5PSJibG9jayI7IH0KfQoKJCgiI3BpY2si" +
        "KS5vbmNsaWNrID0gYXN5bmMgKCkgPT4geyBidXN5PXRydWU7IHJlbmRlcigpOyB0cnl7IFMgPSBhd2FpdCBhcGkoIi9hcGkvcGljayIsIiIpOyB9IGZpbmFs" +
        "bHkgeyBidXN5PWZhbHNlOyByZW5kZXIoKTsgfSB9OwokKCIjZ28iKS5vbmNsaWNrID0gYXN5bmMgKCkgPT4gewogIGJ1c3kgPSB0cnVlOyByZW5kZXIoKTsK" +
        "ICB0cnl7CiAgICBpZihTLnJ1bm5pbmcpIFMgPSBhd2FpdCBhcGkoIi9hcGkvc3RvcCIsIiIpOwogICAgZWxzZSBTID0gYXdhaXQgYXBpKCIvYXBpL3N0YXJ0" +
        "IiwgYGN1dG9wPSR7KyQoIiNvLW9wIikuY2hlY2tlZH0mY3V0ZWQ9JHsrJCgiI28tZWQiKS5jaGVja2VkfSZqb2luPSR7KyQoIiNvLWpvaW4iKS5jaGVja2Vk" +
        "fSZ3b3JrZXJzPSR7d29ya2Vyc30ma2VlcG9wPSR7ZW5jb2RlVVJJQ29tcG9uZW50KCQoIiNvLWtlZXAiKS52YWx1ZS50cmltKCkpfSZjbG91ZD0keyskKCIj" +
        "by1jbG91ZCIpLmNoZWNrZWR9YCk7CiAgfSBmaW5hbGx5IHsgYnVzeT1mYWxzZTsgcmVuZGVyKCk7IH0KfTsKJCgiI29wZW4iKS5vbmNsaWNrID0gKCkgPT4g" +
        "YXBpKCIvYXBpL29wZW4iLCIiKTsKJCgiI3BsYXkiKS5vbmNsaWNrID0gKCkgPT4gYXBpKCIvYXBpL3BsYXkiLCIiKTsKZG9jdW1lbnQucXVlcnlTZWxlY3Rv" +
        "ckFsbCgiLnNlZyBidXR0b24iKS5mb3JFYWNoKGIgPT4gYi5vbmNsaWNrID0gKCkgPT4geyB3b3JrZXJzID0gK2IuZGF0YXNldC53OyByZW5kZXIoKTsgfSk7" +
        "CiQoIiNvLW9wIikuYWRkRXZlbnRMaXN0ZW5lcigiY2hhbmdlIiwgcmVuZGVyKTsKCnBvbGwoKTsgc2V0SW50ZXJ2YWwocG9sbCwgMTAwMCk7Cjwvc2NyaXB0" +
        "Pgo8L2JvZHk+CjwvaHRtbD4K";
}
