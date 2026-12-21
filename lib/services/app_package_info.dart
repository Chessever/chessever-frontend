import 'package:package_info_plus/package_info_plus.dart';

Future<PackageInfo>? _inFlight;

/// The app's [PackageInfo], one platform-channel read for every caller.
///
/// `PackageInfo.fromPlatform` keeps its answer once it has one, but callers
/// that ask before it answers each start their own channel read, and at
/// startup half a dozen do (telemetry, pushes, the patch gate, in-app
/// messages, analytics, background grace). They now share the one in flight
/// (M16). Nothing else is kept: a failed read is asked again, and the plugin's
/// own cache (including test mock values) answers afterwards.
///
/// Always read the version from here, never from a dart-define, which drifts
/// from the store build after a Shorebird patch.
Future<PackageInfo> appPackageInfo() {
  final inFlight = _inFlight;
  if (inFlight != null) return inFlight;
  final read = PackageInfo.fromPlatform();
  _inFlight = read;
  read.then((_) => _inFlight = null, onError: (Object _) => _inFlight = null);
  return read;
}
