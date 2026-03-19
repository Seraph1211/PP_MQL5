#!/usr/bin/env python3
import os
import signal
import subprocess
import sys
import time
from pathlib import Path


WORKSPACE = Path(__file__).resolve().parents[1]  # .../MQL5

# 固定你的安装路径（你这套环境已经验证过可用）
WINEPREFIX = "/Users/seraph/Library/Application Support/net.metaquotes.wine.metatrader5"
WINE_BIN = "/Applications/MetaTrader 5.app/Contents/SharedSupport/wine/bin"
METAEDITOR_EXE = (
    "/Users/seraph/Library/Application Support/net.metaquotes.wine.metatrader5/"
    "drive_c/Program Files/MetaTrader 5/metaeditor64.exe"
)


WATCH_DIRS = [
    WORKSPACE / "Experts",
    WORKSPACE / "Indicators",
    WORKSPACE / "Scripts",
]


def iter_mq5_files() -> list[Path]:
    files: list[Path] = []
    for d in WATCH_DIRS:
        if not d.exists():
            continue
        files.extend(d.rglob("*.mq5"))
    return files


def rel_to_mt5_c_path(mq5_path: Path) -> str:
    rel = mq5_path.resolve().relative_to(WORKSPACE.resolve()).as_posix()
    # 注意：MetaEditor 运行在 Wine 的 C: 盘视角
    return f"C:/Program Files/MetaTrader 5/MQL5/{rel}"


def compile_mq5(mq5_path: Path) -> int:
    c_path = rel_to_mt5_c_path(mq5_path)
    cmd = (
        f"export WINEPREFIX=\"{WINEPREFIX}\"; "
        f"export PATH=\"{WINE_BIN}:$PATH\"; "
        f"wine64 \"{METAEDITOR_EXE}\" /compile:\"{c_path}\""
    )
    p = subprocess.run(["/bin/zsh", "-lc", cmd], cwd=str(WORKSPACE))
    return int(p.returncode)


def main() -> int:
    stop = False

    def _stop(*_args):
        nonlocal stop
        stop = True

    signal.signal(signal.SIGINT, _stop)
    signal.signal(signal.SIGTERM, _stop)

    print("MT5 AutoBuild: started", flush=True)

    mtimes: dict[Path, float] = {}
    last_compile_at: dict[Path, float] = {}

    # 初次扫描
    for f in iter_mq5_files():
        try:
            mtimes[f] = f.stat().st_mtime
        except FileNotFoundError:
            pass

    print("MT5 AutoBuild: watching", flush=True)

    poll_interval_sec = 0.5
    debounce_sec = 0.8

    while not stop:
        # 允许新增文件
        for f in iter_mq5_files():
            mtimes.setdefault(f, 0.0)

        for f in list(mtimes.keys()):
            try:
                m = f.stat().st_mtime
            except FileNotFoundError:
                mtimes.pop(f, None)
                last_compile_at.pop(f, None)
                continue

            if m != mtimes[f]:
                mtimes[f] = m
                now = time.time()
                if now - last_compile_at.get(f, 0.0) < debounce_sec:
                    continue
                last_compile_at[f] = now

                rel = f.resolve().relative_to(WORKSPACE.resolve()).as_posix()
                print(f"MT5 AutoBuild: detected save -> compile {rel}", flush=True)
                rc = compile_mq5(f)
                if rc == 0:
                    print(f"MT5 AutoBuild: OK {rel}", flush=True)
                else:
                    print(f"MT5 AutoBuild: FAIL({rc}) {rel}", flush=True)

        time.sleep(poll_interval_sec)

    print("MT5 AutoBuild: stopped", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
