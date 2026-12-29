"""Observe 10 real GGD trips in a single Godot process; isolated profile and Windows memory counters."""
from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import re
import subprocess
import sys

class ProcessMemory(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]

def windows_memory(pid: int) -> dict:
    if os.name != "nt":
        return {"private_bytes": None, "working_set_bytes": None}
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(ProcessMemory), wintypes.DWORD]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    handle = kernel.OpenProcess(0x1000 | 0x0010, False, pid)
    if not handle:
        return {"private_bytes": None, "working_set_bytes": None}
    try:
        counters = ProcessMemory()
        counters.cb = ctypes.sizeof(counters)
        if not psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
            return {"private_bytes": None, "working_set_bytes": None}
        return {"private_bytes": counters.PrivateUsage, "working_set_bytes": counters.WorkingSetSize}
    finally:
        kernel.CloseHandle(handle)

def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--godot", required=True)
    p.add_argument("--tag", required=True)
    p.add_argument("--headless", action="store_true")
    p.add_argument("--resolution", default="1920x1080")
    p.add_argument("game_args", nargs=argparse.REMAINDER)
    args = p.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.tag):
        p.error("tag must be alphanumeric, dash or underscore")
    root = Path(__file__).resolve().parents[1]
    profile = root / ".godot" / f"ggd-memory-profile-{args.tag}"
    profile.mkdir(parents=True, exist_ok=False)
    env = os.environ.copy()
    env["APPDATA"] = str(profile)
    env["GGD_TEST_USER_ROOT"] = str(profile)
    env["GGD_TEST_ARTIFACTS"] = str(profile)
    argv = [args.godot, "--path", str(root), "--log-file", str(profile / "godot.log")]
    argv += ["--headless"] if args.headless else ["--resolution", args.resolution, "--disable-vsync"]
    argv += ["res://tests/raid_memory_probe.tscn"]
    if args.game_args:
        argv += ["--"] + [a for a in args.game_args if a != "--"]
    proc = subprocess.Popen(argv, cwd=root, env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                            bufsize=1, creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    try:
        assert proc.stdout is not None
        game_pid = proc.pid
        for line in proc.stdout:
            if line.startswith("MEMORY_BENCH "):
                game_pid = int(json.loads(line[len("MEMORY_BENCH "):])["pid"])
                print(line.rstrip(), flush=True)
            elif line.startswith("MEMORY_POINT "):
                row = json.loads(line[len("MEMORY_POINT "):])
                row.update(windows_memory(game_pid))
                row["sampled_pid"] = game_pid
                print("MEMORY_POINT " + json.dumps(row, ensure_ascii=False), flush=True)
            else:
                print(line.rstrip(), flush=True)
        return proc.wait()
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait()

if __name__ == "__main__":
    sys.exit(main())
