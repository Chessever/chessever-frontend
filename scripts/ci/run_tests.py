#!/usr/bin/env python3
"""Run one shard of the Flutter tests: run_tests.py <shard> <shards> <out dir>

Shards are whole files, so each file compiles in only one of them. The out dir
gets report.json and exit_code.txt for merge_test_results.py, which decides
whether the run passed. So this exits 0 after a failing test, and with an error
only when it could not start.
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# One compile for all files, then a separate engine per file, so nothing leaks
# from one file to the next. Without it every file compiles the whole app.
FAST = ["--experimental-faster-testing"]


def test_files(root=ROOT):
    return sorted(p.relative_to(root).as_posix() for p in (root / "test").rglob("*_test.dart"))


def shard_files(files, shard, shards, root=ROOT):
    """Give every shard about the same amount of test code."""
    def weight(file):
        path = root / file
        return 2000 + (path.stat().st_size if path.is_file() else 0)

    loads = [[0, n, []] for n in range(shards)]
    for file in sorted(files, key=lambda f: (-weight(f), f)):
        lightest = min(loads)
        lightest[0] += weight(file)
        lightest[2].append(file)
    return sorted(loads[shard][2])


def main():
    shard, shards, out = int(sys.argv[1]), int(sys.argv[2]), Path(sys.argv[3])
    files = shard_files(test_files(), shard, shards)
    if not files:
        sys.exit(f"Shard {shard} of {shards} has no test files.")
    out.mkdir(parents=True, exist_ok=True)
    print(f"Shard {shard}: {len(files)} test files", flush=True)
    code = subprocess.run(
        ["flutter", "test", "--no-pub", *FAST, "--reporter=github",
         f"--file-reporter=json:{out / 'report.json'}", *files],
        cwd=ROOT,
    ).returncode
    (out / "exit_code.txt").write_text(f"{code}\n")


if __name__ == "__main__":
    main()
