"""Profile ChessEver on a dedicated, explicitly selected physical test device.

Run steps and measurement caveats: integration_test/README.md.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def physical_target(devices, device_id):
    matches = [d for d in devices if d.get('id') == device_id]
    if len(matches) != 1:
        raise ValueError('Choose one exact device ID from flutter devices.')
    device = matches[0]
    platform = device.get('targetPlatform', '')
    if (device.get('emulator') is not False or device.get('isSupported') is not True
            or not (platform == 'ios' or platform.startswith('android-'))):
        raise ValueError('A supported physical iOS or Android target is required.')
    if not re.fullmatch(r'[A-Za-z0-9._:-]+', device_id):
        raise ValueError('Unsupported device ID; use a USB-connected test device.')
    return device


def validate_report(data, diagnostic):
    if not data or data.get('engineBursts', 0) < 1:
        raise ValueError('Missing Stockfish workload')
    for key in ['scroll200', 'broadcast', 'dragEngine']:
        row = data.get(key, {})
        if row.get('diagnostic') is not diagnostic:
            raise ValueError(f'{key}: missing or mismatched cohort')
        if (row.get('frames', 0) < 100 or row['frames'] != len(row.get('samples', []))
                or not row.get('sumMs') or row.get('displayHz', 0) <= 0
                or row['displayHz'] != row.get('displayHzEnd')):
            raise ValueError(f'{key}: incomplete data or changed display rate')
        if diagnostic and not data.get(key + 'Timeline', {}).get('traceEvents'):
            raise ValueError(f'{key}: missing diagnostic timeline')


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('mode', choices=['check', 'timing', 'trace', 'startup'])
    parser.add_argument('--device', required=True, help='Exact ID, not a prefix')
    parser.add_argument('--output', type=Path, help='New private directory outside checkout')
    parser.add_argument('--dedicated', action='store_true',
                        help='Confirm the QA device has no personal/store installation')
    parser.add_argument('--event', help='Public event ID visible on Today, startup only')
    parser.add_argument('--defines', type=Path, help='Private mobile client configuration outside checkout')
    args = parser.parse_args()
    flutter = shutil.which('flutter.bat' if os.name == 'nt' else 'flutter')
    if not flutter:
        parser.error('Put the locked Flutter SDK on PATH first.')

    def output(*command):
        return subprocess.check_output(command, cwd=ROOT, encoding='utf-8').strip()

    device = physical_target(json.loads(output(flutter, 'devices', '--machine')), args.device)
    if device['targetPlatform'] == 'ios' and sys.platform != 'darwin':
        parser.error('Physical iOS profiling requires a Mac with Xcode.')
    if args.mode == 'check':
        print('Physical device available:', device['targetPlatform'], device.get('sdk'))
        return
    if not args.dedicated or args.output is None:
        parser.error('Use --dedicated and --output. Never replace a personal installation.')
    dest = args.output.resolve()
    if dest == ROOT or ROOT in dest.parents or dest.exists():
        parser.error('--output must be a new directory outside the repository')
    flags = ['-d', args.device, '--profile', '--flavor', 'production', '--no-pub',
             '--dart-define=PERF_PHYSICAL=true']
    if args.defines:
        path = args.defines.resolve()
        if ROOT in path.parents or not path.is_file() or any(c in str(path) for c in '&|%<>^'):
            parser.error('Use a private client config file outside the checkout')
        flags.append('--dart-define-from-file=' + str(path))
    if args.mode == 'startup':
        if not args.defines or not re.fullmatch(r'[a-zA-Z0-9_-]+', args.event or ''):
            parser.error('Startup requires --defines and a visible public --event')
        flags += ['--target=integration_test/mobile_startup.dart',
                  '--dart-define=PERF_EVENT_ID=' + args.event]
    else:
        flags += ['--target=integration_test/mobile_profile_test.dart',
                  '--driver=test_driver/mobile_perf.dart']
        if args.mode == 'trace':
            flags.append('--dart-define=PERF_TRACE=true')
    dest.mkdir(parents=True, mode=0o700)
    metadata = dict(mode=args.mode, platform=device['targetPlatform'], sdk=device.get('sdk'),
                    revision=output('git', 'rev-parse', 'HEAD'),
                    dirty=bool(output('git', 'status', '--porcelain')),
                    flutter=json.loads(output(flutter, '--version', '--machine'))['frameworkRevision'])
    (dest / 'run.json').write_text(json.dumps(metadata, indent=2), encoding='utf-8')
    if args.mode == 'startup':
        # Keep only the benchmark markers. Never save general client logs or keys.
        with subprocess.Popen([flutter, 'run', *flags], cwd=ROOT, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, encoding='utf-8',
                              errors='replace') as proc:
            assert proc.stdin is not None and proc.stdout is not None
            for line in proc.stdout:
                print(line, end='', flush=True)
                marker = re.search(r'MOBILE_STARTUP (complete|incomplete) ', line)
                if not marker:
                    continue
                if marker.group(1) == 'complete':
                    metrics = json.loads(line[marker.end():])
                    (dest / 'startup.json').write_text(json.dumps(metrics), encoding='utf-8')
                # Either marker ends the launch: quit as the q key would, so the
                # next repeat starts from a terminated process.
                try:
                    proc.stdin.write('q')
                    proc.stdin.flush()
                except OSError:
                    pass
        if proc.returncode or not (dest / 'startup.json').exists():
            raise ValueError('Incomplete cold start; discard this launch.')
    else:
        env = dict(os.environ, FLUTTER_TEST_OUTPUTS_DIR=str(dest))
        result = subprocess.run([flutter, 'drive', *flags], cwd=ROOT, env=env)
        if result.returncode:
            raise SystemExit(result.returncode)
        report = json.loads((dest / 'integration_response_data.json').read_text(encoding='utf-8'))
        validate_report(report, args.mode == 'trace')
        for key in ['scroll200', 'broadcast', 'dragEngine']:
            print(key, json.dumps({k: v for k, v in report[key].items() if k != 'samples'}))


if __name__ == '__main__':
    try:
        main()
    except ValueError as exc:
        raise SystemExit(str(exc)) from None
