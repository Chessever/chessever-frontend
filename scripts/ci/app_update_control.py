#!/usr/bin/env python3
"""Remote control for Shorebird patches: who gets one, and how soon.

  status                          rules, patches and adoption
  force|gentle|silent|clear       write or remove a rule (app_patch_policy)
  off|on                          the global switch
  rollback|rollforward|rollout    act on one published patch
  promote                         move a tested patch from staging to everyone

Called by .github/workflows/mobile-update-control.yml. Needs
APP_PATCH_POLICY_TOKEN, SUPABASE_URL and SUPABASE_ANON_KEY; anything about
patches also needs `shorebird` and SHOREBIRD_TOKEN. Guide:
docs/ci/github-actions-release.md. Tests: test_app_update_control.py.
"""
import argparse
import datetime
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

import shorebird_patch_source as sps

APP_ID = 'b14b4d03-902e-48ec-96be-f138b5e7d02e'
RANGE = re.compile(r'^(\d{1,9}-\d{1,9}|\d{1,9}-|-\d{1,9})$')
PLATFORMS = ('android', 'ios')


class ControlError(Exception):
    pass


def rest(path, body=None):
    """One Supabase REST call. The token travels in the body, never in a URL."""
    request = urllib.request.Request(
        os.environ['SUPABASE_URL'].rstrip('/') + '/rest/v1/' + path,
        data=None if body is None else json.dumps(body).encode(),
        headers={'apikey': os.environ['SUPABASE_ANON_KEY'],
                 'Content-Type': 'application/json'},
        method='GET' if body is None else 'POST')
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        try:
            detail = json.load(error)
        except ValueError:
            detail = {}
        code = detail.get('code', str(error.code))
        failure = ControlError(f"Supabase refused it ({code}): {detail.get('message', '')}")
        failure.code = code
        raise failure from None
    except OSError as error:
        raise ControlError(f'Supabase is unreachable: {error}') from None


def shorebird(*args):
    result = subprocess.run(['shorebird', *args, '--app-id', APP_ID, '--json'],
                            capture_output=True, text=True)
    text = result.stdout
    start = text.find('{"status"')
    try:
        answer = json.loads(text[start:].splitlines()[0]) if start >= 0 else {}
    except ValueError:
        answer = {}
    if result.returncode or answer.get('status') != 'success':
        message = (answer.get('error') or {}).get('message') or result.stderr.strip()[-300:]
        raise ControlError(f'shorebird {" ".join(args[:2])} failed: {message}')
    return answer.get('data') or {}


def token():
    value = os.environ.get('APP_PATCH_POLICY_TOKEN', '')
    if not value:
        raise ControlError('APP_PATCH_POLICY_TOKEN is not set.')
    return value


def check_token():
    """Whether the database accepts the token, without writing anything: the
    platform is refused, but only after the token was."""
    try:
        rest('rpc/set_app_patch_policy', {
            'p_token': token(), 'p_platform': 'none',
            'p_release_version': '0.0.0+0', 'p_required_patch': None})
    except ControlError as error:
        if getattr(error, 'code', '') == '23514':
            return
        if getattr(error, 'code', '') == '42501':
            raise ControlError('The database does not accept APP_PATCH_POLICY_TOKEN '
                               '(rotate it: docs/ci/github-actions-release.md).') from None
        raise
    raise ControlError('The token check wrote a row; look at app_patch_policy.')


def write_rule(platform, target, mode, patch=None, deadline=None, message=None, note=None):
    body = {'p_token': token(), 'p_platform': platform, 'p_target': target,
            'p_mode': mode, 'p_min_patch': patch, 'p_deadline': deadline,
            'p_message': message, 'p_note': note}
    return rest('rpc/set_app_patch_rule', body)


def targets(requested, available):
    """'latest', releases, one build range or 'all' as release_version values."""
    requested = (requested or 'latest').strip()
    if requested == 'all':
        return ['*']
    if RANGE.match(requested):
        low, high = requested.split('-')
        if low and high and int(low) > int(high):
            raise ControlError(f'{requested}: the first build is above the last.')
        return [requested]
    try:
        return sps.resolve_releases(requested, available)
    except sps.PatchSourceError as error:
        raise ControlError(str(error)) from None


def is_release(target):
    return sps.VERSION.match(target) is not None


def live_patches(release):
    return [p for p in shorebird('patches', 'list', '--release-version', release)
            .get('patches', []) if not p.get('is_rolled_back')]


def require_patch(release, platform, number, patches):
    """A forced number must exist, live and on the stable track."""
    for patch in patches:
        if (patch.get('platform') == platform and patch.get('number') == number
                and patch.get('channel') == 'stable'):
            return
    raise ControlError(f'{release} has no live {platform} patch {number} on stable. '
                       'Publish it first (Mobile patch), check it, then force it.')


def set_rules(args, available):
    chosen = targets(args.releases, available)
    platforms = PLATFORMS if args.platform == 'both' else (args.platform,)
    mode = {'force': 'forced', 'clear': None}.get(args.action, args.action)
    acting = mode in ('forced', 'gentle')
    if args.patch and not (acting and all(is_release(t) for t in chosen)):
        raise ControlError('A patch number goes with force or gentle on exact releases: '
                           'each release numbers its own patches.')
    if (args.urgent or args.message) and not acting:
        raise ControlError('urgent and message go with force or gentle.')
    if acting and not all(is_release(t) for t in chosen) and args.confirm != 'ALL':
        raise ControlError('This reaches many releases at once. Type ALL in confirm.')
    if acting:
        for release in filter(is_release, chosen):
            patches = live_patches(release)
            for platform in platforms:
                stable = [p['number'] for p in patches
                          if p.get('platform') == platform and p.get('channel') == 'stable']
                if args.patch:
                    require_patch(release, platform, args.patch, patches)
                elif not stable:
                    raise ControlError(f'{release} has no live {platform} patch on stable yet.')
    deadline = None
    if args.urgent:
        deadline = datetime.datetime.now(datetime.timezone.utc).isoformat()
    lines = []
    for target in chosen:
        for platform in platforms:
            write_rule(platform, target, mode, args.patch, deadline,
                       args.message or None, note(args.action))
            lines.append(f'- {platform} {target}: **{mode or "no rule"}**'
                         + (f', patch {args.patch} or later' if args.patch else '')
                         + (', urgent' if args.urgent else ''))
    return lines


def note(action):
    return f"{action}, run {os.environ.get('GITHUB_RUN_ID', 'manual')}"


def one_release(args, available):
    chosen = targets(args.releases, available)
    if len(chosen) != 1 or not is_release(chosen[0]) or not args.patch:
        raise ControlError(f'{args.action} needs one release and its patch number.')
    return chosen[0]


def rollback(args, available):
    """Takes a patch back. A force on it goes first, or phones would be told to
    run what they can no longer get; the rule left behind moves phones off the
    bad patch as quietly as it can, and writing it again makes them look now.

    A patch only testers have needs no rule: their phones look at every launch,
    and a rule would reach everyone on the release."""
    release = one_release(args, available)
    platforms = PLATFORMS if args.platform == 'both' else (args.platform,)
    tested = {p.get('platform'): p.get('channel') for p in
              shorebird('patches', 'list', '--release-version', release).get('patches', [])
              if p.get('number') == args.patch and p.get('channel') not in (None, 'stable')}
    public = [p for p in platforms if p not in tested]
    rows = rest('app_patch_policy?select=platform,release_version,required_patch,mode'
                f'&release_version=eq.{urllib.parse.quote(release, safe="")}')
    modes = {}
    for platform in public:
        row = next((r for r in rows if r['platform'] == platform), {})
        forced = row.get('mode') == 'forced' or row.get('required_patch')
        modes[platform] = 'forced' if forced else 'gentle'
        write_rule(platform, release, modes[platform], note=note('before rollback'))
    shorebird('patches', 'rollback', '--release-version', release,
              '--patch-number', str(args.patch), '--platforms', ','.join(platforms))
    for platform in public:
        write_rule(platform, release, modes[platform], note=note('rollback'))
    return [f'- {p} {release}: patch {args.patch} **rolled back** on {tested[p]}; no rule '
            'written, testers leave it by starting the app twice.' if p in tested else
            f'- {p} {release}: patch {args.patch} **rolled back**; phones leave it '
            f'at the next safe moment. **A {modes[p]} rule stays** for all of {release}: '
            'run `clear` for it before the next patch, which would not be silent otherwise.'
            for p in platforms]


def covers(target, release):
    """Whether a rule's release_version (exact, build range, *) names [release]."""
    if RANGE.match(target or ''):
        low, high = target.split('-')
        build = int(release.split('+')[1])
        return (not low or int(low) <= build) and (not high or build <= int(high))
    return target in ('*', release)


def promote(args, available):
    """Moves the patch testers ran, not a new build of it, to everyone."""
    if not is_release((args.releases or '').strip()):
        raise ControlError('promote needs the exact release, like 40.10.0+4258.')
    release = one_release(args, available)
    platforms = PLATFORMS if args.platform == 'both' else (args.platform,)
    share = 100 if args.percentage is None else args.percentage
    if not 1 <= share <= 100:
        raise ControlError('percentage is from 1 to 100.')
    patches = live_patches(release)
    for platform in platforms:
        def newest(track):
            return max((p['number'] for p in patches if p.get('platform') == platform
                        and p.get('channel') == track), default=0)
        if newest('staging') != args.patch:
            raise ControlError(
                f'{platform} patch {args.patch} is not the one testers have: the newest live '
                f"one on staging is {newest('staging') or 'none'}. Nothing was moved.")
        if newest('stable') > args.patch:
            raise ControlError(f"{platform} already has the newer patch {newest('stable')} "
                               'on stable. Nothing was moved.')
    for row in rest('app_patch_policy?select=platform,release_version,required_patch,mode'):
        acting = row.get('mode') in ('gentle', 'forced') or (
            row.get('mode') is None and row.get('required_patch'))
        if acting and row['platform'] in ('all', *platforms) and covers(
                row['release_version'], release):
            raise ControlError(
                f"The rule {row['platform']} {row['release_version']} "
                f"({row.get('mode') or 'forced'}) would apply this patch at once instead of "
                'silently. Clear it first. Nothing was moved.')
    what = f'- {", ".join(platforms)} {release}: patch {args.patch}, staging to stable, {share:g}%'
    if args.dry_run:
        return [f'{what}: **dry run**, every check passed, nothing was moved.']
    shorebird('patches', 'promote', '--release-version', release,
              '--patch-number', str(args.patch), '--platforms', ','.join(platforms),
              '--track', 'stable', '--rollout', f'{share:g}')
    now = live_patches(release)
    for platform in platforms:
        require_patch(release, platform, args.patch, now)
    return [f'{what}: **promoted**, and Shorebird lists it on stable.']


def patch_command(args, available):
    release = one_release(args, available)
    platforms = PLATFORMS if args.platform == 'both' else (args.platform,)
    extra = []
    if args.action == 'rollout':
        if not args.percentage or not 0 < args.percentage <= 100:
            raise ControlError('rollout needs a percentage from 1 to 100.')
        extra = ['--percentage', f'{args.percentage:g}']
    shorebird('patches', args.action, '--release-version', release,
              '--patch-number', str(args.patch), '--platforms', ','.join(platforms), *extra)
    return [f'- {", ".join(platforms)} {release}: patch {args.patch} **{args.action}**'
            + (f' to {args.percentage:g}%' if extra else '')]


def status(available):
    lines = ['### Rules', '']
    rows = rest('app_patch_policy?select=*&order=release_version,platform')
    for row in rows:
        mode = row.get('mode') or ('forced (first version)' if row['required_patch'] else 'none')
        patch = row.get('min_patch') or row.get('required_patch')
        lines.append(f"- {row['platform']} {row['release_version']}: **{mode}**"
                     + (f', patch {patch} or later' if patch else '')
                     + (f", urgent from {row['deadline']}" if row.get('deadline') else '')
                     + f" ({row.get('updated_by')}, {row['updated_at'][:16]})")
    if not rows:
        lines.append('- none: every patch is silent')
    lines += ['', '### Patches', '']
    for release in reversed(available[-4:]):
        patches = shorebird('patches', 'list', '--release-version', release).get('patches', [])
        if not patches:
            lines.append(f'- {release}: no patch')
            continue
        for patch in sorted(patches, key=lambda p: (p['number'], str(p.get('platform')))):
            lines.append(f"- {release}: {patch.get('platform')} patch {patch['number']} on "
                         f"{patch.get('channel')}"
                         + (' (**rolled back**)' if patch.get('is_rolled_back') else ''))
        try:
            adoption = shorebird('metrics', 'adoption', '--release-version', release)
            lines += ['', '```json', json.dumps(adoption, indent=1)[:3000], '```', '']
        except ControlError as error:
            lines.append(f'  - adoption: {error}')
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=[
        'status', 'force', 'gentle', 'silent', 'clear', 'off', 'on',
        'rollback', 'rollforward', 'rollout', 'promote'])
    parser.add_argument('--platform', default='both', choices=['both', *PLATFORMS])
    parser.add_argument('--releases', default='latest')
    parser.add_argument('--patch', type=lambda v: int(v) if v else None)
    parser.add_argument('--percentage', type=lambda v: float(v) if v else None)
    parser.add_argument('--urgent', action='store_true')
    parser.add_argument('--message', default='')
    parser.add_argument('--confirm', default='')
    parser.add_argument('--dry-run', action='store_true', help='with promote: only check')
    args = parser.parse_args(argv)
    try:
        check_token()
        available = sps.released_versions()
        if args.action == 'status':
            lines = status(available)
        elif args.action in ('off', 'on'):
            write_rule('all', '*', 'off' if args.action == 'off' else None,
                       note=note(args.action))
            lines = ['- Everything is silent: no phone is asked to restart.'
                     if args.action == 'off' else '- The off switch is gone; the other rules count again.']
        elif args.action == 'rollback':
            lines = rollback(args, available)
        elif args.action == 'promote':
            lines = promote(args, available)
        elif args.action in ('rollforward', 'rollout'):
            lines = patch_command(args, available)
        else:
            lines = set_rules(args, available)
    except ControlError as error:
        print(f'::error::{error}', file=sys.stderr)
        return 1
    print('\n'.join(lines))
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
            summary.write('\n'.join(lines) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
