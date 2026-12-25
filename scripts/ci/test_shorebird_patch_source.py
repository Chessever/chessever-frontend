import json
import os
import subprocess
import tempfile
import unittest

import shorebird_patch_source as sps


def run(*args, cwd):
    subprocess.run(args, cwd=cwd, check=True, capture_output=True, text=True)


class RepoTest(unittest.TestCase):
    """A scratch repo: release 1.0.1+2 tagged, then stable moves on."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = self.tmp.name
        self.old_cwd = os.getcwd()
        os.chdir(self.repo)
        run('git', 'init', '-q', '-b', 'stable', cwd=self.repo)
        run('git', 'config', 'user.email', 'ci@example.invalid', cwd=self.repo)
        run('git', 'config', 'user.name', 'ci', cwd=self.repo)
        self.write('pubspec.yaml', 'name: app\nversion: 1.0.1+2\n\ndependencies:\n  a: 1\n')
        self.write('lib/main.dart', 'void main() {}\n')
        self.write('ios/Runner/AppDelegate.swift', '// app\n')
        self.write('pubspec.lock', 'a: 1\n')
        self.commit('release 1.0.1')
        run('git', 'tag', 'shorebird/1.0.1+2', cwd=self.repo)
        self.write('pubspec.yaml', 'name: app\nversion: 1.0.2+3\n\ndependencies:\n  a: 1\n')
        self.commit('release 1.0.2')
        run('git', 'tag', 'shorebird/1.0.2+3', cwd=self.repo)

    def tearDown(self):
        os.chdir(self.old_cwd)
        self.tmp.cleanup()

    def write(self, path, text):
        full = os.path.join(self.repo, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, 'w') as handle:
            handle.write(text)

    def commit(self, message):
        run('git', 'add', '-A', cwd=self.repo)
        run('git', 'commit', '-q', '-m', message, cwd=self.repo)
        return subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=self.repo,
                              capture_output=True, text=True).stdout.strip()

    def test_latest_is_the_highest_tag(self):
        self.assertEqual(sps.resolve_releases('latest', sps.released_versions()), ['1.0.2+3'])

    def test_named_releases_must_be_tagged(self):
        available = sps.released_versions()
        self.assertEqual(sps.resolve_releases('1.0.2+3, 1.0.1+2', available),
                         ['1.0.1+2', '1.0.2+3'])
        with self.assertRaises(sps.PatchSourceError):
            sps.resolve_releases('9.9.9+9', available)
        with self.assertRaises(sps.PatchSourceError):
            sps.resolve_releases('1.0.2', available)

    def test_a_dart_fix_applies_to_an_older_release_despite_the_version_bump(self):
        self.write('pubspec.yaml', 'name: app\nversion: 1.0.3+4\n\ndependencies:\n  a: 1\n')
        self.write('lib/main.dart', 'void main() { print(1); }\n')
        fix = self.commit('fix (1.0.3)')
        changed = sps.prepare('1.0.1+2', [fix])
        self.assertEqual(changed, ['lib/main.dart'])
        with open('pubspec.yaml') as handle:
            self.assertIn('version: 1.0.1+2', handle.read())
        with open('lib/main.dart') as handle:
            self.assertIn('print(1)', handle.read())

    def test_a_conflicting_fix_is_skipped(self):
        self.write('lib/main.dart', 'void main() { stable(); }\n')
        self.commit('stable moved on')
        self.write('lib/main.dart', 'void main() { stable(); fix(); }\n')
        fix = self.commit('fix on top')
        with self.assertRaises(sps.PatchSourceError) as caught:
            sps.prepare('1.0.1+2', [fix])
        self.assertEqual(caught.exception.code, sps.EXIT_CONFLICT)

    def test_native_changes_need_a_store_release(self):
        self.write('ios/Runner/AppDelegate.swift', '// changed\n')
        fix = self.commit('native fix')
        with self.assertRaises(sps.PatchSourceError) as caught:
            sps.prepare('1.0.2+3', [fix])
        self.assertEqual(caught.exception.code, sps.EXIT_NEEDS_STORE_RELEASE)
        self.assertIn('store release', str(caught.exception))

    def test_dependency_changes_need_an_explicit_allow(self):
        self.write('pubspec.lock', 'a: 2\n')
        fix = self.commit('bump a')
        with self.assertRaises(sps.PatchSourceError) as caught:
            sps.prepare('1.0.2+3', [fix])
        self.assertEqual(caught.exception.code, sps.EXIT_NEEDS_STORE_RELEASE)
        self.assertEqual(sps.prepare('1.0.2+3', [fix], allow_dependency_changes=True),
                         ['pubspec.lock'])

    def test_vendored_native_code_needs_a_store_release(self):
        for path in ('third_party/file_picker/ios/file_picker/F.swift',
                     'third_party/file_picker/android/src/main/F.kt'):
            self.write(path, '// changed\n')
            fix = self.commit('native ' + path)
            with self.assertRaises(sps.PatchSourceError) as caught:
                sps.prepare('1.0.2+3', [fix])
            self.assertEqual(caught.exception.code, sps.EXIT_NEEDS_STORE_RELEASE)
            run('git', 'checkout', '-q', '-f', 'stable', cwd=self.repo)

    def test_native_date_is_the_recorded_one_or_the_tag_day(self):
        run('git', 'tag', '-a', 'shorebird/1.0.3+4', '-m', 'r', '-m', 'native_date: 1797909437',
            cwd=self.repo)
        self.assertEqual(sps.native_date('1.0.3+4'), 1797909437)
        self.assertGreater(sps.native_date('1.0.2+3'), 1700000000)
        with self.assertRaises(sps.PatchSourceError):
            sps.native_date('9.9.9+9')

    def test_drift_names_a_changed_build_script_and_xcode(self):
        run('git', 'tag', '-a', 'shorebird/1.0.3+4', '-m', 'r', '-m', 'ios_xcode: 27.1 27B1',
            cwd=self.repo)
        self.assertEqual(sps.drift('1.0.3+4', '27.1 27B1'), [])
        self.write('scripts/ci/mobile_flutter_build.sh', 'changed\n')
        self.commit('script')
        self.assertEqual(len(sps.drift('1.0.3+4', '27.2 27C1')), 2)

    def test_a_release_branch_is_used_when_no_commits_are_given(self):
        run('git', 'checkout', '-q', '-b', 'release/1.0.1+2', 'shorebird/1.0.1+2', cwd=self.repo)
        self.write('lib/main.dart', 'void main() { hotfix(); }\n')
        self.commit('hotfix')
        run('git', 'update-ref', 'refs/remotes/origin/release/1.0.1+2', 'HEAD', cwd=self.repo)
        run('git', 'checkout', '-q', 'stable', cwd=self.repo)
        self.assertEqual(sps.prepare('1.0.1+2', []), ['lib/main.dart'])

    def code_version(self, version, extra=''):
        self.write('lib/services/code_version.dart',
                   f"// The version.\n\nconst codeVersion = '{version}';\n{extra}")

    def named(self):
        with open('lib/services/code_version.dart') as handle:
            return sps.CODE_VERSION.search(handle.read())[1]

    def test_a_release_branch_at_stable_keeps_the_releases_own_pubspec_version(self):
        self.write('pubspec.yaml', 'name: app\nversion: 1.2.0+9\n\ndependencies:\n  a: 1\n')
        self.code_version('1.2.0')
        self.commit('stable moved on (1.2.0)')
        run('git', 'update-ref', 'refs/remotes/origin/release/1.0.1+2', 'HEAD', cwd=self.repo)
        self.assertEqual(sps.prepare('1.0.1+2', []), ['lib/services/code_version.dart'])
        with open('pubspec.yaml') as handle:
            self.assertIn('version: 1.0.1+2', handle.read())
        # The code is all of 1.2.0, and says so.
        self.assertEqual(self.named(), '1.2.0')

    def test_picked_fixes_name_a_version_only_when_they_are_all_of_it(self):
        self.write('pubspec.yaml', 'name: app\nversion: 1.1.0+5\n\ndependencies:\n  a: 1\n')
        self.code_version('1.1.0')
        self.commit('release 1.1.0')
        run('git', 'tag', 'shorebird/1.1.0+5', cwd=self.repo)
        self.write('lib/feature.dart', '// new\n')
        self.code_version('1.1.1')
        feature = self.commit('feature (1.1.1)')
        self.write('lib/main.dart', 'void main() { fix(); }\n')
        self.code_version('1.1.2')
        fix = self.commit('fix (1.1.2)')
        self.assertEqual(sps.prepare('1.1.0+5', [fix]), ['lib/main.dart'])
        self.assertEqual(self.named(), '1.1.0')
        run('git', 'checkout', '-q', '-f', 'stable', cwd=self.repo)
        sps.prepare('1.1.0+5', [feature, fix])
        self.assertEqual(self.named(), '1.1.2')

    def test_nothing_to_patch_with_is_an_error(self):
        with self.assertRaises(sps.PatchSourceError):
            sps.prepare('1.0.1+2', [])


class PatchNumberTest(unittest.TestCase):
    def listing(self, patches):
        return json.dumps({'status': 'success', 'data': {'patches': patches}})

    def test_a_slow_ios_patch_stops_unless_allowed(self):
        def report(share):
            return ('{"type": "link_debug"}\nnot json\n'
                    f'{{"type": "link_success", "link_percentage": {share}}}\n')
        for share, allowed, level, fine in (
                (97.31, False, 'notice', True), (90.0, False, 'notice', True),
                (89.97, False, 'error', False), (80.5, False, 'error', False),
                (80.5, True, 'warning', True)):
            message, ok = sps.shared_code_message(sps.shared_code(report(share)), allowed)
            self.assertTrue(message.startswith(f'::{level}::'), message)
            self.assertEqual(ok, fine)
        self.assertIn('89.9%', sps.shared_code_message(89.97, False)[0])
        self.assertIsNone(sps.shared_code('{"type": "link_failure"}'))

    def test_shorebird_gets_the_same_ios_limit(self):
        with open(os.path.join(os.path.dirname(__file__), 'mobile_flutter_build.sh')) as script:
            self.assertIn(f'--min-link-percentage={sps.MIN_SHARED_CODE}', script.read())

    def test_newest_live_patch_for_the_platform_and_track(self):
        listing = self.listing([
            {'number': 1, 'platform': 'ios', 'channel': 'stable', 'is_rolled_back': False},
            {'number': 2, 'platform': 'android', 'channel': 'stable', 'is_rolled_back': False},
            {'number': 3, 'platform': 'ios', 'channel': 'beta', 'is_rolled_back': False},
            {'number': 4, 'platform': 'ios', 'channel': 'stable', 'is_rolled_back': True},
        ])
        self.assertEqual(sps.patch_number(listing, 'ios', 'stable'), 1)
        self.assertEqual(sps.patch_number(listing, 'android', 'stable'), 2)
        with self.assertRaises(sps.PatchSourceError):
            sps.patch_number(listing, 'android', 'beta')

    def test_a_failed_listing_is_an_error(self):
        with self.assertRaises(sps.PatchSourceError):
            sps.patch_number(json.dumps({'status': 'error'}), 'ios', 'stable')


if __name__ == '__main__':
    unittest.main()
