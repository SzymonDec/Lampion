#!/usr/bin/env python3
"""Build Lampion for Windows: one zip with Lampion.exe, nothing to install.

    pip install distlib
    python tools/build_windows.py            writes dist/Lampion-Windows.zip

It works on Windows, Mac and Linux. It puts together a portable Python, the
packages in requirements.txt and the files in tools/ and examples/.
"""
import hashlib, io, shutil, subprocess, sys, tarfile, tempfile, urllib.request, zipfile
from pathlib import Path

import distlib

ROOT = Path(__file__).resolve().parent.parent
PYTHON = "3.13"
URL = ("https://github.com/astral-sh/python-build-standalone/releases/download/20261215/"
       "cpython-3.13.18+20261215-x86_64-pc-windows-msvc-install_only_stripped.tar.gz")
SHA256 = "8eeb270d51cc9cd544cb6c314719f170b251859b61016ec7915494d016ef5932"
NOT_NEEDED = ("Lib/test", "Lib/idlelib", "Lib/tkinter", "Lib/turtledemo", "Lib/ensurepip", "Lib/site-packages",
              "Lib/lib2to3", "tcl", "include", "libs", "Scripts", "DLLs/tcl86t.dll", "DLLs/tk86t.dll", "DLLs/_tkinter.pyd")
START = '''import sys
from pathlib import Path
app = Path(sys.executable).resolve().parent.parent
sys.path.insert(0, str(app / "tools"))
sys.argv = ["Lampion", "--window"]
try:
    import desktop
    desktop.main()
except Exception:
    import ctypes, traceback
    ctypes.windll.user32.MessageBoxW(None, "Lampion could not start.\\n\\n" + traceback.format_exc()[-900:], "Lampion", 16)
'''
READ_ME = """Lampion for Windows

1. Right-click the zip and choose "Extract all". Don't run it from inside the zip.
2. Open the Lampion folder and double-click Lampion.exe.
   Windows may warn you, because the app is not signed. Choose "More info", then
   "Run anyway".

Keep Lampion.exe and the "app" folder together. For quick access, right-click
Lampion.exe and make a shortcut on the desktop.

Your projects are in Documents\\Lampion. To update, delete this folder and extract
the new zip. Your projects stay.
"""


def main():
    out = ROOT / "dist"
    out.mkdir(exist_ok=True)
    (out / ".gitignore").write_text("*\n")  # the zip belongs in GitHub Releases, not in the code
    with tempfile.TemporaryDirectory() as t:
        top = Path(t) / "Lampion"
        app = top / "app"
        app.mkdir(parents=True)
        print("Downloading Python...")
        data = urllib.request.urlopen(URL).read()
        if hashlib.sha256(data).hexdigest() != SHA256:
            sys.exit("The downloaded Python is not the expected file. Nothing was built.")
        with tarfile.open(fileobj=io.BytesIO(data)) as tar:
            tar.extractall(app, filter="data")
        for name in NOT_NEEDED:
            p = app / "python" / name
            shutil.rmtree(p) if p.is_dir() else p.unlink(missing_ok=True)
        print("Downloading packages...")
        subprocess.run([sys.executable, "-m", "pip", "install", "-q", "--only-binary=:all:", "--no-compile",
                        "--platform", "win_amd64", "--python-version", PYTHON, "--implementation", "cp",
                        "--target", app / "python" / "Lib" / "site-packages", "-r", ROOT / "tools" / "requirements.txt"], check=True)
        (app / "tools").mkdir()
        for name in ("desktop.py", "desktop.html", "lampion.py", "sync.py"):
            shutil.copy(ROOT / "tools" / name, app / "tools")
        shutil.copytree(ROOT / "examples", app / "examples")
        shutil.copy(ROOT / "LICENSE", top)
        (top / "READ ME.txt").write_text(READ_ME, encoding="utf-8", newline="\r\n")
        # Lampion.exe = a small standard launcher + which Python to use + the start script.
        start = io.BytesIO()
        with zipfile.ZipFile(start, "w") as z:
            z.writestr("__main__.py", START)
        launcher = (Path(distlib.__file__).parent / "w64.exe").read_bytes()
        (top / "Lampion.exe").write_bytes(launcher + b"#!<launcher_dir>\\app\\python\\pythonw.exe\r\n" + start.getvalue())
        made = shutil.make_archive(str(out / "Lampion-Windows"), "zip", t, "Lampion")
    print(f"{made}: {Path(made).stat().st_size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
