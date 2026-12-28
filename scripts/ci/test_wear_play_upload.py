"""The watch's upload must never touch the phone's release, whatever Google says."""
import copy
import tempfile
import unittest
from unittest import mock

import wear_play_upload as wear

PHONE = {'track': 'production', 'releases': [{'versionCodes': ['4320'], 'status': 'completed'}]}
WATCH = {'track': 'wear:alpha', 'releases': [{'versionCodes': ['100004300'], 'status': 'completed'}, {'versionCodes': ['100004301'], 'status': 'draft'}]}


class Answer:
    def __init__(self, body, status=200):
        self.body, self.status_code, self.content = body, status, b'x'

    def json(self):
        return self.body


class Google:
    """Play as far as this script uses it."""

    def __init__(self, tracks=(PHONE, WATCH), codes=(4320, 100004300), code=100004400, refuse=None, status=400, meddles=False, phone=("PUBLISHED",)):
        self.tracks = {t['track']: copy.deepcopy(t) for t in tracks}
        self.codes, self.code, self.refuse, self.status, self.meddles, self.phone, self.calls = codes, code, refuse, status, meddles, phone, []

    def request(self, method, url, **more):
        if '/edits' not in url:
            self.calls.append((method, 'releases'))
            return Answer({'releases': [{'releaseLifecycleState': 'RELEASE_LIFECYCLE_STATE_' + s} for s in self.phone]})
        path = url.split('/edits', 1)[1]
        self.calls.append((method, path))
        if self.refuse and self.refuse in path:
            return Answer({'error': {'status': 'INVALID', 'message': 'CHANGES_ALREADY_IN_REVIEW'}}, self.status)
        if method == 'POST' and path == '':
            return Answer({'id': 'e'})
        if method == 'GET' and path.endswith('/tracks'):
            return Answer({'tracks': copy.deepcopy(list(self.tracks.values()))})
        if method == 'GET':
            return Answer({'bundles': [{'versionCode': c} for c in self.codes]})
        if method == 'PUT':
            self.tracks[more['json']['track']] = more['json']
            if self.meddles:
                self.tracks['production']['releases'][0]['status'] = 'halted'
        return Answer({'versionCode': self.code})

    def committed(self):
        return [p for m, p in self.calls if ':commit' in p]


class WearUploadTest(unittest.TestCase):
    def setUp(self):
        self.bundle = tempfile.NamedTemporaryFile()
        self.addCleanup(self.bundle.close)
        patch = mock.patch.object(wear, 'version', lambda: ('40.14.0', 100004400))
        patch.start()
        self.addCleanup(patch.stop)

    def go(self, google, mode='upload', track='wear:alpha'):
        wear.run(google, mode, self.bundle.name, track, say=lambda text: None)

    def test_a_draft_that_refuses_during_a_review_and_sends_nothing(self):
        google = Google()
        self.go(google)
        self.assertEqual(google.committed(), ['/e:commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW&changesNotSentForReview=true'])
        self.assertEqual([(r['status'], r['versionCodes']) for r in google.tracks['wear:alpha']['releases']], [('completed', ['100004300']), ('draft', ['100004400'])])
        self.assertEqual(google.tracks['production'], PHONE)

    def test_a_dry_run_only_reads(self):
        google = Google()
        self.go(google, 'plan')
        self.assertEqual({m for m, p in google.calls if p != ''}, {'GET', 'DELETE'})

    def test_stops_without_a_commit(self):
        cases = {
            'a phone track': (Google(), 'production'),
            'a missing track': (Google(), 'wear:beta'),
            'a used code': (Google(codes=(4320, 100004400)), 'wear:alpha'),
            'another code in the bundle': (Google(code=4400), 'wear:alpha'),
            'a changed phone track': (Google(meddles=True), 'wear:alpha'),
            'a refused check': (Google(refuse=':validate'), 'wear:alpha'),
        }
        for name, (google, track) in cases.items():
            with self.subTest(name), self.assertRaises(wear.Stop):
                self.go(google, track=track)
            self.assertEqual(google.committed(), [], name)

    def test_a_phone_release_on_its_way_stops_it_before_any_edit(self):
        for state in ('IN_REVIEW', 'APPROVED_NOT_PUBLISHED', 'NOT_SENT_FOR_REVIEW', 'QUEUED', 'NOT_APPROVED', 'SOMETHING_NEW'):
            for mode in ('plan', 'upload'):
                google = Google(phone=('PUBLISHED', state))
                with self.subTest(state), self.assertRaises(wear.Stop):
                    self.go(google, mode)
                self.assertEqual(google.calls, [('GET', 'releases')])

    def test_a_server_error_at_the_end_is_not_called_unchanged(self):
        with self.assertRaises(wear.Unknown):
            self.go(Google(refuse=':commit', status=503))

    def test_a_running_review_is_an_error(self):
        with self.assertRaisesRegex(wear.Stop, 'CHANGES_ALREADY_IN_REVIEW'):
            self.go(Google(refuse=':commit'))


class PhoneTest(unittest.TestCase):
    def ask(self, answers):
        session = mock.Mock()
        session.request.side_effect = lambda method, url, **more: answers.get(url.split('wear%3A')[1].split('/')[0], Answer({}, 404))
        wear.phone_may_upload(session, say=lambda text: None)

    def releases(self, state):
        return Answer({'releases': [{'releaseLifecycleState': 'RELEASE_LIFECYCLE_STATE_' + state}]})

    def test_the_phone_waits_for_a_review_of_the_watch(self):
        for state in ('IN_REVIEW', 'QUEUED'):
            with self.subTest(state), self.assertRaises(wear.Stop):
                self.ask({'alpha': self.releases(state)})

    def test_otherwise_the_phone_goes_on(self):
        self.ask({})
        self.ask({'production': self.releases('PUBLISHED'), 'alpha': self.releases('DRAFT')})

    def test_no_answer_is_not_a_yes(self):
        with self.assertRaises(wear.Stop):
            self.ask({'production': Answer({}, 503)})


class VersionTest(unittest.TestCase):
    def test_the_watch_counts_from_a_hundred_million(self):
        name, code = wear.version()
        self.assertRegex(name, r'^\d+\.\d+\.\d+$')
        self.assertTrue(100_000_000 < code < 200_000_000)


if __name__ == '__main__':
    unittest.main()
