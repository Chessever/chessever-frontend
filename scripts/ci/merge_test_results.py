#!/usr/bin/env python3
"""Merge what the test shards reported into one verdict.

    merge_test_results.py <reports dir> <shards> <out dir>

Passes only when every shard finished, every test file ran at least one test,
no test failed, and the suite is within its budget.
"""
import os
import sys
from pathlib import Path

from read_test_report import read_run, running_seconds
from run_tests import ROOT, shard_files, test_files

# The suite must not grow back: it once had 880 files and took hours. Over
# budget, merge or delete tests. Only the owner raises these numbers.
MAX_FILES = 560
MAX_WIDGET_FILES = 62
MAX_SECONDS = 330  # All shards together, without compiling. About 200 in December 2026.


def over_budget(files, seconds, root=ROOT):
    widgets = sum("testWidgets(" in (root / f).read_text(errors="replace") for f in files)
    found = [("test files", len(files), MAX_FILES), ("files with widget tests", widgets, MAX_WIDGET_FILES),
             ("seconds of running tests", round(seconds), MAX_SECONDS)]
    return [f"{count} {what}, the budget is {limit}." for what, count, limit in found if count > limit]


def merge(reports, shards, files):
    """Return (problems, failures, tests, skipped, seconds)."""
    problems, failures, count, skipped, seconds = [], {}, 0, 0, 0
    for shard in range(shards):
        folder = reports / f"shard-{shard}"
        failed, ran, tests, skips, wrong = read_run(folder)
        problems += [f"Shard {shard} {p}" for p in wrong]
        failures.update(failed)
        count += tests
        skipped += skips
        seconds += running_seconds(folder / "report.json")
        missing = [f for f in shard_files(files, shard, shards) if f not in ran]
        if missing:
            shown = ", ".join(missing[:10]) + (" ..." if len(missing) > 10 else "")
            problems.append(f"Shard {shard} ran no test from {len(missing)} files: {shown}")
    if not files:
        problems.append("No test files found.")
    return problems, failures, count, skipped, seconds


def describe(problems, failures, budget, count, skipped, seconds, files):
    out = []
    if problems:
        out.append("FAILED: the run is incomplete, so it proves nothing until this is fixed.")
        out += [f"  {p}" for p in problems]
    if failures:
        out.append(f"FAILED: {len(failures)} tests.")
        out += [f"  {name}" + ("" if how == "failed" else f"  [{how}]") for name, how in sorted(failures.items())]
    if budget:
        out.append("OVER BUDGET: merge or delete tests, see docs/ci/tests.md.")
        out += [f"  {line}" for line in budget]
    if not out:
        out.append("PASSED.")
    out += ["", f"{count} tests in {files} files, {round(seconds)} s of running tests, {skipped} skipped."]
    return "\n".join(out)


def main():
    reports, shards, out = Path(sys.argv[1]), int(sys.argv[2]), Path(sys.argv[3])
    files = test_files()
    problems, failures, count, skipped, seconds = merge(reports, shards, files)
    budget = over_budget(files, seconds)
    text = describe(problems, failures, budget, count, skipped, seconds, len(files))
    print(text)
    out.mkdir(parents=True, exist_ok=True)
    (out / "summary.txt").write_text(text + "\n")
    (out / "failures.txt").write_text("".join(f"{name}\n" for name in sorted(failures)))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as handle:
            handle.write(f"```text\n{text}\n```\n")
    return 1 if problems or failures or budget else 0


if __name__ == "__main__":
    sys.exit(main())
