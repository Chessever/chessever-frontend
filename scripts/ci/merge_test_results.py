#!/usr/bin/env python3
"""Merge what the test shards reported into one verdict.

    merge_test_results.py <reports dir> <shards> <out dir>

Passes only when every shard finished, every test file ran at least one test,
and each failure is listed in test/ci/known_failures.txt, both here and where
the branch left stable: a branch cannot excuse its own failures.
"""
import os
import subprocess
import sys
from pathlib import Path

from run_tests import ROOT, shard_files, test_files
from test_report import read_run

KNOWN = ROOT / "test/ci/known_failures.txt"


def read_known(text):
    """Return {"<file> :: <test name>": "fail" or "flaky"}."""
    known = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        kind, _, name = line.partition(" ")
        if kind not in ("fail", "flaky") or " :: " not in name:
            raise ValueError(f"known_failures.txt: cannot read this line: {line}")
        known[name] = kind
    return known


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def split_added(known, base):
    """Return (entries that count, entries the branch added)."""
    counts = {name: kind for name, kind in known.items() if name in base}
    return counts, sorted(known.keys() - base.keys())


def merge(reports, shards, files, known):
    """Return (problems, new failures, known failures seen, known ones that passed, tests, skipped)."""
    problems, failures, count, skipped = [], {}, 0, 0
    for shard in range(shards):
        failed, ran, tests, skips, wrong = read_run(reports / f"shard-{shard}")
        problems += [f"Shard {shard} {p}" for p in wrong]
        failures.update(failed)
        count += tests
        skipped += skips
        missing = [f for f in shard_files(files, shard, shards) if f not in ran]
        if missing:
            shown = ", ".join(missing[:10]) + (" ..." if len(missing) > 10 else "")
            problems.append(f"Shard {shard} ran no test from {len(missing)} files: {shown}")
    if not files:
        problems.append("No test files found.")
    new = {name: how for name, how in failures.items() if name not in known}
    seen = sorted(known.keys() & failures.keys())
    passed = sorted(name for name, kind in known.items() if kind == "fail" and name not in failures)
    return problems, new, seen, passed, count, skipped


def describe(problems, new, seen, passed, count, skipped, files, added=(), deleted=()):
    out = []
    if problems:
        out.append("FAILED: the run is incomplete, so it proves nothing until this is fixed.")
        out += [f"  {p}" for p in problems]
    elif new:
        out.append(f"FAILED: {len(new)} new failures.")
    else:
        out.append("PASSED: no new failures.")
    if new:
        out += ["", f"New failures ({len(new)}):"]
        out += [f"  {name}" + ("" if how == "failed" else f"  [{how}]") for name, how in sorted(new.items())]
    if passed and not problems:
        out += ["", f"Known failures that passed ({len(passed)}). If you fixed them, delete their lines:"]
        out += [f"  {name}" for name in passed]
    if added:
        out += ["", f"Known failures this branch adds ({len(added)}). They excuse nothing until they are on stable:"]
        out += [f"  {name}" for name in added]
    if deleted:
        out += ["", f"Test files this branch deletes or renames ({len(deleted)}):"]
        out += [f"  {line}" for line in deleted]
    out += ["", f"{count} tests in {files} files, {len(seen)} known failures, {skipped} skipped."]
    return "\n".join(out)


def main():
    reports, shards, out = Path(sys.argv[1]), int(sys.argv[2]), Path(sys.argv[3])
    files = test_files()
    base = git("merge-base", "origin/stable", "HEAD").strip()
    listed = KNOWN.relative_to(ROOT).as_posix()
    base_known = read_known(git("show", f"{base}:{listed}"))
    known, added = split_added(read_known(KNOWN.read_text()), base_known)
    deleted = git("diff", "--name-status", "--diff-filter=DR", "-M", base, "HEAD", "--", "test/*_test.dart").splitlines()
    verdict = merge(reports, shards, files, known)
    problems, new = verdict[:2]
    text = describe(*verdict, len(files), added, deleted)
    print(text)
    out.mkdir(parents=True, exist_ok=True)
    (out / "summary.txt").write_text(text + "\n")
    (out / "new_failures.txt").write_text("".join(f"{name}\n" for name in sorted(new)))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as handle:
            handle.write(f"```text\n{text}\n```\n")
    return 1 if problems or new else 0


if __name__ == "__main__":
    sys.exit(main())
