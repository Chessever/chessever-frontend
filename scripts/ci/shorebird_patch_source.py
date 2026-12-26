#!/usr/bin/env python3
"""Pick Shorebird releases to patch and rebuild each one's own source.

A patch belongs to exactly one release (version+build), so it is built from
the commit that release was built from (the `shorebird/<version+build>` tag
mobile-release.yml pushes) plus the fix, or from a `release/<version+build>`
branch that starts there. That branch may simply be a commit of stable: a patch
that carries everything stable has.

pubspec.yaml always keeps the release's own version (Shorebird compares it).
The version the code names (lib/services/code_version.dart, which the store
dialog compares) moves on only when the patch carries that whole version: a
phone with a few picked fixes is still offered the store's.

  releases --requested latest|V[,V...]   JSON list of release versions
  prepare --release V [--commits "A B"]  check out the tag and apply the fix
          [--allow-dependency-changes]   commits (or origin/release/V); exit
                                         3 on a conflict, 4 when the result
                                         needs a store release
  drift --release V [--xcode X]          warn about a changed build script
                                         or Xcode since the release
  native-date --release V                the date its native code carries
  patch-number --platform P --track T    newest live patch number, from
                                         `shorebird patches list --json` on stdin
  shared-code --report F [--allow-slow]  how much of an iOS patch runs at full
                                         speed; exit 5 when it is too little

Called by .github/workflows/mobile-patch.yml; tests in
test_shorebird_patch_source.py.
"""
import argparse
import json
import os
import re
import subprocess
import sys

TAG_PREFIX = 'shorebird/'
VERSION = re.compile(r'^(\d+)\.(\d+)\.(\d+)\+(\d+)$')

# Paths a patch can never change: native code, native project files and the
# watch app. pubspec.lock is checked too: a dependency can bring native code
# (pass --allow-dependency-changes for a Dart-only package change).
NATIVE_PATHS = ('android/', 'ios/', 'watchos/', 'macos/')
# The same inside code this repo carries itself (third_party/file_picker).
VENDORED_NATIVE = re.compile(
    r'^(third_party|packages)/[^/]+/(android|ios|macos|darwin|watchos|src)/')
LOCK_FILE = 'pubspec.lock'
# iOS: the least share of code a patch may share with its release, in percent.
# mobile_flutter_build.sh gives Shorebird the same number.
MIN_SHARED_CODE = 90
EXIT_SLOW_IOS = 5
CODE_VERSION_FILE = 'lib/services/code_version.dart'
CODE_VERSION = re.compile(r"(?m)^const codeVersion = '([^']+)';$")
# What decides whether a patch is a whole version.
APP_SOURCE = ('lib', 'assets', 'third_party', 'packages', 'shorebird.yaml')

EXIT_CONFLICT = 3
EXIT_NEEDS_STORE_RELEASE = 4


class PatchSourceError(Exception):
    def __init__(self, message, code=1):
        super().__init__(message)
        self.code = code


def git(*args, check=True, input_text=None):
    result = subprocess.run(
        ['git', *args], capture_output=True, text=True, input=input_text,
    )
    if check and result.returncode != 0:
        raise PatchSourceError(f'git {" ".join(args)} failed: {result.stderr.strip()}')
    return result


def version_key(version):
    match = VERSION.match(version)
    if not match:
        raise PatchSourceError(f'{version!r} is not a release version like 40.6.11+4176.', 2)
    return tuple(int(part) for part in match.groups())


def released_versions():
    tags = git('tag', '--list', f'{TAG_PREFIX}*').stdout.split()
    versions = [tag[len(TAG_PREFIX):] for tag in tags]
    return sorted((v for v in versions if VERSION.match(v)), key=version_key)


def resolve_releases(requested, available):
    requested = (requested or 'latest').strip()
    if requested == 'latest':
        if not available:
            raise PatchSourceError('No shorebird/* release tag yet: make a Shorebird release first.', 2)
        return [available[-1]]
    wanted = [v.strip() for v in re.split(r'[,\s]+', requested) if v.strip()]
    missing = [v for v in wanted if v not in available]
    for version in wanted:
        version_key(version)
    if missing:
        raise PatchSourceError(
            'No Shorebird release tag for ' + ', '.join(missing)
            + '. Patch only releases CI built (tags shorebird/<version+build>).', 2)
    return sorted(dict.fromkeys(wanted), key=version_key)


def _is_version_only_hunk(lines):
    changed = [line for line in lines if line[:1] in '+-']
    return bool(changed) and all(
        re.match(r'^[+-](version:\s|const codeVersion = )', line) for line in changed)


def drop_version_bumps(diff):
    """Removes hunks that only move the version in pubspec.yaml or in
    CODE_VERSION_FILE (every commit bumps both, so they always conflict with
    the release's own lines)."""
    sections = re.split(r'(?m)^(?=diff --git )', diff)
    kept = []
    for section in sections:
        if not section.startswith((
                'diff --git a/pubspec.yaml b/pubspec.yaml',
                f'diff --git a/{CODE_VERSION_FILE} b/{CODE_VERSION_FILE}')):
            kept.append(section)
            continue
        parts = re.split(r'(?m)^(?=@@ )', section)
        header, hunks = parts[0], parts[1:]
        hunks = [h for h in hunks if not _is_version_only_hunk(h.splitlines()[1:])]
        if hunks:
            kept.append(header + ''.join(hunks))
    return ''.join(kept)


def pin_pubspec_version(release):
    with open('pubspec.yaml') as handle:
        text = handle.read()
    pinned = re.sub(r'(?m)^version:.*$', f'version: {release}', text, count=1)
    if pinned != text:
        with open('pubspec.yaml', 'w') as handle:
            handle.write(pinned)
        git('add', 'pubspec.yaml')


def name_code_version(release, tag, source):
    """After picked commits: the code names [source]'s version when the result
    is all of it, else the one the release's own code named."""
    if not os.path.exists(CODE_VERSION_FILE):
        return
    whole = not git('diff', '--quiet', source, '--', *APP_SOURCE,
                    f':(exclude){CODE_VERSION_FILE}', check=False).returncode
    named = git('show', f'{source if whole else tag}:{CODE_VERSION_FILE}',
                check=False)
    match = CODE_VERSION.search(named.stdout) if named.returncode == 0 else None
    version = match[1] if match else release.split('+')[0]
    with open(CODE_VERSION_FILE) as handle:
        text = handle.read()
    with open(CODE_VERSION_FILE, 'w') as handle:
        handle.write(CODE_VERSION.sub(f"const codeVersion = '{version}';", text, count=1))


def parse_commits(text):
    return [c for c in re.split(r'[,\s]+', text or '') if c]


def prepare(release, commits, allow_dependency_changes=False):
    version_key(release)
    tag = TAG_PREFIX + release
    if git('rev-parse', '--verify', '--quiet', f'refs/tags/{tag}', check=False).returncode:
        raise PatchSourceError(f'Tag {tag} does not exist.', 2)
    branch = f'origin/release/{release}'
    if commits:
        git('checkout', '--quiet', '--detach', tag)
        for commit in commits:
            sha = git('rev-parse', '--verify', f'{commit}^{{commit}}').stdout.strip()
            diff = git('diff', '--binary', f'{sha}^', sha).stdout
            diff = drop_version_bumps(diff)
            if not diff.strip():
                continue
            applied = git('apply', '--3way', '--index', '--whitespace=nowarn',
                          check=False, input_text=diff)
            if applied.returncode != 0:
                git('reset', '--quiet', '--hard', tag)
                raise PatchSourceError(
                    f'{commit} does not apply to release {release} '
                    f'({applied.stderr.strip()[:400]}). Skipped; patch it from '
                    f'a release/{release} branch instead.', EXIT_CONFLICT)
        name_code_version(release, tag, sha)
    elif git('rev-parse', '--verify', '--quiet', branch, check=False).returncode == 0:
        git('checkout', '--quiet', '--detach', branch)
        if git('merge-base', '--is-ancestor', tag, 'HEAD', check=False).returncode:
            raise PatchSourceError(f'release/{release} does not start from {tag}.', 2)
        pin_pubspec_version(release)
    else:
        raise PatchSourceError(
            f'Nothing to patch release {release} with: give fix commits, or '
            f'push a release/{release} branch that starts from {tag}.', 2)

    changed = git('diff', '--name-only', tag, '--').stdout.split()
    changed += git('diff', '--name-only', '--cached', tag, '--').stdout.split()
    changed = sorted(set(changed))
    native = [p for p in changed
              if p.startswith(NATIVE_PATHS) or VENDORED_NATIVE.match(p)]
    if LOCK_FILE in changed and not allow_dependency_changes:
        native.append(LOCK_FILE)
    if native:
        raise PatchSourceError(
            f'This change needs a store release, not a patch: it changes '
            + ', '.join(native) + f' since {tag}.', EXIT_NEEDS_STORE_RELEASE)
    return changed


def shared_code(report):
    """How much of an iOS patch's code runs as fast as the store build's, in
    percent, from Shorebird's link report (JSON lines); None when it has none.
    The rest runs through an interpreter."""
    for line in report.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if isinstance(event, dict) and event.get('type') == 'link_success':
            return event.get('link_percentage')
    return None


def shared_code_message(share, allowed):
    """The annotation for an iOS patch job, and whether its patch may go out."""
    if share is None:
        return ('::warning::Shorebird left no shared-code number. It stops below '
                f'{MIN_SHARED_CODE}% by itself, unless allow_slow_ios is on.'), True
    # Cut, not rounded: 89.97 must not read as 90.
    shown = f'{int(share * 10) / 10:.1f}% of the code is shared with the release'
    if share >= MIN_SHARED_CODE:
        return f'::notice::iOS patch: {shown}.', True
    slow = (f'iOS patch: only {shown} (at least {MIN_SHARED_CODE}% is wanted). '
            'The rest runs through a slow interpreter')
    if allowed:
        return f'::warning::{slow}. allow_slow_ios is on: try it on a real iPhone first.', True
    return f'::error::{slow}, so nothing was published. Patch less, or use a store release.', False


def patch_number(listing, platform, track):
    data = json.loads(listing)
    if data.get('status') != 'success':
        raise PatchSourceError('shorebird patches list did not succeed.')
    numbers = [
        p['number'] for p in data.get('data', {}).get('patches', [])
        if p.get('platform') == platform
        and (p.get('channel') or '') == track
        and not p.get('is_rolled_back')
    ]
    if not numbers:
        raise PatchSourceError(f'No live {platform} patch on {track}.')
    return max(numbers)


def drift(release, xcode=None):
    """What a patch of [release] would build with that the release did not.
    Dart-defines are not here: Shorebird keeps their hashes with the release
    and refuses a patch whose values differ."""
    tag = TAG_PREFIX + release
    notes = []
    script = 'scripts/ci/mobile_flutter_build.sh'
    if git('diff', '--quiet', tag, 'HEAD', '--', script, check=False).returncode:
        notes.append(f'{script} changed since {tag}')
    if xcode:
        message = git('tag', '-l', '--format=%(contents)', tag).stdout
        recorded = re.search(r'^ios_xcode: *(.+)$', message, re.M)
        if not recorded:
            notes.append(f'{tag} does not say which Xcode built it (now {xcode})')
        elif recorded[1].strip() != xcode:
            notes.append(f'{tag} was built with Xcode {recorded[1].strip()}, now {xcode}')
    return notes


def native_date(release):
    """The moment the release's native code was compiled as, in Unix seconds.
    The bundled Stockfish engines put the compile date (__DATE__) in their
    libraries, so an Android patch built on another day would show native
    changes that are not there, and Shorebird refuses it. Tags name the date
    since 40.10.5; earlier releases were tagged on the day they were built."""
    tag = TAG_PREFIX + release
    recorded = re.search(r'^native_date: *(\d+)$',
                         git('tag', '-l', '--format=%(contents)', tag).stdout, re.M)
    if recorded:
        return int(recorded[1])
    created = git('for-each-ref', '--format=%(creatordate:unix)',
                  f'refs/tags/{tag}').stdout.strip()
    if not created:
        raise PatchSourceError(f'Tag {tag} does not exist.', 2)
    return int(created)


def main(argv=None):
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest='command', required=True)
    releases = sub.add_parser('releases')
    releases.add_argument('--requested', default='latest')
    prep = sub.add_parser('prepare')
    prep.add_argument('--release', required=True)
    prep.add_argument('--commits', default='')
    prep.add_argument('--allow-dependency-changes', action='store_true')
    number = sub.add_parser('patch-number')
    number.add_argument('--platform', required=True, choices=['android', 'ios'])
    number.add_argument('--track', required=True)
    dated = sub.add_parser('native-date')
    dated.add_argument('--release', required=True)
    drifted = sub.add_parser('drift')
    drifted.add_argument('--release', required=True)
    drifted.add_argument('--xcode')
    shared = sub.add_parser('shared-code')
    shared.add_argument('--report', required=True)
    shared.add_argument('--allow-slow', action='store_true')
    args = parser.parse_args(argv)
    try:
        if args.command == 'releases':
            print(json.dumps(resolve_releases(args.requested, released_versions())))
        elif args.command == 'prepare':
            changed = prepare(args.release, parse_commits(args.commits),
                              args.allow_dependency_changes)
            print(f'Release {args.release}: {len(changed)} file(s) differ from its tag.')
        elif args.command == 'native-date':
            print(native_date(args.release))
        elif args.command == 'drift':
            for line in drift(args.release, args.xcode):
                print(f'::warning::{line}')
        elif args.command == 'shared-code':
            report = ''
            if os.path.exists(args.report):
                with open(args.report) as handle:
                    report = handle.read()
            message, fine = shared_code_message(shared_code(report), args.allow_slow)
            print(message)
            if os.environ.get('GITHUB_STEP_SUMMARY'):
                with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
                    summary.write(message.split('::')[-1] + '\n')
            return 0 if fine else EXIT_SLOW_IOS
        else:
            print(patch_number(sys.stdin.read(), args.platform, args.track))
    except PatchSourceError as error:
        print(f'::error::{error}', file=sys.stderr)
        return error.code
    return 0


if __name__ == '__main__':
    sys.exit(main())
