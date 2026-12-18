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

// Updates to the phone through ntfy (https://ntfy.sh): open the topic's page or the ntfy app on the
// phone, and every finished episode and an hourly progress line show up there, from anywhere.
public static class Phone
{
    public static bool On;
    public static string Topic = "";
    static string file;
    static readonly object L = new object();

    public static void Load(string dir)
    {
        try
        {
            Directory.CreateDirectory(dir);
            file = System.IO.Path.Combine(dir, "phone.txt");
            if (File.Exists(file))
            {
                string[] a = File.ReadAllText(file).Split('\n');
                On = a.Length > 0 && a[0].Trim() == "on";
                if (a.Length > 1) Topic = a[1].Trim();
            }
        }
        catch { }
        if (!Regex.IsMatch(Topic, "^[A-Za-z0-9_-]{12,64}$"))
        {
            byte[] r = new byte[9];
            new Random(Guid.NewGuid().GetHashCode()).NextBytes(r);
            Topic = "episode-studio-" + BitConverter.ToString(r).Replace("-", "").ToLowerInvariant();
            Save();
        }
    }

    public static void Set(bool on) { On = on; Save(); }

    static void Save()
    {
        try { if (file != null) File.WriteAllText(file, (On ? "on" : "off") + "\n" + Topic + "\n"); } catch { }
    }

    public static string Url { get { return "https://ntfy.sh/" + Topic; } }

    public static void Send(string msg) { Send(msg, false); }

    public static void Send(string msg, bool force)
    {
        if ((!On && !force) || string.IsNullOrEmpty(Topic)) return;
        ThreadPool.QueueUserWorkItem(delegate (object o)
        {
            lock (L)
            {
                for (int i = 0; i < 3; i++)
                {
                    try
                    {
                        ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;  // TLS 1.2
                        using (WebClient w = new WebClient())
                        {
                            w.Headers.Add("Title", "Episode Studio");
                            w.Headers.Add("Tags", "tv");
                            w.UploadData(Url, "POST", Encoding.UTF8.GetBytes(msg));
                        }
                        return;
                    }
                    catch { Thread.Sleep(5000); }
                }
            }
        });
    }

    public static string Left()
    {
        double m = S.Eta;
        if (m <= 0) return "";
        int h = (int)(m / 60), r = (int)Math.Round(m % 60);
        return " About " + (h > 0 ? h + " h " : "") + r + " min left.";
    }

    public static string Progress()
    {
        lock (S.L)
        {
            int n = S.Eps.Count, done = 0;
            Ep cur = null;
            foreach (Ep e in S.Eps)
            {
                if (e.Status == "done") done++;
                else if (cur == null && (e.Status == "prep" || e.Status == "split" || e.Status == "upscale" || e.Status == "assemble")) cur = e;
            }
            string s = done + " of " + n + " ready.";
            if (cur != null) s = cur.Name + ": " + (cur.PartsTotal > 0 ? "part " + cur.PartsDone + " of " + cur.PartsTotal : cur.Status) + ". " + s;
            return s + Left();
        }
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
        foreach (string raw in S.KeepOp.Split(new char[] { ',', ';', ' ', '.', '/', '+', '\u060c' }, StringSplitOptions.RemoveEmptyEntries))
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
            Phone.Send("Started: " + S.Eps.Count + " episodes.");
            System.Threading.Timer hourly = new System.Threading.Timer(delegate (object o) { Phone.Send(Phone.Progress()); }, null, 3600000, 3600000);
            try { RunAll(); }
            catch (Exception ex) { S.Add("ERROR: " + ex.Message); lock (S.L) { S.Phase = "error"; S.Msg = ""; } Phone.Send("Stopped by an error: " + ex.Message); }
            finally
            {
                hourly.Dispose();
                if (S.StopReq) Phone.Send("Paused. " + Phone.Progress().Replace(Phone.Left(), "") + " Press Continue to carry on.");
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
            if (ok) Phone.Send(e.Name + " is ready. " + Phone.Progress());
            else Phone.Send(e.Name + " FAILED. The others carry on. " + Phone.Progress());
        }

        if (S.Cloud)
        {
            S.Add(sent + " episode(s) ready in \"" + CLOUDNAME + "\". Upload that folder to the cloud server, then put what it makes into \"" + OUTNAME + "\" and press Start again.");
            lock (S.L) { S.Phase = "cloud"; if (failed > 0) S.Msg = "failed"; }
            Phone.Send(sent + " episodes are ready for the cloud.");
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
        Phone.Send("All done!" + (S.Joined.Length > 0 ? " Joined video: " + System.IO.Path.GetFileName(S.Joined) : "") + (failed > 0 ? " (" + failed + " failed)" : ""));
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
        try { Phone.Load(Path.GetDirectoryName(Path.GetDirectoryName(Path.GetFullPath(Engine.V2X)))); } catch { Phone.Load(Path.GetTempPath()); }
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
            if (method == "POST" && path == "/api/phone")
            {
                Dictionary<string, string> q = Form(bodyS);
                if (q.ContainsKey("on")) Phone.Set(q["on"] == "1");
                if (q.ContainsKey("test")) Phone.Send("Test from Episode Studio. Updates will show up here." + (S.Running ? " " + Phone.Progress() : ""), true);
                SendJson(ns); return;
            }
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
              .Append(",\"cloud\":").Append(S.Cloud ? "true" : "false").Append("}")
              .Append(",\"phone\":{\"on\":").Append(Phone.On ? "true" : "false").Append(",\"url\":").Append(J(Phone.Url)).Append("}");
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
