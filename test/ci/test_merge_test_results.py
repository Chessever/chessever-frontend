import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/ci"))

import merge_test_results as results


def report(files, fail=(), done=True, unfinished=()):
    """A report in the shape `flutter test --file-reporter json:` writes."""
    events, next_id = [{"type": "start", "protocolVersion": "0.1.1"}], 0
    for file in files:
        suite = {"id": next_id, "platform": "vm", "path": f"/home/runner/work/app/app/{file}"}
        events.append({"type": "suite", "suite": suite})
        names = [(f"loading {file}", True), ("works", False)]
        for name, hidden in names:
            next_id += 1
            events.append({"type": "testStart", "test": {"id": next_id, "name": name, "suiteID": suite["id"]}})
            if file in unfinished and not hidden:
                continue
            result = "failure" if file in fail and not hidden else "success"
            events.append({"type": "testDone", "testID": next_id, "result": result, "hidden": hidden})
        next_id += 1
    if done:
        events.append({"type": "done", "success": not fail})
    return "\n".join(json.dumps(e) for e in events)


class MergeTest(unittest.TestCase):
    files = [f"test/{name}_test.dart" for name in "abcd"]

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.reports = Path(folder.name)

    def shard(self, shard, code=None, text=None, **options):
        folder = self.reports / f"shard-{shard}"
        folder.mkdir()
        mine = results.shard_files(self.files, shard, 2)
        code = str(code if code is not None else int(bool(options.get("fail"))))
        # A failed file runs again alone; here it fails the same way.
        for name in ("report", "alone"):
            (folder / f"{name}.json").write_text(report(mine, **options) if text is None else text)
            (folder / f"{name}.exit").write_text(code)

    def merge(self, known=()):
        return results.merge(self.reports, 2, self.files, dict.fromkeys(known, "fail"))

    def test_every_file_is_in_exactly_one_shard(self):
        split = [f for shard in range(3) for f in results.shard_files(self.files, shard, 3)]
        self.assertEqual(sorted(split), self.files)

    def test_all_green(self):
        self.shard(0)
        self.shard(1)
        self.assertEqual(self.merge(), ([], {}, [], [], 4, 0))

    def test_new_failure_is_named(self):
        self.shard(0, fail=["test/a_test.dart"])
        self.shard(1)
        problems, new = self.merge()[:2]
        self.assertEqual((problems, new), ([], {"test/a_test.dart :: works": "failed"}))

    def test_the_run_alone_decides(self):
        self.shard(0, fail=["test/a_test.dart"])
        self.shard(1)
        alone = self.reports / "shard-0/alone.json"
        (self.reports / "shard-0/alone.exit").write_text("0")
        alone.write_text(report(["test/a_test.dart"]))
        self.assertEqual(self.merge()[:2], ([], {}))
        alone.write_text(report(["test/c_test.dart"]))
        self.assertIn("did not run again alone: test/a_test.dart", self.merge()[0][0])
        alone.unlink()
        self.assertIn("sent no alone.json", self.merge()[0][0])

    def test_code_that_does_not_compile(self):
        self.shard(0)
        self.shard(1)
        (self.reports / "shard-0/compile_error.txt").write_text("lib/a.dart:1:1: Error: no")
        self.assertIn("Shard 0 does not compile: lib/a.dart", self.merge()[0][0])

    def test_known_failure_is_not_new(self):
        self.shard(0, fail=["test/a_test.dart"])
        self.shard(1)
        problems, new, seen, passed = self.merge(["test/a_test.dart :: works", "test/b_test.dart :: works"])[:4]
        self.assertEqual((problems, new), ([], {}))
        self.assertEqual((seen, passed), (["test/a_test.dart :: works"], ["test/b_test.dart :: works"]))

    def test_shard_without_report(self):
        self.shard(0)
        self.assertIn("Shard 1 sent no report.json", self.merge()[0][0])

    def test_empty_report(self):
        self.shard(0)
        self.shard(1, text="")
        self.assertIn("no total", self.merge()[0][0])

    def test_shard_without_total(self):
        self.shard(0)
        self.shard(1, done=False)
        self.assertIn("no total", self.merge()[0][0])

    def test_interrupted_shard(self):
        self.shard(0)
        self.shard(1, text=report(["test/b_test.dart", "test/d_test.dart"], done=False) + '\n{"type":"done","success":null}')
        self.assertIn("no total", self.merge()[0][0])

    def test_test_that_never_finished(self):
        self.shard(0, unfinished=["test/a_test.dart"], code=1)
        self.shard(1)
        self.assertEqual(self.merge()[1], {"test/a_test.dart :: works": "never finished"})

    def test_file_that_did_not_run(self):
        self.shard(0, text=report(["test/a_test.dart"]))
        self.shard(1)
        self.assertIn("test/c_test.dart", self.merge()[0][0])

    def test_file_that_did_not_load(self):
        text = report(["test/a_test.dart", "test/c_test.dart"]).replace(
            '"testID": 1, "result": "success"', '"testID": 1, "result": "error"')
        self.shard(0, text=text, code=1)
        self.shard(1)
        self.assertEqual(self.merge()[1], {"test/a_test.dart :: (the file did not load)": "failed"})

    def test_error_after_the_test_passed(self):
        late = '\n{"type": "error", "testID": 2, "error": "late"}\n'
        done = '{"type": "done", "success": false}'
        self.shard(0, text=report(["test/a_test.dart", "test/c_test.dart"], done=False) + late + done, code=1)
        self.shard(1)
        self.assertEqual(self.merge()[1], {"test/a_test.dart :: works": "failed after it had finished"})

    def test_ordinary_test_called_loading(self):
        text = report(["test/a_test.dart", "test/c_test.dart"], fail=["test/a_test.dart"])
        self.shard(0, text=text.replace('"works"', '"loading shows a \u2028 skeleton"'), code=1)
        self.shard(1)
        self.assertEqual(list(self.merge()[1]), ["test/a_test.dart :: loading shows a skeleton"])

    def test_exit_code_that_does_not_match(self):
        self.shard(0, code=137)
        self.shard(1)
        self.assertIn("exit code 137", self.merge()[0][0])

    def test_flaky_failure_may_pass_or_fail(self):
        self.shard(0, fail=["test/a_test.dart"])
        self.shard(1)
        known = results.read_known("# why\n\nflaky test/a_test.dart :: works\nflaky test/b_test.dart :: works\n")
        self.assertEqual(results.merge(self.reports, 2, self.files, known)[:4],
                         ([], {}, ["test/a_test.dart :: works"], []))

    def test_branch_cannot_excuse_its_own_failure(self):
        known, added = results.split_added({"a :: x": "fail", "b :: y": "fail"}, {"a :: x": "fail", "c :: z": "fail"})
        self.assertEqual((known, added), ({"a :: x": "fail"}, ["b :: y"]))

    def test_unreadable_known_line(self):
        for line in ("skip test/a_test.dart :: works", "fail test/a_test.dart"):
            with self.assertRaises(ValueError):
                results.read_known(line)


if __name__ == "__main__":
    unittest.main()
