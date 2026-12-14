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
    public static int Workers = 2;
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

    public static void Start(bool cutOp, bool cutEd, bool join, int workers)
    {
        if (S.Running) return;
        lock (S.L)
        {
            S.CutOp = cutOp; S.CutEd = cutEd; S.Join = join; S.Workers = Math.Max(1, Math.Min(3, workers));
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
            if (!S.CutOp) { e.OpS = -1; e.OpE = -1; }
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
        int failed = 0;
        foreach (Ep e in eps)
        {
            if (S.StopReq) return;
            string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
            string outF = System.IO.Path.Combine(dir, bn + ".mp4");
            if (File.Exists(outF)) { e.Status = "done"; e.P = 1; continue; }
            S.Add("[" + e.Name + "]  OP " + (e.OpS >= 0 ? T(e.OpS) + "-" + T(e.OpE) : "none") + "  ED " + (e.EdS >= 0 ? T(e.EdS) + "-end" : "none"));
            bool ok = DoEpisode(e, dir, outF, eps, ref framesDoneRun, runClock);
            if (S.StopReq) return;
            if (ok) { e.Status = "done"; e.P = 1; }
            else { e.Status = "failed"; failed++; }
        }

        // ---- 3) join ----
        bool allOk = failed == 0 && eps.Count >= 2 && S.Join;
        if (allOk)
        {
            List<string> outs = new List<string>(), titles = new List<string>();
            foreach (Ep e in eps)
            {
                string bn = System.IO.Path.GetFileNameWithoutExtension(e.Path);
                outs.Add(System.IO.Path.Combine(dir, bn + ".mp4")); titles.Add(bn);
            }
            string fin = System.IO.Path.Combine(S.Folder, FINNAME);
            Directory.CreateDirectory(fin);
            string joined = System.IO.Path.Combine(fin, JoinName(eps));
            string older = System.IO.Path.Combine(dir, JoinName(eps));
            if (!File.Exists(joined) && File.Exists(older)) { try { File.Move(older, joined); } catch { joined = older; } }
            lock (S.L) S.Phase = "joining";
            if (File.Exists(joined)) S.Add("Already joined.");
            else
            {
                S.Add("Joining all episodes into one video...");
                if (!JoinFiles(outs, titles, joined, dir)) { S.Add("Joining failed (single episodes are fine)."); joined = null; }
                else S.Add("Joined: " + System.IO.Path.GetFileName(joined));
            }
            if (S.StopReq) return;
            lock (S.L) S.Joined = joined ?? "";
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
        return File.Exists(temp) && Math.Abs(DurationOf(temp) - Expected(e)) <= 3;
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
                e.Name + "  |  OP " + (e.OpS >= 0 ? T(e.OpS) + "-" + T(e.OpE) : "none") +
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
        List<string> temps = new List<string>();
        StringBuilder sb = new StringBuilder();
        List<string> uses = new List<string>();
        for (int i = 0; i < parts.Count && !S.StopReq; i++)
        {
            string use = parts[i];
            if (vs[i] + "|" + au[i] != major)
            {
                string tmp = System.IO.Path.Combine(dir, "_match " + i + ".mp4");
                temps.Add(tmp);
                S.Add("Matching the format of " + System.IO.Path.GetFileName(parts[i]) + " before joining...");
                if (!MatchFormat(parts[i], tmp, vs[i], au[i], v, a)) { S.Add("Could not convert " + System.IO.Path.GetFileName(parts[i]) + "."); }
                else use = tmp;
            }
            uses.Add(use);
            sb.Append("file '" + System.IO.Path.GetFileName(use).Replace("'", "'\\''") + "'\n");
        }
        // an episode that had to be converted carries different codec headers; joining through
        // MPEG-TS puts those headers into the stream itself, so every episode decodes correctly
        if (temps.Count > 0 && !S.StopReq)
        {
            S.Add("Preparing the episodes for joining...");
            string bsf = v.Length > 0 && v[0] == "h264" ? "h264_mp4toannexb" : "hevc_mp4toannexb";
            StringBuilder tl = new StringBuilder();
            for (int i = 0; i < uses.Count && !S.StopReq; i++)
            {
                string name = System.IO.Path.GetFileName(uses[i]);
                string ts = System.IO.Path.Combine(dir, "_join " + i + ".ts");
                temps.Add(ts);
                if (Run(FF, "-nostdin -hide_banner -v error -y -i " + Q(uses[i]) +
                            " -map 0:v:0 -map 0:a:0 -c copy -bsf:v " + bsf + " -f mpegts " + Q(ts)) != 0) { S.Add("Could not prepare " + name + "."); }
                tl.Append("file '" + System.IO.Path.GetFileName(ts).Replace("'", "'\\''") + "'\n");
            }
            sb = tl;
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
            Engine.Start(true, true, true, 2);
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
                                 int.Parse(Get(q, "workers", "2"), IC));
                Thread.Sleep(300);
                SendJson(ns); return;
            }
            if (method == "POST" && path == "/api/stop") { Engine.RequestStop(); Thread.Sleep(500); SendJson(ns); return; }
            if (method == "POST" && path == "/api/open")
            {
                string d = File.Exists(S.Joined) ? System.IO.Path.GetDirectoryName(S.Joined) : (Directory.Exists(S.OutDir) ? S.OutDir : S.Folder);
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
              .Append(",\"workers\":").Append(S.Workers).Append("}");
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
        "IC50b2cgaW5wdXQ6ZGlzYWJsZWQrc3Bhbi5ib3h7b3BhY2l0eTouNX0KICAuc3BlZWR7ZGlzcGxheTpmbGV4O2FsaWduLWl0ZW1zOmNlbnRlcjtnYXA6MTBw" +
        "eDttYXJnaW4tbGVmdDphdXRvfQogIC5zZWd7ZGlzcGxheTpmbGV4O2JhY2tncm91bmQ6dmFyKC0tYmcpO2JvcmRlci1yYWRpdXM6MTBweDtwYWRkaW5nOjNw" +
        "eH0KICAuc2VnIGJ1dHRvbnt3aWR0aDozNHB4O2hlaWdodDoyOHB4O2JvcmRlci1yYWRpdXM6OHB4O2ZvbnQtd2VpZ2h0OjcwMDtjb2xvcjp2YXIoLS1kaW0p" +
        "fQogIC5zZWcgYnV0dG9uW2FyaWEtcHJlc3NlZD0idHJ1ZSJde2JhY2tncm91bmQ6dmFyKC0tY2FyZDIpO2NvbG9yOnZhcigtLXRleHQpO2JveC1zaGFkb3c6" +
        "MCAwIDAgMXB4IHZhcigtLWxpbmUpfQoKICAvKiBoZXJvICovCiAgLmhlcm97bWFyZ2luLXRvcDoyMnB4O3BhZGRpbmc6MjZweCAyNnB4IDI0cHh9CiAgLmxp" +
        "bmV7Zm9udC1zaXplOjI0cHg7Zm9udC13ZWlnaHQ6ODAwO2xpbmUtaGVpZ2h0OjEuMzU7bWFyZ2luOjAgMCAxOHB4O21pbi1oZWlnaHQ6MS4zNWVtfQogIC5n" +
        "YXVnZS1yb3d7ZGlzcGxheTpmbGV4O2FsaWduLWl0ZW1zOmNlbnRlcjtnYXA6MTZweH0KICAuYmFye2ZsZXg6MTtoZWlnaHQ6MTJweDtib3JkZXItcmFkaXVz" +
        "OjEycHg7YmFja2dyb3VuZDp2YXIoLS10cmFjayk7b3ZlcmZsb3c6aGlkZGVufQogIC5iYXI+aXtkaXNwbGF5OmJsb2NrO2hlaWdodDoxMDAlO3dpZHRoOjA7" +
        "Ym9yZGVyLXJhZGl1czoxMnB4O2JhY2tncm91bmQ6dmFyKC0tYWNjZW50KTt0cmFuc2l0aW9uOndpZHRoIC44cyBlYXNlfQogIC5wY3R7Zm9udC1zaXplOjIw" +
        "cHg7Zm9udC13ZWlnaHQ6ODAwO21pbi13aWR0aDozLjJlbTt0ZXh0LWFsaWduOnJpZ2h0fQogIC5tZXRhe2Rpc3BsYXk6ZmxleDtmbGV4LXdyYXA6d3JhcDtn" +
        "YXA6NnB4IDIycHg7Y29sb3I6dmFyKC0tZGltKTttYXJnaW4tdG9wOjEycHh9CiAgLm1ldGEgYntjb2xvcjp2YXIoLS10ZXh0KTtmb250LXdlaWdodDo3MDB9" +
        "CiAgLnN0ZXBze2Rpc3BsYXk6ZmxleDtnYXA6OHB4O2ZsZXgtd3JhcDp3cmFwO21hcmdpbjoyMHB4IDAgMDtwYWRkaW5nOjA7bGlzdC1zdHlsZTpub25lfQog" +
        "IC5zdGVwcyBsaXtkaXNwbGF5OmZsZXg7YWxpZ24taXRlbXM6Y2VudGVyO2dhcDo4cHg7cGFkZGluZzo1cHggMTNweCA1cHggNnB4O2JvcmRlci1yYWRpdXM6" +
        "OTk5cHg7YmFja2dyb3VuZDp2YXIoLS1iZyk7Y29sb3I6dmFyKC0tZGltKTtmb250LXNpemU6MTRweH0KICAuc3RlcHMgbGkgYntkaXNwbGF5OmlubGluZS1n" +
        "cmlkO3BsYWNlLWl0ZW1zOmNlbnRlcjt3aWR0aDoyMnB4O2hlaWdodDoyMnB4O2JvcmRlci1yYWRpdXM6NTAlO2JhY2tncm91bmQ6dmFyKC0tdHJhY2spO2Nv" +
        "bG9yOnZhcigtLXRleHQpO2ZvbnQtc2l6ZToxMnB4fQogIC5zdGVwcyBsaS5ub3d7YmFja2dyb3VuZDp2YXIoLS1jYXJkMik7Y29sb3I6dmFyKC0tdGV4dCk7" +
        "Ym94LXNoYWRvdzowIDAgMCAxcHggdmFyKC0tYWNjZW50KX0KICAuc3RlcHMgbGkubm93IGJ7YmFja2dyb3VuZDp2YXIoLS1hY2NlbnQpO2NvbG9yOnZhcigt" +
        "LWFjY2VudC1pbmspfQogIC5zdGVwcyBsaS5kb25le2NvbG9yOnZhcigtLW9rKX0KICAuc3RlcHMgbGkuZG9uZSBie2JhY2tncm91bmQ6dmFyKC0tb2spO2Nv" +
        "bG9yOnZhcigtLWFjY2VudC1pbmspfQogIC5zdGVwbm90ZXtjb2xvcjp2YXIoLS1kaW0pO2ZvbnQtc2l6ZToxNHB4O21hcmdpbjoxMHB4IDAgMDttYXgtd2lk" +
        "dGg6NjRjaH0KICAuYWN0aW9uc3tkaXNwbGF5OmZsZXg7Z2FwOjEycHg7bWFyZ2luLXRvcDoyMnB4O2ZsZXgtd3JhcDp3cmFwO2FsaWduLWl0ZW1zOmNlbnRl" +
        "cn0KICAuYnRuLW1haW57YmFja2dyb3VuZDp2YXIoLS1hY2NlbnQpO2NvbG9yOnZhcigtLWFjY2VudC1pbmspO2ZvbnQtc2l6ZToxNnB4O2ZvbnQtd2VpZ2h0" +
        "OjgwMDtwYWRkaW5nOjExcHggMzBweDt0cmFuc2l0aW9uOmZpbHRlciAuMTVzfQogIC5idG4tbWFpbjpob3Zlcjpub3QoOmRpc2FibGVkKXtmaWx0ZXI6YnJp" +
        "Z2h0bmVzcygxLjA4KX0KICAuYnRuLXN0b3B7YmFja2dyb3VuZDp2YXIoLS1jYXJkMik7Y29sb3I6dmFyKC0tdGV4dCk7Ym94LXNoYWRvdzppbnNldCAwIDAg" +
        "MCAxLjVweCB2YXIoLS1jdXQpfQogIC5idG4tc29mdHtib3JkZXI6MS41cHggc29saWQgdmFyKC0tbGluZSk7cGFkZGluZzo5cHggMThweDtmb250LXdlaWdo" +
        "dDo3MDB9CiAgLmJ0bi1zb2Z0OmhvdmVye2JhY2tncm91bmQ6dmFyKC0tY2FyZDIpfQoKICAvKiBlcGlzb2RlcyAqLwogIC5lcHMtaGVhZHtkaXNwbGF5OmZs" +
        "ZXg7anVzdGlmeS1jb250ZW50OnNwYWNlLWJldHdlZW47YWxpZ24taXRlbXM6ZmxleC1lbmQ7bWFyZ2luOjQwcHggMCAxMnB4O2dhcDoxMnB4O2ZsZXgtd3Jh" +
        "cDp3cmFwfQogIC5lcHMtaGVhZCBoMntmb250LXNpemU6MjBweDtmb250LXdlaWdodDo4MDA7bWFyZ2luOjB9CiAgLmxlZ2VuZHtkaXNwbGF5OmZsZXg7Z2Fw" +
        "OjE2cHg7Y29sb3I6dmFyKC0tZGltKTtmb250LXNpemU6MTNweH0KICAubGVnZW5kIGl7ZGlzcGxheTppbmxpbmUtYmxvY2s7d2lkdGg6MThweDtoZWlnaHQ6" +
        "OXB4O2JvcmRlci1yYWRpdXM6NXB4O3ZlcnRpY2FsLWFsaWduOm1pZGRsZTttYXJnaW4tcmlnaHQ6NnB4fQogIC5sZy1rZWVwe2JhY2tncm91bmQ6dmFyKC0t" +
        "YWNjZW50KX0KICAubGctY3V0e2JhY2tncm91bmQ6cmVwZWF0aW5nLWxpbmVhci1ncmFkaWVudCgxMzVkZWcsdmFyKC0tY3V0KSAwIDJweCx0cmFuc3BhcmVu" +
        "dCAycHggNXB4KTtib3gtc2hhZG93Omluc2V0IDAgMCAwIDFweCB2YXIoLS1jdXQpfQogIC5lcGxpc3R7ZGlzcGxheTpncmlkO2dhcDo4cHh9CiAgLmVwe2Rp" +
        "c3BsYXk6Z3JpZDtncmlkLXRlbXBsYXRlLWNvbHVtbnM6NjRweCAxZnIgMTcwcHg7Z2FwOjJweCAxNnB4O2FsaWduLWl0ZW1zOmNlbnRlcjtwYWRkaW5nOjEy" +
        "cHggMThweCAxMnB4IDEwcHg7CiAgICAgIGJhY2tncm91bmQ6dmFyKC0tY2FyZCk7Ym9yZGVyOjFweCBzb2xpZCB2YXIoLS1saW5lKTtib3JkZXItcmFkaXVz" +
        "OjEycHh9CiAgLmVwLmlzLW5vd3tiYWNrZ3JvdW5kOnZhcigtLWNhcmQyKTtib3JkZXItY29sb3I6IzRBNTU3Nn0KICAuZXAgLm51bXtncmlkLXJvdzoxLzM7" +
        "Zm9udC1zaXplOjI2cHg7Zm9udC13ZWlnaHQ6ODAwO2xpbmUtaGVpZ2h0OjE7dGV4dC1hbGlnbjpjZW50ZXI7Y29sb3I6dmFyKC0tZGltKX0KICAuZXAuaXMt" +
        "bm93IC5udW17Y29sb3I6dmFyKC0tYWNjZW50KX0KICAuZXAuaXMtb2sgLm51bXtjb2xvcjp2YXIoLS10ZXh0KX0KICAuZXAgLnN0e2ZvbnQtc2l6ZToxMy41" +
        "cHg7Y29sb3I6dmFyKC0tZGltKTt0ZXh0LWFsaWduOnJpZ2h0fQogIC5lcCAuc3Qub2t7Y29sb3I6dmFyKC0tb2spO2ZvbnQtd2VpZ2h0OjcwMH0KICAuZXAg" +
        "LnN0LmJhZHtjb2xvcjp2YXIoLS13YXJuKTtmb250LXdlaWdodDo3MDB9CiAgLmVwIC5zdC5ub3d7Y29sb3I6dmFyKC0tYWNjZW50KTtmb250LXdlaWdodDo3" +
        "MDB9CiAgLnN0cmlwe3Bvc2l0aW9uOnJlbGF0aXZlO2hlaWdodDo5cHg7Ym9yZGVyLXJhZGl1czo5cHg7YmFja2dyb3VuZDp2YXIoLS1iZyk7b3ZlcmZsb3c6" +
        "aGlkZGVufQogIC5zdHJpcCAuc2VnLWtlZXB7cG9zaXRpb246YWJzb2x1dGU7dG9wOjA7Ym90dG9tOjA7YmFja2dyb3VuZDp2YXIoLS10cmFjayl9CiAgLnN0" +
        "cmlwIC5zZWcta2VlcD5pe3Bvc2l0aW9uOmFic29sdXRlO3RvcDowO2JvdHRvbTowO2xlZnQ6MDtiYWNrZ3JvdW5kOnZhcigtLWFjY2VudCk7dHJhbnNpdGlv" +
        "bjp3aWR0aCAuOHMgZWFzZX0KICAuc3RyaXAgLnNlZy1jdXR7cG9zaXRpb246YWJzb2x1dGU7dG9wOjA7Ym90dG9tOjA7YmFja2dyb3VuZDpyZXBlYXRpbmct" +
        "bGluZWFyLWdyYWRpZW50KDEzNWRlZyx2YXIoLS1jdXQpIDAgMnB4LHJnYmEoMjAxLDEzOSwxNTIsLjE1KSAycHggNXB4KX0KICAuZXAgLnRpbWVze2dyaWQt" +
        "Y29sdW1uOjIvNDtmb250LXNpemU6MTIuNXB4O2NvbG9yOnZhcigtLWRpbSk7ZGlzcGxheTpmbGV4O2dhcDoxNHB4O2ZsZXgtd3JhcDp3cmFwfQogIC5lbXB0" +
        "eS1lcHN7Y29sb3I6dmFyKC0tZGltKTtwYWRkaW5nOjIycHggMjBweDtib3JkZXI6MS41cHggZGFzaGVkIHZhcigtLWxpbmUpO2JvcmRlci1yYWRpdXM6MTJw" +
        "eDttYXJnaW46MH0KCiAgZGV0YWlsc3ttYXJnaW4tdG9wOjM2cHh9CiAgc3VtbWFyeXtjdXJzb3I6cG9pbnRlcjtjb2xvcjp2YXIoLS1kaW0pO2ZvbnQtd2Vp" +
        "Z2h0OjYwMH0KICBwcmV7YmFja2dyb3VuZDojMTgxQTI3O2JvcmRlcjoxcHggc29saWQgdmFyKC0tbGluZSk7Ym9yZGVyLXJhZGl1czoxMHB4O3BhZGRpbmc6" +
        "MTJweDtmb250LXNpemU6MTJweDtjb2xvcjojQjlCQkNGOwogICAgICBtYXgtaGVpZ2h0OjI2MHB4O292ZXJmbG93OmF1dG87d2hpdGUtc3BhY2U6cHJlLXdy" +
        "YXA7bWFyZ2luOjEwcHggMCAwO2ZvbnQtZmFtaWx5OkNvbnNvbGFzLG1vbm9zcGFjZX0KICAuZ29uZXtwb3NpdGlvbjpmaXhlZDtpbnNldDphdXRvIDIwcHgg" +
        "MjBweCAyMHB4O2JhY2tncm91bmQ6dmFyKC0tY2FyZDIpO2NvbG9yOnZhcigtLXRleHQpO2JvcmRlcjoxcHggc29saWQgdmFyKC0td2Fybik7CiAgICAgICAg" +
        "Ym9yZGVyLXJhZGl1czoxMnB4O3BhZGRpbmc6MTRweCAxOHB4O2ZvbnQtd2VpZ2h0OjYwMDtkaXNwbGF5Om5vbmV9CiAgQG1lZGlhIChtYXgtd2lkdGg6NjQw" +
        "cHgpewogICAgaDF7Zm9udC1zaXplOjMycHh9CiAgICBib2R5OjpiZWZvcmV7ZGlzcGxheTpub25lfQogICAgLmVwe2dyaWQtdGVtcGxhdGUtY29sdW1uczo0" +
        "OHB4IDFmcn0KICAgIC5lcCAubnVte2ZvbnQtc2l6ZToyMnB4fQogICAgLmVwIC5zdHtncmlkLWNvbHVtbjoyLzM7dGV4dC1hbGlnbjpsZWZ0fQogICAgLmVw" +
        "IC50aW1lc3tncmlkLWNvbHVtbjoxLy0xfQogICAgLnNwZWVke21hcmdpbi1sZWZ0OjB9CiAgfQogIEBtZWRpYSAocHJlZmVycy1yZWR1Y2VkLW1vdGlvbjpy" +
        "ZWR1Y2Upeyp7dHJhbnNpdGlvbjpub25lIWltcG9ydGFudH19Cjwvc3R5bGU+CjwvaGVhZD4KPGJvZHk+CjxtYWluIGNsYXNzPSJ3cmFwIj4KICA8aGVhZGVy" +
        "PgogICAgPGgxPkVwaXNvZGUgU3R1ZGlvPC9oMT4KICAgIDxwIGNsYXNzPSJzdWIiPkN1dHMgdGhlIG9wZW5pbmcgYW5kIGVuZGluZywgdXBzY2FsZXMgZXZl" +
        "cnkgZXBpc29kZSB0byAxNDQwcCB3aXRoIEFJLCBhbmQgam9pbnMgdGhlbSBpbnRvIG9uZSB2aWRlbyBpbiBvcmRlci4gU3RvcCBhbnl0aW1lOyBpdCBwaWNr" +
        "cyB1cCB3aGVyZSBpdCBsZWZ0IG9mZi48L3A+CiAgPC9oZWFkZXI+CgogIDxzZWN0aW9uIGNsYXNzPSJjYXJkIHNldHVwIiBhcmlhLWxhYmVsPSJTZXR0aW5n" +
        "cyI+CiAgICA8ZGl2IGNsYXNzPSJmb2xkZXIiPgogICAgICA8ZGl2PjxzcGFuIGNsYXNzPSJsYWIiPkVwaXNvZGVzIGZvbGRlcjwvc3Bhbj48ZGl2IGlkPSJw" +
        "YXRoIiBjbGFzcz0icGF0aCBlbXB0eSI+Tm8gZm9sZGVyIGNob3NlbjwvZGl2PjwvZGl2PgogICAgICA8YnV0dG9uIGlkPSJwaWNrIiBjbGFzcz0iYnRuLWxp" +
        "bmUiPkNob29zZSBmb2xkZXI8L2J1dHRvbj4KICAgIDwvZGl2PgogICAgPGRpdiBjbGFzcz0ib3B0cyI+CiAgICAgIDxsYWJlbCBjbGFzcz0idG9nIj48aW5w" +
        "dXQgdHlwZT0iY2hlY2tib3giIGlkPSJvLW9wIiBjaGVja2VkPjxzcGFuIGNsYXNzPSJib3giPjwvc3Bhbj5DdXQgb3BlbmluZzwvbGFiZWw+CiAgICAgIDxs" +
        "YWJlbCBjbGFzcz0idG9nIj48aW5wdXQgdHlwZT0iY2hlY2tib3giIGlkPSJvLWVkIiBjaGVja2VkPjxzcGFuIGNsYXNzPSJib3giPjwvc3Bhbj5DdXQgZW5k" +
        "aW5nICZhbXA7IGFmdGVyPC9sYWJlbD4KICAgICAgPGxhYmVsIGNsYXNzPSJ0b2ciPjxpbnB1dCB0eXBlPSJjaGVja2JveCIgaWQ9Im8tam9pbiIgY2hlY2tl" +
        "ZD48c3BhbiBjbGFzcz0iYm94Ij48L3NwYW4+Sm9pbiBpbnRvIG9uZSB2aWRlbzwvbGFiZWw+CiAgICAgIDxkaXYgY2xhc3M9InNwZWVkIj4KICAgICAgICA8" +
        "c3Bhbj5QYXJ0cyBhdCBvbmNlPC9zcGFuPgogICAgICAgIDxkaXYgY2xhc3M9InNlZyIgcm9sZT0iZ3JvdXAiIGFyaWEtbGFiZWw9IlBhcnRzIGF0IG9uY2Ui" +
        "PgogICAgICAgICAgPGJ1dHRvbiBkYXRhLXc9IjEiIGFyaWEtcHJlc3NlZD0iZmFsc2UiPjE8L2J1dHRvbj4KICAgICAgICAgIDxidXR0b24gZGF0YS13PSIy" +
        "IiBhcmlhLXByZXNzZWQ9InRydWUiPjI8L2J1dHRvbj4KICAgICAgICAgIDxidXR0b24gZGF0YS13PSIzIiBhcmlhLXByZXNzZWQ9ImZhbHNlIj4zPC9idXR0" +
        "b24+CiAgICAgICAgPC9kaXY+CiAgICAgIDwvZGl2PgogICAgPC9kaXY+CiAgPC9zZWN0aW9uPgoKICA8c2VjdGlvbiBjbGFzcz0iY2FyZCBoZXJvIiBhcmlh" +
        "LWxpdmU9InBvbGl0ZSI+CiAgICA8cCBpZD0ibGluZSIgY2xhc3M9ImxpbmUiPkNob29zZSB5b3VyIGVwaXNvZGVzIGZvbGRlciB0byBiZWdpbjwvcD4KICAg" +
        "IDxkaXYgY2xhc3M9ImdhdWdlLXJvdyI+CiAgICAgIDxkaXYgY2xhc3M9ImJhciIgcm9sZT0icHJvZ3Jlc3NiYXIiIGFyaWEtbGFiZWw9Ik92ZXJhbGwgcHJv" +
        "Z3Jlc3MiIGFyaWEtdmFsdWVtaW49IjAiIGFyaWEtdmFsdWVtYXg9IjEwMCIgaWQ9ImdhdWdlIj48aSBpZD0ib2JhciI+PC9pPjwvZGl2PgogICAgICA8ZGl2" +
        "IGNsYXNzPSJwY3QiIGlkPSJwY3QiPjAlPC9kaXY+CiAgICA8L2Rpdj4KICAgIDxkaXYgY2xhc3M9Im1ldGEiIGlkPSJtZXRhIj48L2Rpdj4KICAgIDxvbCBj" +
        "bGFzcz0ic3RlcHMiIGlkPSJzdGVwcyIgaGlkZGVuPgogICAgICA8bGk+PGI+MTwvYj5DdXQgJmFtcDsgcHJlcGFyZTwvbGk+CiAgICAgIDxsaT48Yj4yPC9i" +
        "PlNwbGl0IGludG8gcGFydHM8L2xpPgogICAgICA8bGk+PGI+MzwvYj5VcHNjYWxlPC9saT4KICAgICAgPGxpPjxiPjQ8L2I+QXNzZW1ibGUgJmFtcDsgc2F2" +
        "ZTwvbGk+CiAgICA8L29sPgogICAgPHAgY2xhc3M9InN0ZXBub3RlIiBpZD0ic3RlcG5vdGUiPjwvcD4KICAgIDxkaXYgY2xhc3M9ImFjdGlvbnMiPgogICAg" +
        "ICA8YnV0dG9uIGlkPSJnbyIgY2xhc3M9ImJ0bi1tYWluIiBkaXNhYmxlZD5TdGFydDwvYnV0dG9uPgogICAgICA8YnV0dG9uIGlkPSJwbGF5IiBjbGFzcz0i" +
        "YnRuLXNvZnQiIGhpZGRlbj5QbGF5IHZpZGVvPC9idXR0b24+CiAgICAgIDxidXR0b24gaWQ9Im9wZW4iIGNsYXNzPSJidG4tc29mdCIgaGlkZGVuPk9wZW4g" +
        "Zm9sZGVyPC9idXR0b24+CiAgICA8L2Rpdj4KICA8L3NlY3Rpb24+CgogIDxkaXYgY2xhc3M9ImVwcy1oZWFkIj4KICAgIDxoMj5FcGlzb2RlczwvaDI+CiAg" +
        "ICA8ZGl2IGNsYXNzPSJsZWdlbmQiPjxzcGFuPjxpIGNsYXNzPSJsZy1rZWVwIj48L2k+S2VwdDwvc3Bhbj48c3Bhbj48aSBjbGFzcz0ibGctY3V0Ij48L2k+" +
        "Q3V0PC9zcGFuPjwvZGl2PgogIDwvZGl2PgogIDxzZWN0aW9uIGlkPSJlcHMiIGNsYXNzPSJlcGxpc3QiPjxwIGNsYXNzPSJlbXB0eS1lcHMiPllvdXIgZXBp" +
        "c29kZXMgd2lsbCBzaG93IHVwIGhlcmUgb25jZSB5b3UgY2hvb3NlIGEgZm9sZGVyLjwvcD48L3NlY3Rpb24+CgogIDxkZXRhaWxzPjxzdW1tYXJ5PkRldGFp" +
        "bHM8L3N1bW1hcnk+PHByZSBpZD0ibG9nIj48L3ByZT48L2RldGFpbHM+CjwvbWFpbj4KPGRpdiBjbGFzcz0iZ29uZSIgaWQ9ImdvbmUiPlRoZSB0b29sIGlz" +
        "IGNsb3NlZC4gUnVuIHRoZSB0b29sIGZpbGUgYWdhaW4gdG8gY29udGludWUuPC9kaXY+Cgo8c2NyaXB0Pgpjb25zdCAkID0gcyA9PiBkb2N1bWVudC5xdWVy" +
        "eVNlbGVjdG9yKHMpOwpsZXQgUyA9IG51bGwsIHdvcmtlcnMgPSAyLCBidXN5ID0gZmFsc2U7Cgpjb25zdCBTVCA9IHsKICB3YWl0aW5nOiAgWyJXYWl0aW5n" +
        "IiwgIiJdLAogIGxpc3RlbmluZzpbIkxpc3RlbmluZyIsICJub3ciXSwKICBwcmVwOiAgICAgWyJDdXR0aW5nICYgcHJlcGFyaW5nIiwgIm5vdyJdLAogIHNw" +
        "bGl0OiAgICBbIlNwbGl0dGluZyIsICJub3ciXSwKICB1cHNjYWxlOiAgWyJVcHNjYWxpbmciLCAibm93Il0sCiAgYXNzZW1ibGU6IFsiQXNzZW1ibGluZyIs" +
        "ICJub3ciXSwKICBkb25lOiAgICAgWyJSZWFkeSIsICJvayJdLAogIGZhaWxlZDogICBbIkZhaWxlZCIsICJiYWQiXSwKICBzdG9wcGVkOiAgWyJQYXVzZWQi" +
        "LCAiIl0KfTsKCmZ1bmN0aW9uIGZtdCh0KXsgaWYodD09bnVsbHx8dDwwKSByZXR1cm4gIi0tIjsgY29uc3QgbT1NYXRoLmZsb29yKHQvNjApLCBzPU1hdGgu" +
        "Zmxvb3IodCU2MCk7IHJldHVybiBtKyI6IitTdHJpbmcocykucGFkU3RhcnQoMiwiMCIpOyB9CmZ1bmN0aW9uIG1pbnMobSl7IGlmKG09PW51bGx8fG08MCkg" +
        "cmV0dXJuIG51bGw7IGlmKG08NjApIHJldHVybiBNYXRoLmNlaWwobSkrIiBtaW4iOyBjb25zdCBoPU1hdGguZmxvb3IobS82MCksIHI9TWF0aC5yb3VuZCht" +
        "JTYwKTsgcmV0dXJuIGgrIiBoIisocj8iICIrcisiIG1pbiI6IiIpOyB9CmZ1bmN0aW9uIGVwTnVtKG4peyBjb25zdCBtPW4ubWF0Y2goLy1ccyooXGQrKS8p" +
        "OyByZXR1cm4gbT8gbVsxXSA6IG4ucmVwbGFjZSgvXC5bXi5dKyQvLCIiKTsgfQpmdW5jdGlvbiBlc2Mocyl7IHJldHVybiBTdHJpbmcocykucmVwbGFjZSgv" +
        "WyY8PiJdL2csYz0+KHsiJiI6IiZhbXA7IiwiPCI6IiZsdDsiLCI+IjoiJmd0OyIsJyInOiImcXVvdDsifVtjXSkpOyB9Cgphc3luYyBmdW5jdGlvbiBhcGko" +
        "cGF0aCwgYm9keSl7CiAgY29uc3QgciA9IGF3YWl0IGZldGNoKHBhdGgsIHttZXRob2Q6IGJvZHk9PT11bmRlZmluZWQ/IkdFVCI6IlBPU1QiLCBib2R5OiBi" +
        "b2R5PT09dW5kZWZpbmVkP3VuZGVmaW5lZDpib2R5fSk7CiAgcmV0dXJuIHIuanNvbigpOwp9CgpmdW5jdGlvbiBzdHJpcChlKXsKICBjb25zdCBkID0gZS5k" +
        "dXI+MCA/IGUuZHVyIDogMSwgcGN0ID0geCA9PiAoeC9kKjEwMCk7CiAgY29uc3Qgc2VncyA9IFtdOwogIGNvbnN0IG9wUyA9IGUub3AgPyBlLm9wWzBdIDog" +
        "LTEsIG9wRSA9IGUub3AgPyBlLm9wWzFdIDogLTEsIGVkUyA9IGUuZWQhPW51bGwgPyBlLmVkIDogLTE7CiAgbGV0IHQgPSAwOwogIGlmKG9wUz49MCl7IHNl" +
        "Z3MucHVzaChbMCxvcFMsImsiXSk7IHNlZ3MucHVzaChbb3BTLG9wRSwiYyJdKTsgdD1vcEU7IH0KICBpZihlZFM+PTApeyBzZWdzLnB1c2goW3QsZWRTLCJr" +
        "Il0pOyBzZWdzLnB1c2goW2VkUyxkLCJjIl0pOyB9IGVsc2Ugc2Vncy5wdXNoKFt0LGQsImsiXSk7CiAgY29uc3Qga2VwdCA9IHNlZ3MuZmlsdGVyKHM9PnNb" +
        "Ml09PT0iayIpLnJlZHVjZSgoYSxzKT0+YSsoc1sxXS1zWzBdKSwwKSB8fCAxOwogIGxldCBsZWZ0ID0gKGUuc3RhdHVzPT09ImRvbmUiPzE6KGUucHx8MCkp" +
        "KmtlcHQsIGh0bWwgPSAiIjsKICBmb3IoY29uc3QgW2EsYixrXSBvZiBzZWdzKXsKICAgIGlmKGI8PWEpIGNvbnRpbnVlOwogICAgY29uc3Qgc3R5bGUgPSBg" +
        "bGVmdDoke3BjdChhKX0lO3dpZHRoOiR7cGN0KGItYSl9JWA7CiAgICBpZihrPT09ImMiKSBodG1sICs9IGA8ZGl2IGNsYXNzPSJzZWctY3V0IiBzdHlsZT0i" +
        "JHtzdHlsZX0iPjwvZGl2PmA7CiAgICBlbHNlIHsgY29uc3QgbGVuPWItYSwgZj1NYXRoLm1heCgwLE1hdGgubWluKGxlbixsZWZ0KSk7IGxlZnQtPWY7CiAg" +
        "ICAgICAgICAgaHRtbCArPSBgPGRpdiBjbGFzcz0ic2VnLWtlZXAiIHN0eWxlPSIke3N0eWxlfSI+PGkgc3R5bGU9IndpZHRoOiR7Zi9sZW4qMTAwfSUiPjwv" +
        "aT48L2Rpdj5gOyB9CiAgfQogIHJldHVybiBgPGRpdiBjbGFzcz0ic3RyaXAiIGFyaWEtaGlkZGVuPSJ0cnVlIj4ke2h0bWx9PC9kaXY+YDsKfQoKZnVuY3Rp" +
        "b24gcmVuZGVyKCl7CiAgaWYoIVMpIHJldHVybjsKICBjb25zdCBydW5uaW5nID0gUy5ydW5uaW5nOwogICQoIiNwYXRoIikudGV4dENvbnRlbnQgPSBTLmZv" +
        "bGRlciB8fCAiTm8gZm9sZGVyIGNob3NlbiI7CiAgJCgiI3BhdGgiKS5jbGFzc0xpc3QudG9nZ2xlKCJlbXB0eSIsICFTLmZvbGRlcik7CiAgJCgiI3BpY2si" +
        "KS5kaXNhYmxlZCA9IHJ1bm5pbmc7CiAgZm9yKGNvbnN0IGlkIG9mIFsiI28tb3AiLCIjby1lZCIsIiNvLWpvaW4iXSkgJChpZCkuZGlzYWJsZWQgPSBydW5u" +
        "aW5nOwogIGRvY3VtZW50LnF1ZXJ5U2VsZWN0b3JBbGwoIi5zZWcgYnV0dG9uIikuZm9yRWFjaChiPT57IGIuZGlzYWJsZWQgPSBydW5uaW5nOwogICAgYi5z" +
        "ZXRBdHRyaWJ1dGUoImFyaWEtcHJlc3NlZCIsIFN0cmluZygrYi5kYXRhc2V0LncgPT09IChydW5uaW5nID8gUy5vcHRzLndvcmtlcnMgOiB3b3JrZXJzKSkp" +
        "OyB9KTsKICBpZihydW5uaW5nKXsgJCgiI28tb3AiKS5jaGVja2VkPVMub3B0cy5jdXRvcDsgJCgiI28tZWQiKS5jaGVja2VkPVMub3B0cy5jdXRlZDsgJCgi" +
        "I28tam9pbiIpLmNoZWNrZWQ9Uy5vcHRzLmpvaW47IH0KCiAgY29uc3QgbiA9IFMuZXBzLmxlbmd0aCwgZG9uZSA9IFMuZXBzLmZpbHRlcihlPT5lLnN0YXR1" +
        "cz09PSJkb25lIikubGVuZ3RoOwogIGNvbnN0IGN1ciA9IFMuZXBzLmZpbmRJbmRleChlPT5TVFtlLnN0YXR1c10gJiYgU1RbZS5zdGF0dXNdWzFdPT09Im5v" +
        "dyIpOwogIGxldCBsaW5lOwogIHN3aXRjaChTLnBoYXNlKXsKICAgIGNhc2UgImFuYWx5emluZyI6IGxpbmUgPSAiRmluZGluZyB0aGUgb3BlbmluZyBhbmQg" +
        "ZW5kaW5nIGluIGVhY2ggZXBpc29kZSI7IGJyZWFrOwogICAgY2FzZSAid29ya2luZyI6ICAgbGluZSA9IGN1cj49MCA/IGBFcGlzb2RlICR7ZXBOdW0oUy5l" +
        "cHNbY3VyXS5uYW1lKX0gwrcgJHtTVFtTLmVwc1tjdXJdLnN0YXR1c11bMF19YCA6IGAke2RvbmV9IG9mICR7bn0gcmVhZHlgOyBicmVhazsKICAgIGNhc2Ug" +
        "ImpvaW5pbmciOiAgIGxpbmUgPSAiSm9pbmluZyBldmVyeXRoaW5nIGludG8gb25lIHZpZGVvIjsgYnJlYWs7CiAgICBjYXNlICJkb25lIjogICAgICBsaW5l" +
        "ID0gUy5qb2luZWQgPyAiQWxsIGRvbmUuIEV2ZXJ5IGVwaXNvZGUgaXMgaW4gb25lIHZpZGVvIiA6IGBBbGwgZG9uZS4gJHtkb25lfSBvZiAke259IHJlYWR5" +
        "YDsgYnJlYWs7CiAgICBjYXNlICJzdG9wcGVkIjogICBsaW5lID0gIlBhdXNlZC4gUHJlc3MgQ29udGludWUgdG8gcGljayB1cCB3aGVyZSBpdCBsZWZ0IG9m" +
        "ZiI7IGJyZWFrOwogICAgY2FzZSAiZXJyb3IiOiAgICAgbGluZSA9IChTLm1zZyAmJiBTLm1zZyE9PSJmYWlsZWQiKSA/IFMubXNnIDogIlNvbWV0aGluZyB3" +
        "ZW50IHdyb25nLiBDaGVjayBEZXRhaWxzIGJlbG93IjsgYnJlYWs7CiAgICBkZWZhdWx0OiAgICAgICAgICBsaW5lID0gIVMuZm9sZGVyID8gIkNob29zZSB5" +
        "b3VyIGVwaXNvZGVzIGZvbGRlciB0byBiZWdpbiIKICAgICAgICAgICAgICAgICAgICAgICAgIDogbj09PTAgPyAiTm8gZXBpc29kZXMgZm91bmQgaW4gdGhp" +
        "cyBmb2xkZXIiCiAgICAgICAgICAgICAgICAgICAgICAgICA6IG49PT0xID8gIk9ubHkgb25lIGVwaXNvZGUuIEN1dHRpbmcgbmVlZHMgdHdvIG9yIG1vcmUg" +
        "ZnJvbSB0aGUgc2FtZSBhcmMiCiAgICAgICAgICAgICAgICAgICAgICAgICA6IGAke259IGVwaXNvZGVzIHJlYWR5IHRvIGdvYDsKICB9CiAgJCgiI2xpbmUi" +
        "KS50ZXh0Q29udGVudCA9IGxpbmU7CiAgY29uc3QgdG90YWxQID0gUy5waGFzZT09PSJkb25lIiA/IDEgOiAobiA/IFMuZXBzLnJlZHVjZSgoYSxlKT0+YSso" +
        "ZS5zdGF0dXM9PT0iZG9uZSI/MTooZS5wfHwwKSksMCkvbiA6IDApOwogIGNvbnN0IHBjID0gTWF0aC5mbG9vcih0b3RhbFAqMTAwKTsKICAkKCIjb2JhciIp" +
        "LnN0eWxlLndpZHRoID0gKHRvdGFsUCoxMDApKyIlIjsKICAkKCIjcGN0IikudGV4dENvbnRlbnQgPSBwYysiJSI7CiAgJCgiI2dhdWdlIikuc2V0QXR0cmli" +
        "dXRlKCJhcmlhLXZhbHVlbm93IiwgcGMpOwoKICBjb25zdCBtZXRhID0gW107CiAgaWYocnVubmluZyAmJiBtaW5zKFMuZXRhKSkgbWV0YS5wdXNoKGBBYm91" +
        "dCA8Yj4ke21pbnMoUy5ldGEpfTwvYj4gbGVmdCR7Uy5ndWVzcyA/ICIgKGZpcnN0IGd1ZXNzLCBnZXRzIHNoYXJwZXIgYWZ0ZXIgYSBmZXcgcGFydHMpIiA6" +
        "ICIifWApOwogIGlmKHJ1bm5pbmcgJiYgUy5lbGFwc2VkPjYwKSBtZXRhLnB1c2goYFJ1bm5pbmcgZm9yIDxiPiR7bWlucyhTLmVsYXBzZWQvNjApfTwvYj5g" +
        "KTsKICBpZihydW5uaW5nICYmIFMuZnBzPjApIG1ldGEucHVzaChgPGI+JHtTLmZwcy50b0ZpeGVkKDEpfTwvYj4gZnJhbWVzL3NgKTsKICBpZihuKSBtZXRh" +
        "LnB1c2goYDxiPiR7ZG9uZX08L2I+IG9mIDxiPiR7bn08L2I+IGVwaXNvZGVzIHJlYWR5YCk7CiAgJCgiI21ldGEiKS5pbm5lckhUTUwgPSBtZXRhLm1hcCht" +
        "PT5gPHNwYW4+JHttfTwvc3Bhbj5gKS5qb2luKCIiKTsKCiAgY29uc3QgdyA9IHJ1bm5pbmcgPyBTLm9wdHMud29ya2VycyA6IHdvcmtlcnM7CiAgY29uc3Qg" +
        "Tk9URSA9IHsKICAgIGxpc3RlbmluZzogIkxpc3RlbmluZyB0byB0aGUgZmlyc3QgYW5kIGxhc3QgOCBtaW51dGVzIG9mIGVhY2ggZXBpc29kZSB0byBmaW5k" +
        "IHRoZSBvcGVuaW5nIGFuZCBlbmRpbmcuIiwKICAgIHByZXA6ICJSZW1vdmluZyB0aGUgb3BlbmluZywgdGhlIGVuZGluZyBhbmQgZXZlcnl0aGluZyBhZnRl" +
        "ciBpdCwgdGhlbiBwcmVwYXJpbmcgYSBjbGVhbiA3MjBwIGNvcHkuIEFib3V0IGEgbWludXRlLiIsCiAgICBzcGxpdDogIlNwbGl0dGluZyB0aGUgZXBpc29k" +
        "ZSBpbnRvIG9uZS1taW51dGUgcGFydHMsIHNvIGEgc3RvcCBvbmx5IGxvc2VzIHRoZSBwYXJ0IGluIHByb2dyZXNzLiBBYm91dCBhIG1pbnV0ZS4iLAogICAg" +
        "dXBzY2FsZTogYEFJIHJlZHJhd3MgZXZlcnkgZnJhbWUgYXQgMTQ0MHAsICR7dz09PTE/Im9uZSBwYXJ0Ijp3KyIgcGFydHMifSBhdCBhIHRpbWUuIFRoaXMg" +
        "aXMgdGhlIGxvbmdlc3Qgc3RlcC5gLAogICAgYXNzZW1ibGU6ICJQdXR0aW5nIHRoZSBwYXJ0cyBiYWNrIHRvZ2V0aGVyLCBhZGRpbmcgdGhlIGF1ZGlvLCBj" +
        "aGVja2luZyB0aGUgZXBpc29kZSBpcyBjb21wbGV0ZSwgdGhlbiBzYXZpbmcuIgogIH07CiAgY29uc3Qgb3JkZXIgPSBbInByZXAiLCJzcGxpdCIsInVwc2Nh" +
        "bGUiLCJhc3NlbWJsZSJdOwogIGNvbnN0IGN1ckVwID0gY3VyPj0wID8gUy5lcHNbY3VyXSA6IG51bGw7CiAgY29uc3Qgc2hvd1N0ZXBzID0gcnVubmluZyAm" +
        "JiBjdXJFcCAmJiBvcmRlci5pbmNsdWRlcyhjdXJFcC5zdGF0dXMpOwogICQoIiNzdGVwcyIpLmhpZGRlbiA9ICFzaG93U3RlcHM7CiAgaWYoc2hvd1N0ZXBz" +
        "KXsKICAgIGNvbnN0IGkgPSBvcmRlci5pbmRleE9mKGN1ckVwLnN0YXR1cyk7CiAgICBkb2N1bWVudC5xdWVyeVNlbGVjdG9yQWxsKCIjc3RlcHMgbGkiKS5m" +
        "b3JFYWNoKChsaSxrKT0+eyBsaS5jbGFzc05hbWUgPSBrPGkgPyAiZG9uZSIgOiAoaz09PWkgPyAibm93IiA6ICIiKTsgfSk7CiAgfQogICQoIiNzdGVwbm90" +
        "ZSIpLnRleHRDb250ZW50ID0gcnVubmluZyAmJiBjdXJFcCA/IChOT1RFW2N1ckVwLnN0YXR1c118fCIiKSA6IChydW5uaW5nICYmIFMucGhhc2U9PT0iYW5h" +
        "bHl6aW5nIiA/IE5PVEUubGlzdGVuaW5nIDogIiIpOwoKICBjb25zdCBnbyA9ICQoIiNnbyIpOwogIGdvLnRleHRDb250ZW50ID0gcnVubmluZyA/ICJTdG9w" +
        "IiA6IChTLnBoYXNlPT09InN0b3BwZWQiID8gIkNvbnRpbnVlIiA6ICJTdGFydCIpOwogIGdvLmNsYXNzTGlzdC50b2dnbGUoImJ0bi1zdG9wIiwgcnVubmlu" +
        "Zyk7CiAgZ28uZGlzYWJsZWQgPSBidXN5IHx8ICghcnVubmluZyAmJiAoIVMuZm9sZGVyIHx8IG49PT0wKSk7CiAgY29uc3QgYWxsRG9uZSA9ICFydW5uaW5n" +
        "ICYmIG4+MCAmJiBkb25lPT09biAmJiAoUy5qb2luZWQgfHwgIVMub3B0cy5qb2luIHx8IG48Mik7CiAgZ28uaGlkZGVuID0gYWxsRG9uZTsKICAkKCIjcGxh" +
        "eSIpLmNsYXNzTmFtZSA9IGFsbERvbmUgPyAiYnRuLW1haW4iIDogImJ0bi1zb2Z0IjsKICAkKCIjb3BlbiIpLmhpZGRlbiA9ICFTLmZvbGRlciB8fCAhKGRv" +
        "bmU+MCB8fCBTLnBoYXNlPT09ImRvbmUiKTsKICAkKCIjcGxheSIpLmhpZGRlbiA9ICFTLmpvaW5lZDsKCiAgaWYoIW4peyAkKCIjZXBzIikuaW5uZXJIVE1M" +
        "ID0gYDxwIGNsYXNzPSJlbXB0eS1lcHMiPiR7Uy5mb2xkZXIgPyAiTm8gdmlkZW8gZmlsZXMgaW4gdGhpcyBmb2xkZXIuIiA6ICJZb3VyIGVwaXNvZGVzIHdp" +
        "bGwgc2hvdyB1cCBoZXJlIG9uY2UgeW91IGNob29zZSBhIGZvbGRlci4ifTwvcD5gOyB9CiAgZWxzZSAkKCIjZXBzIikuaW5uZXJIVE1MID0gUy5lcHMubWFw" +
        "KGU9PnsKICAgIGNvbnN0IFt0eHQsIGNsc10gPSBTVFtlLnN0YXR1c10gfHwgW2Uuc3RhdHVzLCIiXTsKICAgIGxldCBzdCA9IHR4dDsKICAgIGlmKGUuc3Rh" +
        "dHVzPT09InVwc2NhbGUiICYmIGUucHQpIHN0ICs9IGAgJHtlLnBkfS8ke2UucHR9YDsKICAgIGlmKGUuc3RhdHVzPT09InNwbGl0IiAmJiBlLnB0KSBzdCAr" +
        "PSBgICR7ZS5wZH0vJHtlLnB0fWA7CiAgICBjb25zdCB0aW1lcyA9IFtdOwogICAgaWYoZS5vcCkgdGltZXMucHVzaChgT3BlbmluZyAke2ZtdChlLm9wWzBd" +
        "KX3igJMke2ZtdChlLm9wWzFdKX1gKTsKICAgIGVsc2UgaWYoZS5hbmFseXplZCAmJiBTLm9wdHMuY3V0b3ApIHRpbWVzLnB1c2goIk5vIG9wZW5pbmcgZm91" +
        "bmQiKTsKICAgIGlmKGUuZWQhPW51bGwpIHRpbWVzLnB1c2goYEVuZGluZyBmcm9tICR7Zm10KGUuZWQpfWApOwogICAgZWxzZSBpZihlLmFuYWx5emVkICYm" +
        "IFMub3B0cy5jdXRlZCkgdGltZXMucHVzaCgiTm8gZW5kaW5nIGZvdW5kIik7CiAgICByZXR1cm4gYDxkaXYgY2xhc3M9ImVwICR7Y2xzPyJpcy0iK2Nsczoi" +
        "In0iIHRpdGxlPSIke2VzYyhlLm5hbWUpfSI+CiAgICAgIDxkaXYgY2xhc3M9Im51bSI+JHtlc2MoZXBOdW0oZS5uYW1lKSl9PC9kaXY+JHtzdHJpcChlKX08" +
        "ZGl2IGNsYXNzPSJzdCAke2Nsc30iPiR7c3R9PC9kaXY+CiAgICAgIDxkaXYgY2xhc3M9InRpbWVzIj4ke3RpbWVzLm1hcCh0PT5gPHNwYW4+JHt0fTwvc3Bh" +
        "bj5gKS5qb2luKCIiKX08L2Rpdj48L2Rpdj5gOwogIH0pLmpvaW4oIiIpOwoKICBjb25zdCBsb2cgPSAkKCIjbG9nIiksIGF0RW5kID0gbG9nLnNjcm9sbFRv" +
        "cCArIGxvZy5jbGllbnRIZWlnaHQgPj0gbG9nLnNjcm9sbEhlaWdodCAtIDQ7CiAgbG9nLnRleHRDb250ZW50ID0gUy5sb2cuam9pbigiXG4iKTsKICBpZihh" +
        "dEVuZCkgbG9nLnNjcm9sbFRvcCA9IGxvZy5zY3JvbGxIZWlnaHQ7Cn0KCmFzeW5jIGZ1bmN0aW9uIHBvbGwoKXsKICB0cnl7IFMgPSBhd2FpdCBhcGkoIi9h" +
        "cGkvc3RhdGUiKTsgJCgiI2dvbmUiKS5zdHlsZS5kaXNwbGF5PSJub25lIjsgcmVuZGVyKCk7IH0KICBjYXRjaChlKXsgJCgiI2dvbmUiKS5zdHlsZS5kaXNw" +
        "bGF5PSJibG9jayI7IH0KfQoKJCgiI3BpY2siKS5vbmNsaWNrID0gYXN5bmMgKCkgPT4geyBidXN5PXRydWU7IHJlbmRlcigpOyB0cnl7IFMgPSBhd2FpdCBh" +
        "cGkoIi9hcGkvcGljayIsIiIpOyB9IGZpbmFsbHkgeyBidXN5PWZhbHNlOyByZW5kZXIoKTsgfSB9OwokKCIjZ28iKS5vbmNsaWNrID0gYXN5bmMgKCkgPT4g" +
        "ewogIGJ1c3kgPSB0cnVlOyByZW5kZXIoKTsKICB0cnl7CiAgICBpZihTLnJ1bm5pbmcpIFMgPSBhd2FpdCBhcGkoIi9hcGkvc3RvcCIsIiIpOwogICAgZWxz" +
        "ZSBTID0gYXdhaXQgYXBpKCIvYXBpL3N0YXJ0IiwgYGN1dG9wPSR7KyQoIiNvLW9wIikuY2hlY2tlZH0mY3V0ZWQ9JHsrJCgiI28tZWQiKS5jaGVja2VkfSZq" +
        "b2luPSR7KyQoIiNvLWpvaW4iKS5jaGVja2VkfSZ3b3JrZXJzPSR7d29ya2Vyc31gKTsKICB9IGZpbmFsbHkgeyBidXN5PWZhbHNlOyByZW5kZXIoKTsgfQp9" +
        "OwokKCIjb3BlbiIpLm9uY2xpY2sgPSAoKSA9PiBhcGkoIi9hcGkvb3BlbiIsIiIpOwokKCIjcGxheSIpLm9uY2xpY2sgPSAoKSA9PiBhcGkoIi9hcGkvcGxh" +
        "eSIsIiIpOwpkb2N1bWVudC5xdWVyeVNlbGVjdG9yQWxsKCIuc2VnIGJ1dHRvbiIpLmZvckVhY2goYiA9PiBiLm9uY2xpY2sgPSAoKSA9PiB7IHdvcmtlcnMg" +
        "PSArYi5kYXRhc2V0Lnc7IHJlbmRlcigpOyB9KTsKCnBvbGwoKTsgc2V0SW50ZXJ2YWwocG9sbCwgMTAwMCk7Cjwvc2NyaXB0Pgo8L2JvZHk+CjwvaHRtbD4K";
}
