"""Read what `flutter test --file-reporter=json:` wrote."""
import json
import re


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


def running_seconds(path):
    """How long the tests ran: the report's clock at its last event."""
    times = re.findall(r'"time":(\d+)', path.read_text(errors="replace")) if path.is_file() else []
    return int(times[-1]) / 1000 if times else 0


def read_run(folder):
    """Return (failures, files that ran a test, tests, skipped tests, problems) of run_tests.run.

    A file that failed in the shared run was run again alone, and that decides.
    """
    failures, ran, count, skipped, problems = {}, set(), 0, 0, []
    broken = folder / "compile_error.txt"
    if broken.is_file():
        return failures, ran, count, skipped, [f"does not compile: {broken.read_text().strip()}"]
    for name in ("report", "alone"):
        report, code_file = folder / f"{name}.json", folder / f"{name}.exit"
        if name == "alone" and not failures:
            break
        if not report.is_file():
            problems.append(f"sent no {name}.json: it crashed or never started.")
            break
        failed, files, tests, skips, finished = read_report(report)
        if name == "alone":
            if missing := {f.split(" :: ")[0] for f in failures} - files:
                problems.append(f"did not run again alone: {', '.join(sorted(missing))}")
            failures = failed
        else:
            failures, ran, count, skipped = failed, files, tests, skips
        if not finished:
            problems.append(f"stopped before the end: {name}.json has no total.")
        code = code_file.read_text().strip() if code_file.is_file() else "none"
        if code != ("1" if failed else "0"):
            problems.append(f"has {len(failed)} failures in {name}.json but exit code {code}.")
    return failures, ran, count, skipped, problems


def read_errors(path):
    """Return {"<file> :: <test name>": what it printed about its first error}."""
    suites, tests, errors, details = {}, {}, {}, {}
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
        elif kind == "print" and "EXCEPTION CAUGHT" in event["message"]:
            details.setdefault(tests[event["testID"]], event["message"])
        elif kind == "error":
            errors.setdefault(tests[event["testID"]], f"{event['error']}\n{event['stackTrace']}")
    return {**errors, **details}
