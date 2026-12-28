#!/usr/bin/env python3
"""Put the Wear OS bundle on one of the watch's own Google Play tracks, as a draft.

The phone's release waits in the same Play listing, so this never uses Google's
default. Without `changesInReviewBehavior` a commit cancels a running review and
sends everything; here Google refuses as soon as anything is in review. With
`changesNotSentForReview` nothing is sent for review either: a person does that
in the Play Console. The phone's tracks are read before and after, and any
difference stops the run before the commit.

  wear_play_upload.py plan   <aab> <track>   reads, says what it would do, changes nothing
  wear_play_upload.py upload <aab> <track>

This repository's logs are public: nothing about the phone's releases is printed.
Guide: watch/wear/README.md.
"""
import json
import os
import re
import sys
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = 'com.chessEver.app'
API = f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PACKAGE}'
UPLOAD = API.replace('.com/', '.com/upload/')
FIRST = 100_000_000  # watch codes are above, phone codes below
LAST = 2_100_000_000  # Google's limit
TRACK = re.compile(r'wear:[A-Za-z0-9_-]+')


class Stop(Exception):
    """Nothing was changed at Google."""


def version():
    name, build = re.search(r'^version: *(\S+)\+(\d+)', (ROOT / 'pubspec.yaml').read_text(), re.M).groups()
    code = FIRST + int(build)
    if not FIRST < code <= LAST or int(build) >= FIRST:
        raise Stop('The build number leaves the range of watch codes.')
    return name, code


def call(session, method, url, **more):
    response = session.request(method, url, timeout=300, **more)
    if response.status_code >= 400:
        try:
            error = response.json()['error']
            said = f"{error.get('status', '')} {error.get('message', '')}".strip()
        except (ValueError, KeyError, TypeError):
            said = 'no reason given'
        raise Stop(f'Google answered {response.status_code}: {said}')
    return response.json() if response.content else {}


def tracks(session, edit):
    return {t['track']: t for t in call(session, 'GET', f'{API}/edits/{edit}/tracks').get('tracks', [])}


def used_codes(session, edit, known):
    codes = {int(b['versionCode']) for b in call(session, 'GET', f'{API}/edits/{edit}/bundles').get('bundles', [])}
    return codes | {int(c) for t in known.values() for r in t.get('releases', []) for c in r.get('versionCodes', [])}


def run(session, mode, bundle, track, say=print):
    if mode not in ('plan', 'upload'):
        raise Stop('Say plan or upload.')
    if not TRACK.fullmatch(track):
        raise Stop('Only the watch\'s own tracks, such as wear:alpha.')
    name, code = version()
    data = Path(bundle).read_bytes()
    edit = call(session, 'POST', f'{API}/edits', json={})['id']
    done = False
    try:
        before = tracks(session, edit)
        phone = {k: v for k, v in before.items() if not k.startswith('wear:')}
        watch = sorted(k for k in before if k.startswith('wear:'))
        say(f'Watch tracks at Google: {", ".join(watch) or "none yet"}. Phone tracks: {len(phone)}, not touched.')
        if track not in before:
            raise Stop(f'{track} does not exist. Add the Wear OS form factor in the Play Console first.')
        if code in used_codes(session, edit, before):
            raise Stop(f'Version code {code} was used already. Raise the build number in pubspec.yaml.')
        release = {'name': f'Watch {name}', 'versionCodes': [str(code)], 'status': 'draft',
                   'releaseNotes': json.loads((ROOT / 'watch/store/wear/release_notes.json').read_text())}
        others = [r for r in before[track].get('releases', []) if r.get('status') != 'draft']
        say(f'Would upload {len(data)} bytes as {name} ({code}) and put it on {track} as a draft, '
            f'keeping {len(others)} other release(s) there. Not sent for review, not released.')
        if mode == 'plan':
            say('Dry run: nothing was changed.')
            return
        sent = call(session, 'POST', f'{UPLOAD}/edits/{edit}/bundles?uploadType=media', data=data,
                    headers={'Content-Type': 'application/octet-stream'})
        if int(sent['versionCode']) != code:
            raise Stop('Google read another version code out of the bundle.')
        call(session, 'PUT', f'{API}/edits/{edit}/tracks/{urllib.parse.quote(track, safe="")}',
             json={'track': track, 'releases': others + [release]})
        after = tracks(session, edit)
        if {k: v for k, v in after.items() if k != track} != {k: v for k, v in before.items() if k != track}:
            raise Stop('Another track changed as well.')
        call(session, 'POST', f'{API}/edits/{edit}:validate')
        call(session, 'POST', f'{API}/edits/{edit}:commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW&changesNotSentForReview=true')
        done = True
        say(f'{name} ({code}) is a draft on {track}.')
    finally:
        if not done:
            # An edit that is not committed changes nothing; deleting it only tidies up.
            try:
                call(session, 'DELETE', f'{API}/edits/{edit}')
            except Exception:
                pass


def main():
    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2 import service_account
    session = AuthorizedSession(service_account.Credentials.from_service_account_info(
        json.loads(os.environ['GOOGLE_PLAY_SERVICE_ACCOUNT_JSON']),
        scopes=['https://www.googleapis.com/auth/androidpublisher']))
    try:
        run(session, *sys.argv[1:4])
    except Stop as why:
        sys.exit(f'::error::{why} Nothing was changed.')


if __name__ == '__main__':
    main()
