#!/usr/bin/env python3
"""Pick and run the tests for the current change. Use scripts/quick_tests.sh."""
import argparse
import os
import re
import subprocess
import sys
import tempfile
import time
from collections import defaultdict, deque
from pathlib import Path

from read_test_report import read_errors, read_run
from run_tests import ROOT, run, test_files

CORE = ROOT / "test/ci/core_tests.txt"
# Files picked by nearness, on top of the core set and the changed tests. Files
# that build widgets are much slower to run than plain Dart ones.
NEAREST_PLAIN, NEAREST_WIDGET = 40, 12

IMPORT = re.compile(r"""^\s*(?:import|export|part)\s+(?!of\b)(['"][^;]+);""", re.M)
QUOTED = re.compile(r"""['"]([^'"\n]+)['"]""")
ASSET = re.compile(r"""['"]((?:assets|lib|test|shaders|supabase|config)/[^'"\n$]+)['"]""")


def import_graph(root=ROOT):
    """Return {file or asset: the Dart files that import or name it}.

    A deleted file keeps its importers, because the import line is still there.
    """
    package = re.search(r"^name:\s*(\S+)", (root / "pubspec.yaml").read_text(), re.M)[1]
    users = defaultdict(set)
    for path in (p for top in ("lib", "test") for p in (root / top).rglob("*.dart")):
        file, text = path.relative_to(root).as_posix(), path.read_text(errors="replace")
        for line in IMPORT.findall(text):
            for uri in QUOTED.findall(line):
                if uri.startswith(f"package:{package}/"):
                    users["lib/" + uri.split("/", 1)[1]].add(file)
                elif ":" not in uri:
                    users[os.path.normpath(os.path.join(os.path.dirname(file), uri))].add(file)
        for name in ASSET.findall(text):
            users[os.path.normpath(name)].add(file)
    return users


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def changed_files(ref):
    base = git("merge-base", ref, "HEAD").strip()
    changed = git("diff", "--name-only", "--no-renames", "-z", base).split("\0")
    return sorted({f for f in changed + git("ls-files", "-o", "--exclude-standard", "-z").split("\0") if f})


def distances(changed, users, tests):
    """Return {test file: steps to the nearest changed file}."""
    steps = {f: 0 for f in changed}
    for config in (f for f in changed if f.endswith("flutter_test_config.dart")):
        folder = os.path.dirname(config) + "/"
        steps.update({t: 1 for t in tests if t.startswith(folder) and t not in steps})
    queue = deque(steps)
    while queue:
        file = queue.popleft()
        for user in users.get(file, ()):
            if user not in steps:
                steps[user] = steps[file] + 1
                queue.append(user)
    return {t: steps[t] for t in tests if t in steps}


def builds_widgets(test):
    return "testWidgets(" in (ROOT / test).read_text(errors="replace")


def choose(changed, users, tests, core):
    """Return (files to run, how many are changed tests, nearest, left out)."""
    steps = distances(changed, users, tests)
    fan_out = defaultdict(int)
    for importers in users.values():
        for file in importers:
            fan_out[file] += 1
    own = [t for t in tests if steps.get(t) == 0]
    # Equally near: a test that imports little is more likely about the change.
    near = sorted((t for t in steps if steps[t] and t not in core), key=lambda t: (steps[t], fan_out[t], t))
    slow = [t for t in near if builds_widgets(t)]
    picked = [t for t in near if t not in slow][:NEAREST_PLAIN] + slow[:NEAREST_WIDGET]
    return sorted({*own, *picked, *core}), len(own), len(picked), len(near) - len(picked)


def main():
    parser = argparse.ArgumentParser(prog="scripts/quick_tests.sh")
    parser.add_argument("files", nargs="*", help="run only these test files")
    parser.add_argument("--base", default="origin/stable", help="compare with this commit instead")
    parser.add_argument("--list", action="store_true", help="only show what would run")
    options = parser.parse_args()
    tests = test_files()
    core = [line for line in CORE.read_text().splitlines() if line.startswith("test/")]
    if missing := set(core) - set(tests):
        sys.exit(f"test/ci/core_tests.txt names files that do not exist: {', '.join(sorted(missing))}")
    if options.files:
        files = sorted({os.path.relpath(f, ROOT) for f in options.files})
        if unknown := set(files) - set(tests):
            sys.exit(f"Not test files: {', '.join(sorted(unknown))}")
    else:
        changed = changed_files(options.base)
        files, own, near, left_out = choose(changed, import_graph(), tests, set(core))
        print(f"{len(changed)} changed files. Running {len(files)} test files: "
              f"{own} changed, {near} nearest to the change, {len(core)} core.")
        if left_out:
            print(f"Left out: {left_out} files that reach the change less directly. "
                  "GitHub runs them after the push.")
    if options.list:
        print("\n".join(files))
        return 0

    packages = ROOT / ".dart_tool/package_config.json"
    ready = packages.is_file() and packages.stat().st_mtime >= (ROOT / "pubspec.yaml").stat().st_mtime
    folder = Path(tempfile.mkdtemp(prefix="quick-tests-"))
    log = folder / "output.txt"
    start = time.monotonic()
    sys.stdout.flush()
    with log.open("w") as output:
        run(files, folder, *(["--no-pub"] if ready else []), "--reporter=expanded", stdout=output)
    seconds = round(time.monotonic() - start)
    failed, ran, count, _, problems = read_run(folder)
    if not problems and (missing := set(files) - ran):
        problems.append(f"ran no test from {', '.join(sorted(missing))}")
    errors = read_errors(folder / "alone.json") if failed else {}
    for name in sorted(failed):
        print(f"\nFAILED {name}\n{errors.get(name, failed[name])[:2500]}")
    if problems and ran:
        print(log.read_text(errors="replace")[-3000:])
    if problems:
        print("\n".join(f"FAILED: the run {p}" for p in problems))
    print(f"\n{f'FAILED: {len(failed)} of' if failed else 'FAILED:' if problems else 'PASSED:'} "
          f"{count} tests in {len(files)} files, {seconds} s. Full output: {log}")
    return 1 if failed or problems else 0


if __name__ == "__main__":
    sys.exit(main())
