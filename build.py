#!/usr/bin/env python3
"""Builds "Episode Studio.bat" from the files in src/.

The release is a single .bat file: a small launcher, then the C# source of the
tool, with the web page embedded as Base64. On first run the launcher compiles
the C# with the compiler that ships with Windows (.NET Framework 4 csc.exe).

Usage:  python build.py
"""
import base64
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
OUT = ROOT / "Episode Studio.bat"
MARKER = "//##CSHARP##"


def main():
    launcher = (SRC / "launcher.bat").read_text(encoding="ascii").replace("\r\n", "\n")
    cs = (SRC / "EpisodeStudio.cs").read_text(encoding="ascii").replace("\r\n", "\n")
    html = (SRC / "index.html").read_bytes()

    b64 = base64.b64encode(html).decode("ascii")
    chunks = [b64[i:i + 120] for i in range(0, len(b64), 120)]
    page = ("public static class PageData\n{\n    public const string B64 =\n"
            + " +\n".join('        "%s"' % c for c in chunks) + ";\n}\n")

    text = launcher.rstrip("\n") + "\n" + MARKER + "\n" + cs.rstrip("\n") + "\n\n" + page
    if text.count("\n" + MARKER + "\n") != 1:
        raise SystemExit("marker must appear exactly once at the start of a line")
    # cmd.exe needs CRLF line endings; csc needs ASCII (non-ASCII text in C# uses \\u escapes)
    OUT.write_bytes(text.replace("\n", "\r\n").encode("ascii"))
    print("wrote", OUT.name, OUT.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
