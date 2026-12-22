import unittest
from unittest import mock

import app_update_control as control

RELEASES = ['40.9.1+4232', '40.10.0+4260']


class ControlTest(unittest.TestCase):
    """What the buttons send, with Supabase and Shorebird replaced."""

    def run_action(self, *argv, patches=(), rows=()):
        self.calls = []

        def rest(path, body=None):
            if body is None:
                return list(rows)
            if body.get('p_platform') == 'none':
                error = control.ControlError('refused')
                error.code = '23514'
                raise error
            self.calls.append((body['p_platform'], body['p_target'], body['p_mode'],
                               body['p_min_patch'], bool(body['p_deadline'])))
            return []

        def shorebird(*args):
            if args[1] == 'list':
                return {'patches': list(patches)}
            self.calls.append(args)
            return {}

        with mock.patch.object(control, 'rest', rest), \
                mock.patch.object(control, 'shorebird', shorebird), \
                mock.patch.object(control, 'token', lambda: 't'), \
                mock.patch.object(control.sps, 'released_versions', lambda: RELEASES):
            return control.main(list(argv))

    def patch(self, number, platform, channel='stable', rolled_back=False):
        return {'number': number, 'platform': platform, 'channel': channel,
                'is_rolled_back': rolled_back}

    def test_force_needs_a_live_patch_on_stable(self):
        for patches in ([], [self.patch(2, 'ios', 'staging')],
                        [self.patch(2, 'ios', rolled_back=False), self.patch(3, 'android')]):
            self.assertEqual(self.run_action('force', '--patch', '2', patches=patches), 1)
            self.assertEqual(self.calls, [])
        both = [self.patch(2, 'ios'), self.patch(2, 'android')]
        self.assertEqual(self.run_action('force', '--patch', '2', patches=both), 0)
        self.assertEqual(self.calls, [('android', '40.10.0+4260', 'forced', 2, False),
                                      ('ios', '40.10.0+4260', 'forced', 2, False)])

    def test_many_releases_need_a_typed_confirmation(self):
        for releases in ('all', '4231-4260', '4231-'):
            self.assertEqual(self.run_action('force', '--releases', releases), 1)
            self.assertEqual(self.calls, [])
        self.assertEqual(self.run_action('force', '--releases', 'all', '--urgent',
                                         '--platform', 'ios', '--confirm', 'ALL'), 0)
        self.assertEqual(self.calls, [('ios', '*', 'forced', None, True)])

    def test_mistakes_write_nothing(self):
        for argv in (('force', '--releases', '4260-4231', '--confirm', 'ALL'),
                     ('force', '--releases', '40.1.0+1'),
                     ('force', '--releases', 'all', '--patch', '2', '--confirm', 'ALL'),
                     ('silent', '--urgent'),
                     ('rollback', '--releases', '40.9.1+4232'),
                     ('rollback', '--releases', 'all', '--patch', '2'),
                     ('rollout', '--patch', '1', '--percentage', '0')):
            self.assertEqual(self.run_action(*argv), 1, argv)
            self.assertEqual(self.calls, [], argv)

    def test_stopping_needs_no_confirmation(self):
        self.assertEqual(self.run_action('clear', '--releases', 'all'), 0)
        self.assertEqual([c[2] for c in self.calls], [None, None])
        self.assertEqual(self.run_action('off'), 0)
        self.assertEqual(self.calls, [('all', '*', 'off', None, False)])

    def test_rollback_ends_the_force_first_and_wakes_phones_after(self):
        self.assertEqual(self.run_action(
            'rollback', '--releases', '40.9.1+4232', '--patch', '2', '--platform', 'ios',
            rows=[{'platform': 'ios', 'release_version': '40.9.1+4232',
                   'required_patch': 2, 'mode': None}]), 0)
        rule = ('ios', '40.9.1+4232', 'forced', None, False)
        self.assertEqual(self.calls[0], rule)
        self.assertEqual(self.calls[1][:2], ('patches', 'rollback'))
        self.assertIn('ios', self.calls[1])
        self.assertEqual(self.calls[2], rule)

    def test_a_token_the_database_refuses_stops_everything(self):
        def refuse(path, body=None):
            error = control.ControlError('refused')
            error.code = '42501'
            raise error
        with mock.patch.object(control, 'rest', refuse), \
                mock.patch.object(control, 'token', lambda: 't'):
            self.assertEqual(control.main(['off']), 1)


if __name__ == '__main__':
    unittest.main()
