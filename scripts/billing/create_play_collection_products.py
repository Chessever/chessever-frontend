#!/usr/bin/env python3
"""Create the 40 collection one-time products on Google Play (com.chessEver.app).

Each product id is a ladder id (col_0999 ...) with one purchase option, "buy"
(legacy compatible, single quantity), priced at the ladder's USD price in the
US and at Play's own conversion of it everywhere else
(monetization.convertRegionPrices), then activated. RevenueCat consumes them
after each purchase (its products are one-time and not non-consumable; see
create_revenuecat_collection_products.py).

This app uses Play's new one-time products model, which refuses the legacy
inappproducts API ("Please migrate to the new publishing API"), so this goes
through monetization.onetimeproducts: patch with allowMissing creates the
product, purchaseOptions:batchUpdateStates activates its buy option.

Dry run by default (no network). --apply reads each product and creates only
the missing ones; an existing product is left as it is (its price is reported
when it differs), and an inactive buy option is activated.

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
PURCHASE_OPTION = 'buy'


def usd_money(cents):
    """A ladder price as a google.type.Money in USD."""
    return {'currencyCode': 'USD', 'units': str(cents // 100),
            'nanos': (cents % 100) * 10_000_000}


def product_body(product_id, cents, converted, package=PACKAGE):
    """The OneTimeProduct for one ladder price.

    converted is Play's convertRegionPrices answer for the USD price: the US
    keeps the exact ladder price, every other region takes Play's conversion,
    and regions Play opens later use its USD and EUR conversion.
    """
    configs = [{'regionCode': 'US', 'price': usd_money(cents), 'availability': 'AVAILABLE'}]
    for region, entry in sorted((converted.get('convertedRegionPrices') or {}).items()):
        price = (entry or {}).get('price')
        if region == 'US' or not price:
            continue
        configs.append({'regionCode': region, 'price': price, 'availability': 'AVAILABLE'})
    option = {
        'purchaseOptionId': PURCHASE_OPTION,
        'buyOption': {'legacyCompatible': True, 'multiQuantityEnabled': False},
        'regionalPricingAndAvailabilityConfigs': configs,
    }
    other = converted.get('convertedOtherRegionsPrice') or {}
    if other.get('usdPrice') and other.get('eurPrice'):
        option['newRegionsConfig'] = {'usdPrice': other['usdPrice'],
                                      'eurPrice': other['eurPrice'],
                                      'availability': 'AVAILABLE'}
    return {
        'packageName': package,
        'productId': product_id,
        'listings': [{'languageCode': 'en-US', 'title': DISPLAY_NAME,
                      'description': DESCRIPTION}],
        'purchaseOptions': [option],
    }


def us_price_cents(product):
    """The US price of an existing product's buy option, in cents, or None."""
    for option in product.get('purchaseOptions') or []:
        if option.get('purchaseOptionId') != PURCHASE_OPTION:
            continue
        for config in option.get('regionalPricingAndAvailabilityConfigs') or []:
            price = config.get('price') or {}
            if config.get('regionCode') == 'US' and price.get('currencyCode') == 'USD':
                return (int(price.get('units') or 0) * 100
                        + int(price.get('nanos') or 0) // 10_000_000)
    return None


def buy_option_state(product):
    for option in product.get('purchaseOptions') or []:
        if option.get('purchaseOptionId') == PURCHASE_OPTION:
            return option.get('state')
    return None


def plan(package=PACKAGE):
    return [f'{package} {pid}: one-time, buy option "{PURCHASE_OPTION}", US {usd_text(c)} USD '
            f'(other regions by Play\'s conversion), "{DISPLAY_NAME}"'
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


def google_error(body):
    return ((body or {}).get('error') or {}).get('message', '')[:300]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='create what is missing')
    parser.add_argument('--package', default=PACKAGE)
    args = parser.parse_args(argv)
    if not args.apply:
        print_plan('Google Play collection products plan:', plan(args.package))
        return 0
    headers = {'Authorization': 'Bearer ' + access_token(), 'Content-Type': 'application/json'}
    app = f'{API}/{urllib.parse.quote(args.package, safe="")}'
    problems = 0
    for _, cents, pid in ladder():
        status, body = http_json('GET', f'{app}/oneTimeProducts/{pid}', headers)
        if status == 200:
            existing = us_price_cents(body)
            if existing != cents:
                problems += 1
                print(f'{pid}: EXISTS WITH ANOTHER US PRICE ({existing}), left alone')
            else:
                print(f'{pid}: exists')
            state = buy_option_state(body)
        elif status == 404:
            status, converted = http_json(
                'POST', f'{app}/pricing:convertRegionPrices', headers,
                {'price': usd_money(cents)})
            if status != 200:
                raise SetupError(f'Play price conversion for {pid} failed ({status}). '
                                 f'{google_error(converted)}'.rstrip())
            version = ((converted.get('regionVersion') or {}).get('version')) or '2022/02'
            query = urllib.parse.urlencode({
                'allowMissing': 'true',
                'updateMask': 'listings,purchaseOptions',
                'regionsVersion.version': version,
            })
            status, created = http_json(
                'PATCH', f'{app}/onetimeproducts/{pid}?{query}', headers,
                product_body(pid, cents, converted, args.package))
            if status != 200:
                raise SetupError(f'Play create {pid} failed ({status}). '
                                 f'{google_error(created)}'.rstrip())
            print(f'{pid}: created')
            state = buy_option_state(created)
        else:
            raise SetupError(f'Play read {pid} failed ({status}). {google_error(body)}'.rstrip())
        if state != 'ACTIVE':
            status, answer = http_json(
                'POST', f'{app}/oneTimeProducts/{pid}/purchaseOptions:batchUpdateStates',
                headers, {'requests': [{'activatePurchaseOptionRequest': {
                    'packageName': args.package, 'productId': pid,
                    'purchaseOptionId': PURCHASE_OPTION}}]})
            if status != 200:
                raise SetupError(f'Play activate {pid} failed ({status}). '
                                 f'{google_error(answer)}'.rstrip())
            print(f'{pid}: buy option activated')
    return 1 if problems else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except SetupError as error:
        print(f'error: {error}', file=sys.stderr)
        sys.exit(2)
