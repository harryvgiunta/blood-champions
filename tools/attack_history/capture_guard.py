"""Serialize real-window Godot movie captures on this workstation.

Capture windows open unfocused in the top-right corner, never always-on-top.
Offline fixed-FPS capture still waits on frame_post_draw.
The lock belongs to the renderer lifetime, not inventory/import/encoding work.
"""
from __future__ import annotations

from contextlib import contextmanager
import errno
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
LOCK = ROOT / ".runtime/attack-history-review/render.lock"


@contextmanager
def gpu_capture(timeout: float = 3600.0):
    LOCK.parent.mkdir(parents=True, exist_ok=True)
    with LOCK.open("a+b") as stream:
        if stream.seek(0, 2) == 0:
            stream.write(b"\0")
            stream.flush()
        deadline = time.monotonic() + timeout
        announced = False
        while True:
            stream.seek(0)
            try:
                if os.name == "nt":
                    import msvcrt
                    msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
                else:
                    import fcntl
                    fcntl.flock(stream.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError as error:
                if error.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                    raise
                if time.monotonic() >= deadline:
                    raise TimeoutError("Timed out waiting for the historical movie renderer") from error
                if not announced:
                    print(f"CAPTURE_WAIT pid={os.getpid()}", flush=True)
                    announced = True
                time.sleep(0.25)
        try:
            print(f"CAPTURE_LOCK pid={os.getpid()}", flush=True)
            yield
        finally:
            stream.seek(0)
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(stream.fileno(), msvcrt.LK_UNLCK, 1)
            else:
                import fcntl
                fcntl.flock(stream.fileno(), fcntl.LOCK_UN)


@contextmanager
def _unfocused_project(args: list[str]):
    """Override only window settings in a linked view; source projects stay untouched."""
    path_index = args.index("--path") + 1
    pack_index = args.index("--main-pack") + 1 if "--main-pack" in args else None
    source = Path(args[pack_index] if pack_index is not None else args[path_index]).resolve()
    with tempfile.TemporaryDirectory(prefix=".capture-window-", dir=source.parent) as temporary:
        view = Path(temporary)
        if pack_index is not None:
            pack = view / source.name
            os.link(source, pack)
            args[pack_index] = str(pack)
            original_override = source.parent / "override.cfg"
        else:
            for entry in source.iterdir():
                if entry.name in (".git", "override.cfg"):
                    continue
                target = view / entry.name
                if entry.is_dir():
                    if os.name == "nt":
                        import _winapi
                        _winapi.CreateJunction(str(entry), str(target))
                    else:
                        target.symlink_to(entry, target_is_directory=True)
                else:
                    os.link(entry, target)
            original_override = source / "override.cfg"
        settings = original_override.read_text(encoding="utf-8") if original_override.is_file() else ""
        (view / "override.cfg").write_text(settings + "\n[display]\nwindow/size/no_focus=true\nwindow/size/always_on_top=false\n", encoding="utf-8")
        args[path_index] = str(view)
        yield


def run_renderer(command: list[str], *, env: dict, log, cwd: Path | None = None,
                 timeout: float = 180.0) -> subprocess.CompletedProcess:
    args = list(command)
    executable = Path(args[0])
    if executable.name.endswith("_console.exe"):
        renderer = executable.with_name(executable.name.removesuffix("_console.exe") + ".exe")
        if renderer.is_file(): args[0] = str(renderer)
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.WinDLL("user32", use_last_error=True)
        user32.SetThreadDpiAwarenessContext.argtypes = [wintypes.HANDLE]
        user32.SetThreadDpiAwarenessContext.restype = wintypes.HANDLE
        previous_dpi = user32.SetThreadDpiAwarenessContext(wintypes.HANDLE(-4))
        try:
            work = wintypes.RECT()
            if not user32.SystemParametersInfoW(0x30, 0, ctypes.byref(work), 0):
                raise ctypes.WinError(ctypes.get_last_error())
            size = args[args.index("--resolution") + 1] if "--resolution" in args else "1280x800"
            width, height = map(int, size.split("x"))
            frame = wintypes.RECT(0, 0, width, height)
            if not user32.AdjustWindowRectExForDpi(ctypes.byref(frame), 0x00CF0000, False, 0, user32.GetDpiForSystem()):
                raise ctypes.WinError(ctypes.get_last_error())
            position = f"{max(work.left - frame.left, work.right - frame.right - 12)},{work.top - frame.top + 12}"
        finally:
            user32.SetThreadDpiAwarenessContext(previous_dpi)
        at = args.index("--") if "--" in args else len(args)
        args[at:at] = ["--position", position]
    with gpu_capture(), _unfocused_project(args):
        return subprocess.run(args, cwd=cwd, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=timeout)
