#!/usr/bin/env python3
"""Create the 40 collection consumables in App Store Connect (iOS app 6752567269).

--app mas does the same for the Mac App Store edition (app 6824524785) with the
mac_ ids (mac_col_0999 ...), CONTRACT section 9. The default, --app ios, is
unchanged.

For each ladder id (col_0999 ...): a CONSUMABLE in-app purchase, its en-US
localization, and a price schedule on the USA price point whose customer price
equals the ladder price (other territories follow Apple's equalization).
Not done here: the review screenshot, which App Review needs before the first
submission, and the submission itself (it rides with an app version).

Dry run by default (no network). --apply reads each item and creates only
what is missing. A missing USA price point (for example above Apple's top
point) stops the run before anything is priced wrongly.

Credentials, environment only, as in scripts/ci/app_store_review.py:
APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_KEY_IDENTIFIER,
APP_STORE_CONNECT_PRIVATE_KEY (the key needs the App Manager role). Needs PyJWT
with cryptography. Never run against production without the owner.
"""
import argparse
import os
import sys
import time
import urllib.parse

from collection_ladder import (DESCRIPTION, DISPLAY_NAME, MAC_PREFIX, REVIEW_NOTE, SetupError,
                               http_json, ladder, print_plan, usd_text)

IOS_APP_ID = '6752567269'
MAS_APP_ID = '6824524785'
# --app: (App Store Connect app id, product id prefix).
APPS = {'ios': (IOS_APP_ID, ''), 'mas': (MAS_APP_ID, MAC_PREFIX)}
API = 'https://api.appstoreconnect.apple.com'


def reference_name(cents):
    return f'Collection {usd_text(cents)}'


def plan(app_id=IOS_APP_ID, prefix=''):
    return [f'app {app_id} {pid}: CONSUMABLE "{reference_name(c)}", en-US "{DISPLAY_NAME}", '
            f'USA price {usd_text(c)}' for _, c, pid in ladder(prefix)]


class Apple:
    """Only this fixed HTTPS origin receives the short-lived signing token."""

    def __init__(self):
        self.token = ''
        self.expires = 0

    def request(self, method, path, body=None, ok=(200,)):
        import jwt  # PyJWT, as in scripts/ci/release-tools
        if not (path.startswith('/v1/') or path.startswith('/v2/')) or '://' in path:
            raise SetupError('Unexpected App Store API path.')
        if time.time() >= self.expires:
            names = ('APP_STORE_CONNECT_ISSUER_ID', 'APP_STORE_CONNECT_KEY_IDENTIFIER',
                     'APP_STORE_CONNECT_PRIVATE_KEY')
            if any(not os.environ.get(name) for name in names):
                raise SetupError('App Store signing configuration is incomplete.')
            self.expires = int(time.time()) + 600
            self.token = jwt.encode(
                {'iss': os.environ[names[0]], 'iat': self.expires - 600,
                 'exp': self.expires, 'aud': 'appstoreconnect-v1'},
                os.environ[names[2]], algorithm='ES256',
                headers={'kid': os.environ[names[1]], 'typ': 'JWT'})
        status, data = http_json(method, API + path, {
            'Authorization': 'Bearer ' + self.token, 'Content-Type': 'application/json'}, body)
        if status not in ok:
            # Only Apple's error codes and their one-line details: never the
            # whole body, which can carry private resource details.
            reasons = '; '.join(
                f"{e.get('code', '')}: {str(e.get('detail', ''))[:200]}"
                for e in (data.get('errors') or [])[:3] if isinstance(e, dict))
            raise SetupError(f'App Store API {method} {path.split("?")[0]} failed '
                             f'(HTTP {status}). {reasons}'.rstrip())
        return status, data

    def get(self, path, ok=(200,), **query):
        if query:
            path += '?' + urllib.parse.urlencode(query)
        return self.request('GET', path, ok=ok)


def find_iap(api, app_id, product_id):
    _, data = api.get(f'/v1/apps/{app_id}/inAppPurchasesV2', **{
        'filter[productId]': product_id, 'limit': 2})
    items = data.get('data', [])
    if len(items) > 1:
        raise SetupError(f'{product_id}: more than one in-app purchase answers.')
    return items[0] if items else None


def create_iap(api, app_id, product_id, cents):
    _, data = api.request('POST', '/v2/inAppPurchases', {'data': {
        'type': 'inAppPurchases',
        'attributes': {
            'name': reference_name(cents),
            'productId': product_id,
            'inAppPurchaseType': 'CONSUMABLE',
            'reviewNote': REVIEW_NOTE,
            'familySharable': False,
        },
        'relationships': {'app': {'data': {'type': 'apps', 'id': app_id}}},
    }}, ok=(201,))
    return data['data']


def ensure_localization(api, iap_id):
    _, data = api.get(f'/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations', limit=50)
    if any(item['attributes'].get('locale') == 'en-US' for item in data.get('data', [])):
        return False
    api.request('POST', '/v1/inAppPurchaseLocalizations', {'data': {
        'type': 'inAppPurchaseLocalizations',
        'attributes': {'locale': 'en-US', 'name': DISPLAY_NAME, 'description': DESCRIPTION},
        'relationships': {'inAppPurchaseV2': {'data': {'type': 'inAppPurchases', 'id': iap_id}}},
    }}, ok=(201,))
    return True


def usa_price_point(api, iap_id, cents):
    wanted = usd_text(cents)
    path = f'/v2/inAppPurchases/{iap_id}/pricePoints?' + urllib.parse.urlencode(
        {'filter[territory]': 'USA', 'limit': 200})
    for _ in range(50):
        _, data = api.request('GET', path)
        for point in data.get('data', []):
            if point['attributes'].get('customerPrice') == wanted:
                return point['id']
        following = (data.get('links') or {}).get('next')
        if not following:
            break
        path = following.replace(API, '', 1)
    raise SetupError(f'No USA price point at {wanted} USD.')


def ensure_price(api, iap_id, cents):
    status, data = api.get(f'/v1/inAppPurchasePriceSchedules/{iap_id}/manualPrices',
                           ok=(200, 404), limit=1)
    if status == 200 and data.get('data'):
        return False
    point = usa_price_point(api, iap_id, cents)
    api.request('POST', '/v1/inAppPurchasePriceSchedules', {
        'data': {
            'type': 'inAppPurchasePriceSchedules',
            'relationships': {
                'inAppPurchase': {'data': {'type': 'inAppPurchases', 'id': iap_id}},
                'baseTerritory': {'data': {'type': 'territories', 'id': 'USA'}},
                'manualPrices': {'data': [{'type': 'inAppPurchasePrices', 'id': '${price}'}]},
            },
        },
        'included': [{
            'type': 'inAppPurchasePrices',
            'id': '${price}',
            'attributes': {'startDate': None},
            'relationships': {
                'inAppPurchasePricePoint': {'data': {'type': 'inAppPurchasePricePoints', 'id': point}},
            },
        }],
    }, ok=(201,))
    return True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='create what is missing')
    parser.add_argument('--app', choices=sorted(APPS), default='ios',
                        help='ios (col_ ids) or mas, the Mac App Store edition (mac_col_ ids)')
    parser.add_argument('--app-id', default=None, help='override the App Store Connect app id')
    args = parser.parse_args(argv)
    default_app_id, prefix = APPS[args.app]
    app_id = args.app_id or default_app_id
    if not args.apply:
        print_plan('App Store Connect collection IAP plan:', plan(app_id, prefix))
        return 0
    api = Apple()
    for _, cents, pid in ladder(prefix):
        iap = find_iap(api, app_id, pid)
        if iap is None:
            iap = create_iap(api, app_id, pid, cents)
            print(f'{pid}: created')
        else:
            kind = iap['attributes'].get('inAppPurchaseType')
            if kind != 'CONSUMABLE':
                raise SetupError(f'{pid} exists as {kind}; it must be CONSUMABLE.')
            print(f'{pid}: exists')
        if ensure_localization(api, iap['id']):
            print(f'{pid}: en-US localization added')
        if ensure_price(api, iap['id'], cents):
            print(f'{pid}: priced at {usd_text(cents)} USD')
    print('Still manual: a review screenshot per item, then submit with an app version.')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except SetupError as error:
        print(f'error: {error}', file=sys.stderr)
        sys.exit(2)
