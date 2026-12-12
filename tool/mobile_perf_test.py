import unittest

from mobile_perf import physical_target, validate_report


class PhysicalOnly(unittest.TestCase):
    def test_non_mobile_and_unknown_emulator_status_are_rejected(self):
        for platform, emulator in [('windows-x64', False), ('web-javascript', False),
                                   ('android-x64', True), ('ios', True), ('ios', None)]:
            with self.subTest(platform=platform, emulator=emulator), self.assertRaises(ValueError):
                physical_target([dict(id='device', targetPlatform=platform, emulator=emulator,
                                      isSupported=True)], 'device')

    def test_exact_supported_physical_target_only(self):
        for platform in ['ios', 'android-arm64']:
            row = dict(id='device', targetPlatform=platform, emulator=False, isSupported=True)
            self.assertEqual(physical_target([row], 'device'), row)
            with self.assertRaises(ValueError):
                physical_target([row], 'dev')
            with self.assertRaises(ValueError):
                physical_target([dict(row, isSupported=False)], 'device')

    def test_empty_or_diagnostic_run_is_not_a_timing_result(self):
        with self.assertRaises(ValueError):
            validate_report({}, False)
        with self.assertRaises(ValueError):
            validate_report({'engineBursts': 5, 'scroll200': {'diagnostic': True}}, False)


if __name__ == '__main__':
    unittest.main()
