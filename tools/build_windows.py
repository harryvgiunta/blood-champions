"""Build the portable Windows game and zip with the project's pinned Godot.

Install the matching standard export templates or use --fetch-templates once.
Pass --template-pack PATH for a fully offline build with the official .tpz.
"""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

from run_tests import ROOT, engine_path

VERSION = "4.7.2.stable"
TAG = "4.7.2-stable"
PACK = f"Godot_v{TAG}_export_templates.tpz"
URL = f"https://github.com/godotengine/godot-builds/releases/download/{TAG}/{PACK}"
# GodotBuilder, SHA512-SUMS.txt from the same official release.
SHA512 = ("ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5"
          "f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079")
TEMPLATE = "windows_release_x86_64.exe"
DIST = ROOT / "dist"
CACHE = ROOT / ".runtime" / "release-tools"
NAME = "Blood Champions"


def templates_dir(env):
    if sys.platform == "win32":
        return Path(env["APPDATA"]) / "Godot/export_templates" / VERSION
    if sys.platform == "darwin":
        return Path(env.get("HOME", Path.home())) / "Library/Application Support/Godot/export_templates" / VERSION
    return Path(env.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "godot/export_templates" / VERSION


def verified(path):
    with path.open("rb") as fp:
        digest = hashlib.file_digest(fp, "sha512").hexdigest()
    if digest != SHA512:
        raise SystemExit(f"Not the official {TAG} template pack (SHA-512 mismatch): {path}")


def fetch():
    path = CACHE / PACK
    if path.is_file():
        verified(path)
    else:
        print(f"Downloading official {TAG} export templates (1.28 GB)…", flush=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            download = Path(tmp) / PACK
            with urllib.request.urlopen(URL, timeout=90) as src, download.open("wb") as dst:
                shutil.copyfileobj(src, dst, 1024 * 1024)
            verified(download)
            download.replace(path)
    return path


def prepare_templates(pack, dst):
    dst.mkdir(parents=True, exist_ok=True)
    if pack:
        with zipfile.ZipFile(pack) as archive, archive.open("templates/" + TEMPLATE) as src, (dst / TEMPLATE).open("wb") as out:
            shutil.copyfileobj(src, out)
        return
    installed = templates_dir(os.environ) / TEMPLATE
    if not installed.is_file():
        raise SystemExit(f"No {VERSION} x64 release template at {installed}. Install it using Godot or pass --fetch-templates.")
    shutil.copyfile(installed, dst / TEMPLATE)


def run(engine, args, env, project, log_name):
    log = CACHE / log_name
    print(log_name.removesuffix(".log") + "…", flush=True)
    with log.open("wb") as fp:
        result = subprocess.run([engine, "--headless", "--path", str(project), *args],
                                env=env, stdout=fp, stderr=subprocess.STDOUT)
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    errors = [line for line in lines if line.lstrip().startswith(("ERROR:", "SCRIPT ERROR:"))]
    if result.returncode or errors:
        raise SystemExit(f"Godot failed ({result.returncode}); see {log}\n" + "\n".join((errors or lines)[-15:]))


def build():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--fetch-templates", action="store_true", help="Download and verify the matching official template pack")
    source.add_argument("--template-pack", type=Path, help="Path to the official .tpz (verified before use)")
    parser.add_argument("--standalone-dir", default="windows", help="Folder name under dist (use a different name if the previous game is running)")
    args = parser.parse_args()
    if args.standalone_dir in ("", ".", "..") or Path(args.standalone_dir).name != args.standalone_dir:
        parser.error("--standalone-dir must be a folder name under dist")
    engine = Path(engine_path()).resolve()
    if not engine.is_file():
        parser.error("Run Setup.cmd first, or set GODOT_PATH to the 4.7.2 editor executable")
    reported = subprocess.check_output([engine, "--version"], text=True).strip()
    if not reported.startswith(VERSION + "."):
        parser.error(f"Expected Godot {VERSION}; found {reported}")
    CACHE.mkdir(parents=True, exist_ok=True)
    pack = fetch() if args.fetch_templates else args.template_pack
    if args.template_pack:
        verified(pack)
    DIST.mkdir(exist_ok=True)
    (DIST / ".gdignore").touch()
    with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
        stage = Path(tmp)
        # Headless export is not a player's session and never installs tools in
        # the user's editor. Work against an isolated template/profile folder.
        env = {**os.environ, "APPDATA": str(stage), "XDG_DATA_HOME": str(stage),
               "IRONWOOD_MOUSE_CAPTURE": "0"}
        if sys.platform == "darwin":
            env["HOME"] = str(stage)
        prepare_templates(pack, templates_dir(env))
        # An explicit runtime tree makes the export a clean-checkout import.
        # No warm cache, optional editor scenes, user saves or art tools ship.
        project = stage / "project"
        project.mkdir()
        for leaf in ("assets", "scripts", "scenes"):
            shutil.copytree(ROOT / leaf, project / leaf)
        for leaf in ("project.godot", "title.tscn", "export_presets.cfg"):
            shutil.copyfile(ROOT / leaf, project / leaf)
        folder = stage / NAME
        folder.mkdir()
        exe = folder / (NAME + ".exe")
        run(engine, ["--editor", "--import"], env, project, "windows-import.log")
        run(engine, ["--export-release", "Windows Desktop", str(exe)], env, project, "windows-export.log")
        if not exe.is_file() or not exe.with_suffix(".pck").is_file():
            raise SystemExit("Export did not produce both the game and its resource pack")
        notices = folder / "Notices"
        notices.mkdir()
        shutil.copyfile(ROOT / "LICENSE.md", folder / "LICENSE.md")
        for helper in ("Allow Tailscale Host.ps1", "Allow Tailscale Host.cmd"):
            helper_src = ROOT / helper
            if helper_src.is_file():
                shutil.copyfile(helper_src, folder / helper)
        for path in sorted((ROOT / "assets").rglob("*.txt")):
            if path.name in ("LICENSE.txt", "PROVENANCE.txt") or path.name.startswith("OFL-"):
                rel = path.relative_to(ROOT / "assets")
                dest = notices / rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
        run(engine, ["--script", str(ROOT / "tools/export_notices.gd"), "--", str(notices / "Godot.txt")],
            env, project, "windows-notices.log")
        # Build from fresh staged files, never from an old output folder that
        # may contain user notes or a different version's resource pack.
        archive = stage / "Blood-Champions-win64.zip"
        files = [f for f in sorted(folder.rglob("*")) if f.is_file()]
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=5) as target:
            for path in files:
                target.write(path, path.relative_to(stage))
        archive.replace(DIST / archive.name)
        target_dir = DIST / args.standalone_dir
        for path in files:
            target = target_dir / path.relative_to(folder)
            target.parent.mkdir(parents=True, exist_ok=True)
            path.replace(target)
        print(f"Game: {target_dir / exe.name}\nShare: {DIST / archive.name}")


if __name__ == "__main__":
    build()
