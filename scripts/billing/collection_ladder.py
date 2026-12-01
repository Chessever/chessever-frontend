"""The collection price ladder for the store and Stripe setup scripts.

Same rule as supabase/functions/_shared/collection_price_ladder.ts (CONTRACT
section 1): tier n (1-40) costs 999 + (n-1)*1000 US cents; the product id is
"col_" plus the cents padded to 4 digits. One id on the App Store, Google
Play, RevenueCat and as the Stripe Price lookup_key.

The Mac App Store edition sells the same ladder under "mac_" plus that id
(mac_col_0999 ... mac_col_39999, CONTRACT section 9).
"""
import json
import urllib.error
import urllib.request

LADDER_TIERS = 40
MAC_PREFIX = 'mac_'

# Store copy. One plain line, no price in the text (the store shows it).
DISPLAY_NAME = 'Collection'
DESCRIPTION = 'Unlocks one collection on every device.'
REVIEW_NOTE = (
    'Each consumable unlocks one ChessEver collection (a book of annotated games) '
    'chosen in the app before purchase. Ownership is bound to the signed-in '
    'account on our server and restored from there on every device, so the '
    'item is consumed after the server records it.'
)


def tier_usd_cents(tier):
    if not isinstance(tier, int) or not 1 <= tier <= LADDER_TIERS:
        raise ValueError(f'not a ladder tier: {tier!r}')
    return 999 + (tier - 1) * 1000


def tier_product_id(tier):
    return f'col_{tier_usd_cents(tier):04d}'


def tier_mac_product_id(tier):
    return MAC_PREFIX + tier_product_id(tier)


def usd_text(cents):
    return f'{cents // 100}.{cents % 100:02d}'


def ladder(prefix=''):
    """[(tier, cents, product_id), ...] for all 40 tiers.

    prefix is '' for the phone stores and Stripe, MAC_PREFIX for the Mac App Store.
    """
    if prefix not in ('', MAC_PREFIX):
        raise ValueError(f'unknown product id prefix: {prefix!r}')
    return [(t, tier_usd_cents(t), prefix + tier_product_id(t))
            for t in range(1, LADDER_TIERS + 1)]


class SetupError(RuntimeError):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        return None


def http_json(method, url, headers, body=None, data=None):
    """One HTTPS request; returns (status, json). Never echoes secrets."""
    if not url.startswith('https://'):
        raise SetupError('Refusing a non-HTTPS request.')
    payload = data if data is not None else (
        json.dumps(body).encode() if body is not None else None)
    request = urllib.request.Request(url, data=payload, headers=headers, method=method)
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(request, timeout=60) as response:
            raw = response.read()
            return response.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            parsed = json.loads(raw) if raw else {}
        except ValueError:
            parsed = {}
        return error.code, parsed
    except urllib.error.URLError:
        raise SetupError(f'{method} {url.split("?")[0]} could not connect.') from None


def print_plan(title, rows):
    print(title)
    for row in rows:
        print('  ' + row)
    print('Dry run: nothing was sent. Re-run with --apply to create what is missing.')
