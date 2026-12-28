#!/usr/bin/env python3
"""Put the Wear OS bundle on one of the watch's own Google Play tracks, as a draft.

The phone's release waits in the same Play listing, so this never uses Google's
default. Without `changesInReviewBehavior` a commit cancels a running review and
sends everything; here Google refuses as soon as anything is in review. With
`changesNotSentForReview` nothing is sent for review either: a person does that
in the Play Console. If Google refuses that pair, upload the signed bundle by hand
there; without it, unsent changes of the phone go to review as well.

Google's check does not see a phone release that is approved and waits to be
published. So nothing starts while a phone release is anything but a draft or
public. The phone's tracks are also read before and after, and any difference
stops the run before the commit.

  wear_play_upload.py plan   <aab> <track>   reads, says what it would do, changes nothing
  wear_play_upload.py upload <aab> <track>
  wear_play_upload.py phone                  before a phone upload: stops while the watch is in review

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
AT_REST = {'DRAFT', 'PUBLISHED'}
TRACK = re.compile(r'wear:[A-Za-z0-9_-]+')


class Stop(Exception):
    """Nothing was changed at Google."""


class Unknown(Exception):
    """The last answer did not say whether it was."""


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


def waiting(session, track):
    """Whether a release on this track is on its way: in review, approved, queued, refused."""
    found = call(session, 'GET', f'{API}/tracks/{urllib.parse.quote(track, safe="")}/releases').get('releases', [])
    return any(r.get('releaseLifecycleState', '').removeprefix('RELEASE_LIFECYCLE_STATE_') not in AT_REST for r in found)


def phone_may_upload(session, say=print):
    """A phone upload uses Google's default, which would cancel a review of the watch."""
    for name in ('production', 'alpha', 'beta', 'qa'):
        try:
            found = call(session, 'GET', f'{API}/tracks/{urllib.parse.quote("wear:" + name, safe="")}/releases').get('releases', [])
        except Stop as why:
            # No such track: the watch has never been there.
            if str(why).startswith('Google answered 404'):
                continue
            raise
        if any(r.get('releaseLifecycleState', '').endswith(('_IN_REVIEW', '_QUEUED')) for r in found):
            raise Stop('The watch app is in review at Google, and a phone upload would cancel that.')
    say('No watch review is running.')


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
    # Before the edit is opened: opening one already ends another of the same account.
    if waiting(session, 'production'):
        raise Stop('The phone app has a release on its way. Look at Publishing overview in the Play Console first.')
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
        # A server error here leaves it open whether Google took the change.
        done = None
        try:
            call(session, 'POST', f'{API}/edits/{edit}:commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW&changesNotSentForReview=true')
        except Stop as why:
            if re.match(r'Google answered 4', str(why)):
                done = False
                raise
            raise Unknown(str(why))
        except OSError as why:
            raise Unknown(type(why).__name__)
        done = True
        say(f'{name} ({code}) is a draft on {track}.')
    finally:
        if done is False:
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
        phone_may_upload(session) if sys.argv[1:] == ['phone'] else run(session, *sys.argv[1:4])
    except Stop as why:
        sys.exit(f'::error::{why} Nothing was changed.')
    except Unknown as why:
        sys.exit(f'::error::{why} It is not known whether the draft was made. Look in the Play Console before trying again.')


if __name__ == '__main__':
    main()
