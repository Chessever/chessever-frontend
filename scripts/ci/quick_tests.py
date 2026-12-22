#!/usr/bin/env python3
"""Pick and run the tests for the current change. Use scripts/quick_tests.sh."""
import os
import re
import subprocess
import sys
import tempfile
import time
from collections import defaultdict, deque
from pathlib import Path

from merge_test_results import KNOWN, git, read_errors, read_known, read_report
from run_tests import FAST, ROOT, test_files

CORE = ROOT / "test/ci/core_tests.txt"
# Files picked by nearness, on top of the core set and the changed tests.
NEAREST = 30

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


def changed_files():
    base = git("merge-base", "origin/stable", "HEAD").strip()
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
    picked = near[:NEAREST]
    return sorted({*own, *picked, *core}), len(own), len(picked), len(near) - len(picked)


def main():
    tests = test_files()
    core = [line for line in CORE.read_text().splitlines() if line.startswith("test/")]
    if missing := set(core) - set(tests):
        sys.exit(f"test/ci/core_tests.txt names files that do not exist: {', '.join(sorted(missing))}")
    changed = changed_files()
    files, own, near, left_out = choose(changed, import_graph(), tests, set(core))
    print(f"{len(changed)} changed files. Running {len(files)} test files: "
          f"{own} changed, {near} nearest to the change, {len(core)} core.")
    if left_out:
        print(f"Left out: {left_out} files that reach the change less directly. GitHub runs them after the push.")
    if "--list" in sys.argv[1:]:
        print("\n".join(files))
        return 0

    packages = ROOT / ".dart_tool/package_config.json"
    ready = packages.is_file() and packages.stat().st_mtime >= (ROOT / "pubspec.yaml").stat().st_mtime
    folder = Path(tempfile.mkdtemp(prefix="quick-tests-"))
    report, log = folder / "report.json", folder / "output.txt"
    start = time.monotonic()
    with log.open("w") as output:
        code = subprocess.run(
            ["flutter", "test", *(["--no-pub"] if ready else []), *FAST, "--reporter=expanded",
             f"--file-reporter=json:{report}", *files],
            cwd=ROOT, stdout=output,
        ).returncode
    seconds = round(time.monotonic() - start)
    if not report.is_file():
        print(log.read_text(errors="replace")[-6000:])
        print(f"FAILED: the tests did not start (exit code {code}). Usually the code does not compile.")
        return 1
    failed, ran, count, _, finished = read_report(report)
    known = read_known(KNOWN.read_text())
    new = sorted(failed.keys() - known.keys())
    errors = read_errors(report)
    for name in new:
        print(f"\nFAILED {name}\n{errors.get(name, failed[name])[:2500]}")
    missing = sorted(set(files) - ran)
    if not finished or missing or (code != 0) != bool(failed):
        print(log.read_text(errors="replace")[-3000:])
        print(f"FAILED: the run is incomplete (exit code {code}). No result from: {', '.join(missing) or 'the end'}")
        return 1
    print(f"\n{'FAILED: ' + str(len(new)) + ' of' if new else 'PASSED:'} {count} tests in {len(files)} files, "
          f"{seconds} s. Full output: {log}")
    return 1 if new else 0


if __name__ == "__main__":
    sys.exit(main())
