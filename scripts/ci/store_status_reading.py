#!/usr/bin/env python3
"""Read each app's store review state and hand it to the chessever-feedback Worker.

Read only at both stores. The Worker (apps/feedback in chessever_cloudflare)
remembers the last state, posts only changes to the team Telegram group, and
says so there when no reading has come for hours. That is why a store that
cannot be read is a warning here, not a failed run every 15 minutes.

This repository's logs are public: print counts, never versions or states.
"""
import hashlib
import hmac
import json
import os
import re
import urllib.request
from datetime import datetime, timezone

from app_store_review import TARGETS, AppleAPI, state, versions

WORKER = 'https://chessever-feedback.young-sun-69a8.workers.dev/v1/store-status/reading'
PLAY = ('https://androidpublisher.googleapis.com/androidpublisher/v3/'
        'applications/com.chessEver.app/tracks/production/releases')


def read_apple(platform):
    app = TARGETS[platform][0]
    return [{'id': row['id'], 'name': row['attributes']['versionString'], 'state': state(row)}
            for row in versions(AppleAPI(), app, platform)]


def play_release(release):
    """One release as the Worker wants it, or None for a draft without a build."""
    codes = [item['versionCode'] for item in release.get('activeArtifacts') or []]
    if not codes:
        return None
    lifecycle = release['releaseLifecycleState'].removeprefix('RELEASE_LIFECYCLE_STATE_')
    if lifecycle == 'UNSPECIFIED':
        raise ValueError('Google did not say the state.')
    title = release.get('releaseName') or ''
    number = re.search(r'\d+\.\d+\.\d+', title)
    return {'id': str(max(codes)), 'name': number[0] if number else f'build {max(codes)}',
            'state': lifecycle}


def read_google():
    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2 import service_account
    credentials = service_account.Credentials.from_service_account_info(
        json.loads(os.environ['GOOGLE_PLAY_SERVICE_ACCOUNT_JSON']),
        scopes=['https://www.googleapis.com/auth/androidpublisher'])
    response = AuthorizedSession(credentials).get(PLAY, timeout=60)
    response.raise_for_status()
    # Google answers an empty track with 204 and no body.
    releases = response.json().get('releases', []) if response.content else []
    return [row for row in map(play_release, releases) if row]


def main():
    read_at = datetime.now(timezone.utc).isoformat()
    apps = {}
    for app, read in (('ios', lambda: read_apple('IOS')), ('mac', lambda: read_apple('MAC_OS')),
                      ('android', read_google)):
        try:
            apps[app] = read()
            print(f'{app}: {len(apps[app])} versions read')
        except Exception as error:  # One store being down must not hide the others.
            print(f'::warning::{app} could not be read ({type(error).__name__}).')
    if not any(apps.values()):
        return
    secret = os.environ['STORE_READING_SECRET'].encode()
    sign = lambda data: hmac.new(secret, data, hashlib.sha256).hexdigest()
    # The Worker posts to the release updates' group, whose id only this secret holds.
    body = json.dumps({'readAt': read_at, 'apps': apps, 'chat': os.environ['TELEGRAM_CHAT_ID'].strip(),
                       'announce': os.environ.get('ANNOUNCE') == 'true'}).encode()
    request = urllib.request.Request(WORKER, data=body, headers={
        'Content-Type': 'application/json', 'User-Agent': 'store-status',
        'x-apple-signature': 'hmacsha256=' + sign(body)})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            posted = json.load(response).get('posted')
    except Exception as error:
        print(f'::warning::The Worker did not take the reading ({getattr(error, "code", type(error).__name__)}).')
        return
    print(f'Reading delivered, {posted} messages posted.')


if __name__ == '__main__':
    main()
