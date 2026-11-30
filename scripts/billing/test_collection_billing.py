"""Offline tests for the collection setup scripts. Run from this folder:
    python3 -m unittest test_collection_billing
No test sends a request: urlopen is replaced by a guard that fails the test.
"""
import contextlib
import io
import os
import sys
import unittest
import urllib.request
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import collection_ladder  # noqa: E402
import create_asc_collection_iaps as asc  # noqa: E402
import create_play_collection_products as play  # noqa: E402
import create_revenuecat_collection_products as rc  # noqa: E402
import create_stripe_collection_prices as stripe  # noqa: E402

# The same 40 rows as supabase/functions/_shared/collection_price_ladder_test.ts.
TABLE = [(t, 999 + (t - 1) * 1000) for t in range(1, 41)]


def no_network(*_args, **_kwargs):
    raise AssertionError('a dry run must not touch the network')


class LadderTest(unittest.TestCase):
    def test_table(self):
        rows = collection_ladder.ladder()
        self.assertEqual(len(rows), 40)
        for (tier, cents, pid), (t, c) in zip(rows, TABLE):
            self.assertEqual((tier, cents), (t, c))
            self.assertEqual(pid, 'col_%04d' % c)
        self.assertEqual(rows[0][2], 'col_0999')
        self.assertEqual(rows[9][2], 'col_9999')
        self.assertEqual(rows[10][2], 'col_10999')
        self.assertEqual(rows[-1], (40, 39999, 'col_39999'))
        self.assertEqual(collection_ladder.usd_text(39999), '399.99')
        self.assertEqual(collection_ladder.usd_text(999), '9.99')
        for bad in (0, 41, 1.0, '3'):
            with self.assertRaises(ValueError):
                collection_ladder.tier_usd_cents(bad)

    def test_copy_has_no_em_dash(self):
        for text in (collection_ladder.DISPLAY_NAME, collection_ladder.DESCRIPTION,
                     collection_ladder.REVIEW_NOTE):
            self.assertNotIn('—', text)
        self.assertLessEqual(len(collection_ladder.DESCRIPTION), 45)  # Apple's limit


class DryRunTest(unittest.TestCase):
    def run_dry(self, module, argv=()):
        out = io.StringIO()
        with mock.patch.object(urllib.request.OpenerDirector, 'open', no_network), \
                mock.patch.object(urllib.request, 'urlopen', no_network), \
                mock.patch.dict(os.environ, {}, clear=True), \
                contextlib.redirect_stdout(out):
            self.assertEqual(module.main(list(argv)), 0)
        return out.getvalue()

    def test_every_script_defaults_to_an_offline_dry_run(self):
        for module in (stripe, rc, play, asc):
            text = self.run_dry(module)
            self.assertIn('Dry run: nothing was sent', text)
            self.assertIn('col_0999', text)
            self.assertIn('col_39999', text)

    def test_stripe_plan(self):
        self.assertEqual(len(stripe.plan()), 42)
        self.assertEqual(
            stripe.webhook_url(),
            'https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/collection-stripe-webhook')
        self.assertEqual(stripe.WEBHOOK_EVENTS, [
            'checkout.session.completed', 'checkout.session.async_payment_succeeded',
            'charge.refunded', 'charge.dispute.created', 'charge.dispute.closed'])
        params = stripe.price_params(2999, 'col_2999')
        self.assertEqual((params['unit_amount'], params['lookup_key'], params['currency']),
                         ('2999', 'col_2999', 'usd'))
        self.assertEqual(stripe.API_VERSION, '2024-12-18.acacia')

    def test_revenuecat_plan_is_consumable_only(self):
        rows = rc.plan({'ios': 'app1', 'android': 'app2'})
        self.assertEqual(len(rows), 80)
        self.assertTrue(all('consumable' in row and 'no entitlement' in row for row in rows))

    def test_play_body(self):
        body = play.product_body('col_39999', 39999)
        self.assertEqual(body['defaultPrice'], {'priceMicros': '399990000', 'currency': 'USD'})
        self.assertEqual(body['packageName'], 'com.chessEver.app')
        self.assertEqual(body['purchaseType'], 'managedUser')

    def test_asc_plan(self):
        rows = asc.plan()
        self.assertEqual(len(rows), 40)
        self.assertIn('CONSUMABLE', rows[0])
        self.assertIn('USA price 9.99', rows[0])

    def test_apply_without_credentials_stops_before_any_request(self):
        with mock.patch.object(urllib.request.OpenerDirector, 'open', no_network), \
                mock.patch.dict(os.environ, {}, clear=True), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(collection_ladder.SetupError):
                stripe.main(['--apply'])
            with self.assertRaises(collection_ladder.SetupError):
                rc.main(['--apply', '--ios-app-id', 'a', '--android-app-id', 'b'])
            with self.assertRaises(collection_ladder.SetupError):
                play.main(['--apply'])


class StripeApplyTest(unittest.TestCase):
    """--apply against a fake Stripe: creates what is missing, leaves conflicts alone."""

    def test_idempotent_apply(self):
        existing = {'col_0999': {'lookup_key': 'col_0999', 'unit_amount': 999, 'currency': 'usd',
                                 'product': 'chessever_collection', 'type': 'one_time',
                                 'active': True},
                    'col_1999': {'lookup_key': 'col_1999', 'unit_amount': 1500, 'currency': 'usd',
                                 'product': 'chessever_collection', 'type': 'one_time',
                                 'active': True}}
        created = []

        def fake(method, url, headers, body=None, data=None):
            self.assertTrue(headers['Authorization'].startswith('Bearer '))
            self.assertEqual(headers['Stripe-Version'], '2024-12-18.acacia')
            path = url.split('https://api.stripe.com')[1].split('?')[0]
            if method == 'GET' and path == '/v1/products/chessever_collection':
                return 200, {'id': 'chessever_collection'}
            if method == 'GET' and path == '/v1/prices':
                keys = [part.split('=')[1] for part in url.split('?')[1].split('&')
                        if part.startswith('lookup_keys')]
                return 200, {'data': [existing[k] for k in keys if k in existing]}
            if method == 'GET' and path == '/v1/webhook_endpoints':
                return 200, {'data': []}
            created.append((path, data.decode() if data else ''))
            return 200, {'secret': 'whsec_shown_once'}

        out = io.StringIO()
        with mock.patch.object(stripe, 'http_json', fake), \
                mock.patch.dict(os.environ, {'STRIPE_SECRET_KEY': 'sk_live_fake'}, clear=True), \
                contextlib.redirect_stdout(out):
            code = stripe.main(['--apply'])
        self.assertEqual(code, 1)  # col_1999 conflict reported
        prices = [c for c in created if c[0] == '/v1/prices']
        self.assertEqual(len(prices), 38)
        self.assertIn('EXISTS WITH OTHER TERMS', out.getvalue())
        hooks = [c for c in created if c[0] == '/v1/webhook_endpoints']
        self.assertEqual(len(hooks), 1)
        self.assertIn('collection-stripe-webhook', hooks[0][1])
        self.assertEqual(out.getvalue().count('whsec_shown_once'), 1)


if __name__ == '__main__':
    unittest.main()
