# Episode Studio

A one-file Windows tool for anime episodes you already have. Point it at a folder and it:

1. **Finds the opening and ending by listening**: it compares the audio of neighbouring episodes, so there's nothing to set by hand.
2. **Cuts** the opening, the ending and everything after the ending.
3. **Upscales every episode to 1440p** with [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN)'s anime video model (through [Video2X](https://github.com/k4yt3x/video2x)) on your GPU.
4. **Joins** all episodes into one video, in order, with a chapter per episode.

Like an opening too much to skip it? Type its episodes under **Keep opening in episodes** (for example `54-77`) and those episodes keep it.

You can stop it at any time. Work is saved in one-minute parts, so the next run picks up where it left off.

![Episode Studio while upscaling](docs/screenshot.png)

## Quick start

1. Download **`Episode Studio.bat`** from this repository (or from Releases).
2. Put the episodes of one season or arc in a folder. Use **at least 3 consecutive episodes**, because the opening and ending are found by comparing episodes with each other.
3. Double-click `Episode Studio.bat`. The tool opens in your browser.
4. Choose the folder, then press **Start**.

Each upscaled episode goes into a folder called `Upscaled 1440p No OP-ED`, and the joined video goes into `Finished`. Both folders are created next to your episodes.

Keep the black console window open while it works; you can minimise it. Closing it stops the tool. Run the file again and press **Continue** to resume.

On the first run Windows may show "Windows protected your PC". Choose **More info → Run anyway**. This happens for any script downloaded from the internet. The whole tool is readable source in this repository.

## Updates on your phone

Turn on **Updates on my phone** and scan the code it shows. Every finished episode, an hourly progress line and the end of the run show up on your phone, wherever you are. The updates go through [ntfy](https://ntfy.sh), a free notification service: open the link in the phone's browser, or install the ntfy app and subscribe to the same name to get notifications. The name is random and made on your PC, and the updates hold only episode names and progress.

## Upscaling in the cloud

Upscaling is the slow part, so it can run on rented cloud GPUs instead (RunPod, Vast.ai or any Linux machine with NVIDIA GPUs). The cutting and the joining still happen on your PC.

1. Turn on **Upscale in the cloud** and press **Start**. Episode Studio finds the openings and endings, cuts them, and puts a small 720p copy of every episode into a folder called `Cloud upload`.
2. On the cloud machine, upload that folder to `/workspace/in`, then run:
   ```
   git clone https://github.com/MazenAlghamdi1/episode-studio
   bash episode-studio/cloud/run.sh
   ```
   It uses every GPU of the machine, two episodes per GPU at a time, and writes the results to `/workspace/out`. Run it again after a stop and it carries on. On RunPod the Pod stops itself when it finishes, so the GPUs are not billed while you sleep; start it again to download the results, then terminate it. Add `--keep-running` at the end of the command to keep it running instead.
3. Download the results into `Upscaled 1440p No OP-ED` next to your episodes, turn **Upscale in the cloud** off and press **Start**. The episodes are found ready and joined in about a minute.

The cloud script runs the same model (`realesr-animevideov3`) with PyTorch on CUDA, so it does not need Vulkan. On RunPod, `runpodctl send` and `runpodctl receive` are a quick way to move the folders.

## Requirements

- Windows 10 or 11, 64-bit
- A GPU with Vulkan support. NVIDIA is fastest because it also encodes on the GPU (NVENC); AMD and Intel work but encode on the CPU.
- About 25 GB of free disk space while it works
- Internet on the first run only: it downloads Video2X (about 190 MB) and, if you don't already have it, FFmpeg (about 200 MB) into `%LOCALAPPDATA%\EpisodeStudio`

### Speed

Upscaling is the slow part. On an RTX 4060 a 20-minute episode takes about 45 minutes with **Parts at once = 3**. Try 2 or 3 parts at once on most GPUs; the page shows an estimate of the time left as it goes.

## How it works

- **Opening and ending detection.** The tool takes audio fingerprints (in the style of Haitsma and Kalker) of the first and last 8 minutes of every episode. It matches each episode against its neighbours and keeps the longest shared stretch between 50 and 160 seconds. The cut points are snapped to the quietest moment nearby.
- **Cutting.** FFmpeg removes the cut ranges frame-accurately and makes a clean 720p working copy.
- **Resumable upscaling.** The working copy is split into one-minute parts. Each part is upscaled ×2 with `realesr-animevideov3`, trimmed to its exact frame count and checked before it is kept. A stop only loses the parts in progress.
- **Assembly.** Parts are joined losslessly, the audio is added back, and the frame count and duration are checked before the episode is saved.
- **Interface.** A small local web page served on `127.0.0.1` only. Nothing is sent anywhere.

## Building from source

The release is a single batch file: a launcher, followed by C# source that Windows compiles on first run with its built-in .NET Framework compiler (`csc.exe`). The web page is embedded in the C# as Base64.

```
src/launcher.bat      downloads tools, finds the GPU, compiles and starts the app
src/EpisodeStudio.cs  the engine, OP/ED detection and the local web server
src/index.html        the interface
cloud/upscale.py      the cloud upscaler (PyTorch, every GPU of the machine)
cloud/run.sh          installs what it needs and runs upscale.py
build.py              assembles src/ into "Episode Studio.bat"
```

Edit files in `src/`, then run:

```
python build.py
```

Keep `src/EpisodeStudio.cs` ASCII-only and C# 5 compatible (Windows ships the C# 5 compiler).

## Third-party software

Episode Studio does not include these programs. It downloads them on the first run from their official releases:

- [Video2X](https://github.com/k4yt3x/video2x) by K4YT3X, AGPL-3.0. Video2X comes with the Real-ESRGAN models (BSD-3-Clause).
- [FFmpeg](https://ffmpeg.org/) Windows builds by [BtbN](https://github.com/BtbN/FFmpeg-Builds), GPL. An FFmpeg already in `C:\ffmpeg` or on your PATH is used instead.

## Note

Only use this with videos you have the right to use. Episode Studio does not download any episodes.

## License

[MIT](LICENSE)
