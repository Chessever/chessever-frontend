#!/usr/bin/env python3
"""Create the 40 collection products in RevenueCat for the iOS and Android apps.

--app mas creates them for the Mac App Store app instead, with the mac_ ids
(mac_col_0999 ...), CONTRACT section 9. The default, --app phone, is unchanged.

Each product is type CONSUMABLE, store_identifier = the ladder id (col_0999 ...),
attached to NO entitlement and NO offering (CONTRACT section 1). A product set
to non-consumable is acknowledged instead of consumed on Google Play, which
blocks that price tier on Android for good, so an existing product of another
type is reported as a problem.

Dry run by default (no network). --apply lists what exists and creates only
what is missing.

Credentials, environment only:
  REVENUECAT_V2_SECRET_KEY   a v2 secret key with write access to the project
  REVENUECAT_PROJECT_ID      default proj61b01fe1
  REVENUECAT_IOS_APP_ID      the iOS app's RevenueCat id (app...), or --ios-app-id
  REVENUECAT_ANDROID_APP_ID  the Android app's RevenueCat id, or --android-app-id
  REVENUECAT_MAS_APP_ID      the Mac App Store app's RevenueCat id, or --mas-app-id
                             (--app mas only; it must be in the same project, so
                             the server's pinned key sees its purchases)
Never run against production without the owner.
"""
import argparse
import os
import sys
import urllib.parse

from collection_ladder import MAC_PREFIX, SetupError, http_json, ladder, print_plan, usd_text

API = 'https://api.revenuecat.com/v2'
DEFAULT_PROJECT = 'proj61b01fe1'


def display_name(cents):
    return f'Collection {usd_text(cents)}'


def plan(apps, prefix=''):
    return [f'{label}: product {pid} consumable "{display_name(c)}", no entitlement, no offering'
            for label in apps for _, c, pid in ladder(prefix)]


class RevenueCat:
    def __init__(self, key, project):
        self.headers = {'Authorization': 'Bearer ' + key, 'Content-Type': 'application/json'}
        self.project = urllib.parse.quote(project, safe='')

    def products(self, app_id):
        found = {}
        cursor = None
        for _ in range(50):
            query = {'app_id': app_id, 'limit': '100'}
            if cursor:
                query['starting_after'] = cursor
            status, body = http_json(
                'GET', f'{API}/projects/{self.project}/products?' + urllib.parse.urlencode(query),
                self.headers)
            if status != 200:
                raise SetupError(f'RevenueCat product list failed ({status}).')
            items = body.get('items', [])
            for item in items:
                if item.get('app_id') == app_id:
                    found[item.get('store_identifier')] = item
            if not body.get('next_page') or not items:
                return found
            cursor = items[-1].get('id')
        raise SetupError('RevenueCat product list did not end.')

    def create(self, app_id, product_id, cents):
        status, body = http_json('POST', f'{API}/projects/{self.project}/products', self.headers, {
            'store_identifier': product_id,
            'app_id': app_id,
            'type': 'consumable',
            'display_name': display_name(cents),
        })
        if status not in (200, 201):
            raise SetupError(f'RevenueCat create {product_id} failed ({status}).')
        return body


def consumed_types(label):
    """Product types RevenueCat consumes after purchase on that store.

    RevenueCat files a Play one-time product created as consumable under
    one_time, and consumes every Play one-time product not marked
    non_consumable; on Apple it keeps consumable.
    """
    return ('consumable', 'one_time') if label == 'android' else ('consumable',)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='create what is missing')
    parser.add_argument('--ios-app-id', default=os.environ.get('REVENUECAT_IOS_APP_ID', ''))
    parser.add_argument('--android-app-id', default=os.environ.get('REVENUECAT_ANDROID_APP_ID', ''))
    parser.add_argument('--app', choices=('phone', 'mas'), default='phone',
                        help='phone (iOS and Android, col_ ids) or mas (Mac App Store, mac_col_ ids)')
    parser.add_argument('--mas-app-id', default=os.environ.get('REVENUECAT_MAS_APP_ID', ''))
    args = parser.parse_args(argv)
    if args.app == 'mas':
        apps = {'mas': args.mas_app_id.strip()}
        prefix = MAC_PREFIX
    else:
        apps = {'ios': args.ios_app_id.strip(), 'android': args.android_app_id.strip()}
        prefix = ''
    if not args.apply:
        print_plan('RevenueCat collection products plan:', plan(apps, prefix))
        return 0
    key = os.environ.get('REVENUECAT_V2_SECRET_KEY', '').strip()
    if not key:
        raise SetupError('REVENUECAT_V2_SECRET_KEY is not set.')
    if not all(apps.values()):
        raise SetupError('The Mac App Store RevenueCat app id is required (env or flag).'
                         if args.app == 'mas'
                         else 'Both RevenueCat app ids are required (env or flags).')
    rc = RevenueCat(key, os.environ.get('REVENUECAT_PROJECT_ID', DEFAULT_PROJECT).strip())
    problems = 0
    for label, app_id in apps.items():
        existing = rc.products(app_id)
        for _, cents, pid in ladder(prefix):
            product = existing.get(pid)
            if product is None:
                rc.create(app_id, pid, cents)
                print(f'{label} {pid}: created')
            elif product.get('type') not in consumed_types(label):
                problems += 1
                print(f'{label} {pid}: EXISTS AS {product.get("type")}, must be consumable')
            else:
                print(f'{label} {pid}: exists')
    print('Do not attach these products to an entitlement or an offering.')
    return 1 if problems else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except SetupError as error:
        print(f'error: {error}', file=sys.stderr)
        sys.exit(2)
