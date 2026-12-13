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
