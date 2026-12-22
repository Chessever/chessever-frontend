#!/usr/bin/env python3
"""Run one shard of the Flutter tests: run_tests.py <shard> <shards> <out dir>

Shards are whole files, so each file compiles in only one of them. The out dir
gets the reports for merge_test_results.py, which decides whether the run passed. So this exits 0 after a failing test, and with an error
only when it could not start.
"""
import re
import shutil
import subprocess
import sys
from pathlib import Path

from test_report import read_report

ROOT = Path(__file__).resolve().parents[2]
# One compile for all files, then a separate engine per file, so nothing leaks
# from one file to the next. Without it every file compiles the whole app.
FAST = ["--experimental-faster-testing"]
COMPILE_ERROR = re.compile(r"(^|: )Error: ")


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


def run(files, out, *options, mode=FAST, **kwargs):
    """Run the files together, then every file that failed again on its own."""
    out.mkdir(parents=True, exist_ok=True)
    # Flutter goes on after a compile error, with whatever build is there. So
    # start without one, and stop at the first error it prints.
    shutil.rmtree(ROOT / "build/isolate_spawning_tester", ignore_errors=True)

    def flutter_test(name, some, mode):
        report = out / f"{name}.json"
        process = subprocess.Popen(
            ["flutter", "test", *options, *mode, f"--file-reporter=json:{report}", *some],
            cwd=ROOT, stderr=subprocess.PIPE, text=True, errors="replace", **kwargs,
        )
        broken = False
        for line in process.stderr:
            print(line, end="", file=sys.stderr, flush=True)
            if mode == FAST and COMPILE_ERROR.search(line) and not broken:
                broken = True
                (out / "compile_error.txt").write_text(line)
                process.terminate()
        (out / f"{name}.exit").write_text(f"{process.wait()}\n")
        if broken or not report.is_file():
            return set()
        return {failure.split(" :: ")[0] for failure in read_report(report)[0]}

    if failed := flutter_test("report", files, mode):
        print(f"Running {len(failed)} failed files again, each on its own.", flush=True)
        flutter_test("alone", sorted(failed), [])


def main():
    shard, shards, out = int(sys.argv[1]), int(sys.argv[2]), Path(sys.argv[3])
    files = shard_files(test_files(), shard, shards)
    if not files:
        sys.exit(f"Shard {shard} of {shards} has no test files.")
    print(f"Shard {shard}: {len(files)} test files", flush=True)
    run(files, out, "--no-pub", "--reporter=github", mode=["--concurrency=4"])


if __name__ == "__main__":
    main()
