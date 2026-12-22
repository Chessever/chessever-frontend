#!/usr/bin/env python3
"""Merge what the test shards reported into one verdict.

    merge_test_results.py <reports dir> <shards> <out dir>

Passes only when every shard finished, every test file ran at least one test,
and each failure is listed in test/ci/known_failures.txt, both here and where
the branch left stable: a branch cannot excuse its own failures.
"""
import json
import os
import subprocess
import sys
from pathlib import Path

from run_tests import ROOT, shard_files, test_files

KNOWN = ROOT / "test/ci/known_failures.txt"


def relative(path):
    """The runner reports absolute paths; keep the part from `test/` on."""
    path = path.replace("\\", "/")
    return path if path.startswith("test/") else "test/" + path.split("/test/", 1)[-1]


def one_line(name):
    return " ".join(name.split())


def read_report(path):
    """Return (failures, files that ran a test, tests, skipped tests, finished)."""
    suites, tests, running, failures, ran = {}, {}, set(), {}, set()
    count, skipped, finished = 0, 0, False
    for line in path.read_text(errors="replace").split("\n"):
        try:
            event = json.loads(line)
        except ValueError:
            continue  # A crash can cut the last line short; `finished` catches it.
        if not isinstance(event, dict):
            continue
        kind = event.get("type")
        if kind == "suite":
            suites[event["suite"]["id"]] = relative(event["suite"]["path"])
        elif kind == "testStart":
            test = event["test"]
            file, name = suites[test["suiteID"]], one_line(test["name"])
            # A file that does not compile fails as a test called "loading <path>".
            if name.startswith("loading ") and name.endswith(file):
                name = "(the file did not load)"
            tests[test["id"]] = (file, f"{file} :: {name}")
            running.add(test["id"])
        elif kind == "testDone":
            running.discard(event["testID"])
            file, name = tests[event["testID"]]
            if event["result"] != "success":
                failures[name] = "failed"
            elif event.get("hidden"):
                continue
            ran.add(file)
            count += 1
            skipped += bool(event.get("skipped"))
        elif kind == "error" and event["testID"] not in running:
            # Work the test left behind threw after `testDone` said success.
            failures.setdefault(tests[event["testID"]][1], "failed after it had finished")
        elif kind == "done":
            # `success` is null when the run was interrupted.
            finished = event.get("success") is not None
    for file, name in (tests[test] for test in running):
        failures[name] = "never finished"
        ran.add(file)
    return failures, ran, count, skipped, finished


def read_errors(path):
    """Return {"<file> :: <test name>": the error text}."""
    suites, tests, errors = {}, {}, {}
    for line in path.read_text(errors="replace").split("\n"):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        kind = event.get("type") if isinstance(event, dict) else None
        if kind == "suite":
            suites[event["suite"]["id"]] = relative(event["suite"]["path"])
        elif kind == "testStart":
            tests[event["test"]["id"]] = f"{suites[event['test']['suiteID']]} :: {one_line(event['test']['name'])}"
        elif kind == "error":
            name = tests[event["testID"]]
            errors[name] = errors.get(name, "") + f"{event['error']}\n{event['stackTrace']}\n"
    return errors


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
        folder = reports / f"shard-{shard}"
        report, code_file = folder / "report.json", folder / "exit_code.txt"
        if not report.is_file():
            problems.append(f"Shard {shard} sent no report: it crashed or never started.")
            continue
        failed, ran, tests, skips, finished = read_report(report)
        failures.update(failed)
        count += tests
        skipped += skips
        if not finished:
            problems.append(f"Shard {shard} stopped before the end: its report has no total.")
        code = code_file.read_text().strip() if code_file.is_file() else "none"
        if code != ("1" if failed else "0"):
            problems.append(f"Shard {shard} has {len(failed)} failures but exit code {code}.")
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
