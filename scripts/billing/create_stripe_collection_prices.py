#!/usr/bin/env python3
"""Create the Stripe side of paid collections (CONTRACT sections 1 and 3.3).

- One Product, "ChessEver collection" (id chessever_collection).
- 40 one-time USD Prices on it, lookup_key = the ladder product id (col_0999 ...).
- The webhook endpoint for collection-stripe-webhook with the five events it
  handles. Its signing secret is printed ONCE: store it as the Supabase secret
  STRIPE_COLLECTION_WEBHOOK_SECRET and nowhere else.

Dry run by default (no network). --apply reads what exists and creates only
what is missing, so it is safe to re-run. A price whose lookup_key exists with
another amount is reported and left alone, never transferred.

The key comes only from the environment: STRIPE_SECRET_KEY. Never run against
production without the owner.
"""
import argparse
import os
import sys
import urllib.parse

from collection_ladder import SetupError, http_json, ladder, print_plan, usd_text

API = 'https://api.stripe.com'
API_VERSION = '2024-12-18.acacia'  # pinned like supabase/functions/_shared/stripe_client.ts
PRODUCT_ID = 'chessever_collection'
PRODUCT_NAME = 'ChessEver collection'
PROJECT_REF = 'oelbsuggrzyqwzmvidju'
WEBHOOK_EVENTS = [
    'checkout.session.completed',
    'checkout.session.async_payment_succeeded',
    'charge.refunded',
    'charge.dispute.created',
    'charge.dispute.closed',
]


def webhook_url(project_ref=PROJECT_REF):
    return f'https://{project_ref}.supabase.co/functions/v1/collection-stripe-webhook'


def price_params(cents, product_id):
    return {
        'product': PRODUCT_ID,
        'currency': 'usd',
        'unit_amount': str(cents),
        'lookup_key': product_id,
        'nickname': f'Collection {usd_text(cents)}',
        'metadata[purchase_kind]': 'collection',
    }


def plan(project_ref=PROJECT_REF):
    rows = [f'product {PRODUCT_ID} "{PRODUCT_NAME}"']
    rows += [f'price {pid}: {usd_text(c)} USD one-time' for _, c, pid in ladder()]
    rows.append(f'webhook {webhook_url(project_ref)} events={",".join(WEBHOOK_EVENTS)}')
    return rows


class Stripe:
    def __init__(self, key):
        self.headers = {
            'Authorization': 'Bearer ' + key,
            'Stripe-Version': API_VERSION,
            'Content-Type': 'application/x-www-form-urlencoded',
        }

    def call(self, method, path, params=None, ok=(200,)):
        query = urllib.parse.urlencode(params or {}, doseq=True)
        url = API + path
        data = None
        if method == 'GET' and query:
            url += '?' + query
        elif query:
            data = query.encode()
        status, body = http_json(method, url, self.headers, data=data)
        if status not in ok:
            code = (body.get('error') or {}).get('code') or status
            raise SetupError(f'Stripe {method} {path} failed ({code}).')
        return status, body


def ensure_product(stripe):
    status, body = stripe.call('GET', f'/v1/products/{PRODUCT_ID}', ok=(200, 404))
    if status == 200:
        print(f'product {PRODUCT_ID}: exists')
        return
    stripe.call('POST', '/v1/products', {
        'id': PRODUCT_ID,
        'name': PRODUCT_NAME,
        'metadata[purchase_kind]': 'collection',
    })
    print(f'product {PRODUCT_ID}: created')


def existing_prices(stripe):
    found = {}
    ids = [pid for _, _, pid in ladder()]
    for start in range(0, len(ids), 10):
        _, body = stripe.call('GET', '/v1/prices', {
            'lookup_keys[]': ids[start:start + 10], 'limit': '10'})
        for price in body.get('data', []):
            found[price.get('lookup_key')] = price
    return found


def ensure_prices(stripe):
    found = existing_prices(stripe)
    problems = 0
    for _, cents, pid in ladder():
        price = found.get(pid)
        if price is None:
            stripe.call('POST', '/v1/prices', price_params(cents, pid))
            print(f'price {pid}: created')
            continue
        product = price.get('product')
        product = product.get('id') if isinstance(product, dict) else product
        if (price.get('unit_amount') != cents or price.get('currency') != 'usd'
                or product != PRODUCT_ID or price.get('type') != 'one_time'):
            problems += 1
            print(f'price {pid}: EXISTS WITH OTHER TERMS, left alone')
        elif not price.get('active'):
            problems += 1
            print(f'price {pid}: exists but inactive, left alone')
        else:
            print(f'price {pid}: exists')
    return problems


def ensure_webhook(stripe, url):
    _, body = stripe.call('GET', '/v1/webhook_endpoints', {'limit': '100'})
    for endpoint in body.get('data', []):
        if endpoint.get('url') == url:
            missing = set(WEBHOOK_EVENTS) - set(endpoint.get('enabled_events', []))
            note = f', missing events {sorted(missing)}' if missing else ''
            print(f'webhook {url}: exists (secret not shown again){note}')
            return 1 if missing else 0
    _, created = stripe.call('POST', '/v1/webhook_endpoints', {
        'url': url,
        'enabled_events[]': WEBHOOK_EVENTS,
        'api_version': API_VERSION,
        'description': 'ChessEver paid collections (collection-stripe-webhook)',
        'metadata[purchase_kind]': 'collection',
    })
    print(f'webhook {url}: created')
    print('STRIPE_COLLECTION_WEBHOOK_SECRET (shown once, store it as a Supabase secret now):')
    print(created.get('secret', ''))
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='create what is missing')
    parser.add_argument('--project-ref', default=PROJECT_REF)
    parser.add_argument('--prices-only', action='store_true',
                        help='the Product and its 40 Prices only; add the webhook once '
                             'collection-stripe-webhook is deployed')
    args = parser.parse_args(argv)
    if not args.apply:
        print_plan('Stripe collection setup plan:', plan(args.project_ref))
        return 0
    key = os.environ.get('STRIPE_SECRET_KEY', '').strip()
    if not key:
        raise SetupError('STRIPE_SECRET_KEY is not set.')
    if key.startswith(('sk_test_', 'rk_test_')):
        print('Note: test-mode key. collection-stripe-webhook refuses test-mode events.')
    stripe = Stripe(key)
    ensure_product(stripe)
    problems = ensure_prices(stripe)
    if args.prices_only:
        print('Webhook skipped (--prices-only): run again without it after deploying '
              'collection-stripe-webhook.')
    else:
        problems += ensure_webhook(stripe, webhook_url(args.project_ref))
    return 1 if problems else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except SetupError as error:
        print(f'error: {error}', file=sys.stderr)
        sys.exit(2)
