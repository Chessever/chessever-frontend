#!/usr/bin/env python3
"""Create the 40 collection one-time products on Google Play (com.chessEver.app).

Each product id is a ladder id (col_0999 ...), managed, active, priced in USD
with other countries converted by Play. RevenueCat consumes them because its
products are type consumable (see create_revenuecat_collection_products.py).

Uses the Android Publisher inappproducts API (insert with
autoConvertMissingPrices). Before running --apply, confirm in Play Console that
this API still accepts new one-time products for the app; apps migrated to the
newer one-time products model are managed through monetization.onetimeproducts
instead. Also confirm that 399.99 USD is within Play's one-time maximum.

Dry run by default (no network). --apply reads each product and inserts only
the missing ones. An existing product with another USD price is reported and
left alone.

Credentials, environment only: GOOGLE_PLAY_SERVICE_ACCOUNT_JSON (the service
account JSON itself; GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS is accepted too,
as in mobile-release.yml). Needs google-auth. Never run against production
without the owner.
"""
import argparse
import json
import os
import sys
import urllib.parse

from collection_ladder import (DESCRIPTION, DISPLAY_NAME, SetupError, http_json, ladder,
                               print_plan, usd_text)

PACKAGE = 'com.chessEver.app'
API = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications'
SCOPE = 'https://www.googleapis.com/auth/androidpublisher'


def product_body(product_id, cents, package=PACKAGE):
    return {
        'packageName': package,
        'sku': product_id,
        'status': 'active',
        'purchaseType': 'managedUser',
        'defaultLanguage': 'en-US',
        'defaultPrice': {'priceMicros': str(cents * 10_000), 'currency': 'USD'},
        'listings': {'en-US': {'title': DISPLAY_NAME, 'description': DESCRIPTION}},
    }


def plan(package=PACKAGE):
    return [f'{package} {pid}: one-time, {usd_text(c)} USD, "{DISPLAY_NAME}"'
            for _, c, pid in ladder()]


def access_token():
    raw = (os.environ.get('GOOGLE_PLAY_SERVICE_ACCOUNT_JSON')
           or os.environ.get('GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS') or '').strip()
    if not raw:
        raise SetupError('GOOGLE_PLAY_SERVICE_ACCOUNT_JSON is not set.')
    try:
        from google.auth.transport.requests import Request
        from google.oauth2 import service_account
    except ImportError:
        raise SetupError('google-auth is required for --apply (pip install google-auth).') from None
    credentials = service_account.Credentials.from_service_account_info(
        json.loads(raw), scopes=[SCOPE])
    credentials.refresh(Request())
    return credentials.token


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='create what is missing')
    parser.add_argument('--package', default=PACKAGE)
    args = parser.parse_args(argv)
    if not args.apply:
        print_plan('Google Play collection products plan:', plan(args.package))
        return 0
    headers = {'Authorization': 'Bearer ' + access_token(), 'Content-Type': 'application/json'}
    base = f'{API}/{urllib.parse.quote(args.package, safe="")}/inappproducts'
    problems = 0
    for _, cents, pid in ladder():
        status, body = http_json('GET', f'{base}/{pid}', headers)
        if status == 200:
            price = body.get('defaultPrice') or {}
            if price.get('currency') != 'USD' or price.get('priceMicros') != str(cents * 10_000):
                problems += 1
                print(f'{pid}: EXISTS WITH ANOTHER PRICE, left alone')
            else:
                print(f'{pid}: exists')
            continue
        if status != 404:
            message = (body.get('error') or {}).get('message', '')[:300]
            raise SetupError(f'Play read {pid} failed ({status}). {message}'.rstrip())
        status, body = http_json(
            'POST', f'{base}?autoConvertMissingPrices=true', headers, product_body(pid, cents, args.package))
        if status != 200:
            message = (body.get('error') or {}).get('message', '')[:200]
            raise SetupError(f'Play insert {pid} failed ({status}). {message}')
        print(f'{pid}: created')
    return 1 if problems else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except SetupError as error:
        print(f'error: {error}', file=sys.stderr)
        sys.exit(2)
