#!/usr/bin/env python3
"""Episode Studio - cloud upscaler.

Upscales the 720p episodes that Episode Studio prepared ("Cloud upload" folder) to 2x with
Real-ESRGAN's anime video model (realesr-animevideov3) on every NVIDIA GPU of the machine,
one episode per GPU at a time. Audio is copied unchanged.

    python3 upscale.py IN_DIR OUT_DIR [--per-gpu 2]

Finished episodes are skipped, so the script can be run again after a stop.
"""
import argparse, json, os, queue, subprocess, sys, threading, time, urllib.request
import multiprocessing as mp

MODEL_URL = "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesr-animevideov3.pth"
HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = os.path.join(HERE, "realesr-animevideov3.pth")
VIDEO = (".mp4", ".mkv", ".mov", ".m4v", ".webm", ".avi")


def build_model():
    import torch.nn as nn
    import torch.nn.functional as F

    class SRVGGNetCompact(nn.Module):
        # the network of realesr-animevideov3: 16 convs at input size, then x4 pixel shuffle
        def __init__(self, feat=64, convs=16, scale=4):
            super().__init__()
            self.scale = scale
            body = [nn.Conv2d(3, feat, 3, 1, 1), nn.PReLU(num_parameters=feat)]
            for _ in range(convs):
                body += [nn.Conv2d(feat, feat, 3, 1, 1), nn.PReLU(num_parameters=feat)]
            body += [nn.Conv2d(feat, 3 * scale * scale, 3, 1, 1)]
            self.body = nn.ModuleList(body)
            self.up = nn.PixelShuffle(scale)

        def forward(self, x):
            out = x
            for m in self.body:
                out = m(out)
            return self.up(out) + F.interpolate(x, scale_factor=self.scale, mode="nearest")

    return SRVGGNetCompact()


def probe(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_packets",
                        "-show_entries", "stream=width,height,r_frame_rate,nb_read_packets",
                        "-of", "json", path], capture_output=True, text=True, check=True)
    s = json.loads(r.stdout)["streams"][0]
    return int(s["width"]), int(s["height"]), s["r_frame_rate"], int(s.get("nb_read_packets", 0))


def count_frames(path):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_packets",
                        "-show_entries", "stream=nb_read_packets", "-of", "csv=p=0", path],
                       capture_output=True, text=True)
    try:
        return int(r.stdout.strip().split(",")[0])
    except ValueError:
        return -1


def has_encoder(name):
    r = subprocess.run(["ffmpeg", "-hide_banner", "-v", "error", "-f", "lavfi", "-i", "color=s=256x256:d=0.2",
                        "-c:v", name, "-f", "null", "-"], capture_output=True)
    return r.returncode == 0


def upscale_file(src, dst, dev, encoder, batch, log):
    import torch
    import torch.nn.functional as F

    w, h, fps, n = probe(src)
    W, H = w * 2, h * 2
    torch.backends.cudnn.benchmark = True
    model = build_model()
    model.load_state_dict(torch.load(MODEL, map_location="cpu", weights_only=True)["params"])
    half = dev.type == "cuda"
    model = model.to(dev).eval()
    if half:
        model = model.half().to(memory_format=torch.channels_last)

    dec = subprocess.Popen(["ffmpeg", "-v", "error", "-i", src, "-map", "0:v:0", "-f", "rawvideo",
                            "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE, bufsize=w * h * 3 * 8)
    if encoder.endswith("nvenc"):
        venc = [encoder, "-preset", "p5", "-tune", "hq", "-rc", "vbr", "-cq", "19", "-b:v", "0", "-bf", "0"]
        if encoder.startswith("hevc"):
            venc += ["-tag:v", "hvc1"]
    else:
        venc = ["libx264", "-preset", "veryfast", "-crf", "16"]
    part = dst + ".part.mp4"
    enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y",
                            "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", fps, "-i", "-",
                            "-i", src, "-map", "0:v:0", "-map", "1:a:0?", "-c:v", *venc, "-pix_fmt", "yuv420p",
                            "-c:a", "copy", "-movflags", "+faststart", part],
                           stdin=subprocess.PIPE, bufsize=W * H * 3 * 4)

    frames_in = queue.Queue(maxsize=batch * 3)
    frames_out = queue.Queue(maxsize=batch * 3)
    size = w * h * 3

    def reader():
        while True:
            b = dec.stdout.read(size)
            if len(b) < size:
                frames_in.put(None)
                return
            frames_in.put(b)

    def writer():
        while True:
            b = frames_out.get()
            if b is None:
                return
            enc.stdin.write(b)

    threading.Thread(target=reader, daemon=True).start()
    wt = threading.Thread(target=writer, daemon=True)
    wt.start()

    done, t0, last = 0, time.time(), 0.0
    eof = False
    with torch.inference_mode():
        while not eof:
            buf = []
            while len(buf) < batch:
                b = frames_in.get()
                if b is None:
                    eof = True
                    break
                buf.append(b)
            if not buf:
                break
            x = torch.frombuffer(bytearray(b"".join(buf)), dtype=torch.uint8).view(len(buf), h, w, 3)
            x = x.to(dev, non_blocking=True).permute(0, 3, 1, 2)
            x = (x.half() if half else x.float()) / 255.0
            if half:
                x = x.contiguous(memory_format=torch.channels_last)
            y = model(x)                                         # x4
            y = F.interpolate(y.float(), size=(H, W), mode="area")  # back down to x2: sharper than a x2 pass
            y = (y.clamp_(0, 1) * 255.0).round_().to(torch.uint8).permute(0, 2, 3, 1).contiguous().cpu()
            for i in range(y.shape[0]):
                frames_out.put(y[i].numpy().tobytes())
            done += len(buf)
            now = time.time()
            if now - last > 15:
                last = now
                log(f"{os.path.basename(src)}: {done}/{n} frames, {done / max(now - t0, 1e-6):.1f} fps")
    frames_out.put(None)
    wt.join()
    enc.stdin.close()
    enc.wait()
    dec.wait()
    got = count_frames(part)
    if enc.returncode != 0 or got != n:
        log(f"{os.path.basename(src)}: FAILED (frames {got} of {n})")
        try:
            os.remove(part)
        except OSError:
            pass
        return False
    os.replace(part, dst)
    log(f"{os.path.basename(src)}: done in {(time.time() - t0) / 60:.1f} min")
    return True


def worker(gpu, jobs, encoder, batch, lock):
    import torch
    dev = torch.device(f"cuda:{gpu}") if torch.cuda.is_available() else torch.device("cpu")
    if dev.type == "cuda":
        torch.cuda.set_device(dev)

    def log(msg):
        with lock:
            print(f"[gpu {gpu}] {msg}", flush=True)

    while True:
        try:
            src, dst = jobs.get_nowait()
        except Exception:
            return
        try:
            upscale_file(src, dst, dev, encoder, batch, log)
        except Exception as e:
            log(f"{os.path.basename(src)}: FAILED ({e})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("in_dir")
    ap.add_argument("out_dir")
    ap.add_argument("--per-gpu", type=int, default=2, help="episodes at once on each GPU (default 2)")
    ap.add_argument("--batch", type=int, default=4, help="frames per GPU step (default 4)")
    ap.add_argument("--stop-when-done", action="store_true",
                    help="on RunPod: stop this Pod when finished, so the GPUs are no longer billed (files in /workspace stay)")
    ap.add_argument("--keep-running", action="store_true", help="do not stop the Pod when finished")
    a = ap.parse_args()

    if not os.path.exists(MODEL):
        print("Downloading the Real-ESRGAN anime video model...", flush=True)
        urllib.request.urlretrieve(MODEL_URL, MODEL)
    os.makedirs(a.out_dir, exist_ok=True)
    names = sorted(f for f in os.listdir(a.in_dir) if f.lower().endswith(VIDEO))
    todo = [(os.path.join(a.in_dir, f), os.path.join(a.out_dir, os.path.splitext(f)[0] + ".mp4"))
            for f in names if not os.path.exists(os.path.join(a.out_dir, os.path.splitext(f)[0] + ".mp4"))]
    print(f"{len(names)} episodes, {len(names) - len(todo)} already done, {len(todo)} to upscale.", flush=True)
    if not todo:
        stop_pod(a.stop_when_done and not a.keep_running)
        return

    import torch
    gpus = torch.cuda.device_count()
    if gpus == 0:
        print("No NVIDIA GPU found - running on the CPU (very slow).", flush=True)
    encoder = next((e for e in ("hevc_nvenc", "h264_nvenc") if gpus and has_encoder(e)), "libx264")
    print(f"GPUs: {gpus or 'none'}, {a.per_gpu} episode(s) at once per GPU, video encoder: {encoder}", flush=True)

    ctx = mp.get_context("spawn")
    jobs, lock = ctx.Queue(), ctx.Lock()
    for j in todo:
        jobs.put(j)
    procs = [ctx.Process(target=worker, args=(g % max(gpus, 1), jobs, encoder, a.batch, lock))
             for g in range(max(gpus, 1) * a.per_gpu)]
    t0 = time.time()
    for p in procs:
        p.start()
    for p in procs:
        p.join()
    ok = sum(os.path.exists(d) for _, d in todo)
    print(f"Finished: {ok} of {len(todo)} episodes in {(time.time() - t0) / 60:.1f} min. Output: {a.out_dir}", flush=True)
    stop_pod(a.stop_when_done and not a.keep_running)


def stop_pod(wanted):
    pod = os.environ.get("RUNPOD_POD_ID")
    if not wanted:
        return
    if not pod:
        print("--stop-when-done: not on RunPod, nothing to stop.", flush=True)
        return
    print("Stopping this Pod. Start it again from the RunPod website to download the episodes.", flush=True)
    for cmd in (["runpodctl", "pod", "stop", pod], ["runpodctl", "stop", "pod", pod]):
        try:
            if subprocess.run(cmd).returncode == 0:
                return
        except FileNotFoundError:
            break
    print("Could not stop the Pod by itself - stop it from the RunPod website.", flush=True)


if __name__ == "__main__":
    main()
