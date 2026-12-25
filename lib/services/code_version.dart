import 'package:package_info_plus/package_info_plus.dart';
import 'package:upgrader/upgrader.dart';

/// The version of this Dart code: `version:` in pubspec.yaml without the build
/// number. A Shorebird patch replaces it with the rest of the code, while
/// [PackageInfo] keeps naming the store build underneath.
///
/// Bump it together with pubspec.yaml; test/forced_update_policy_test.dart
/// fails when the two differ.
const codeVersion = '40.12.10';

/// What the reader really runs: the higher of the store build's version and
/// the code's. Null when the store build's version is unknown.
String? runningVersion(String? binary, {String code = codeVersion}) {
  final installed = Upgrader.parseVersion(binary, 'installedVersion', false);
  final patched = Upgrader.parseVersion(code, 'codeVersion', false);
  if (installed == null) return null;
  return patched != null && patched > installed ? code : binary;
}

/// The version a store offer is measured against. Below the remote minimum
/// (`min_app_version`) that is the store build's own: the minimum asks for new
/// native code, which no patch brings.
String? versionForOffer(
  String? binary, {
  required bool belowMinimum,
  String code = codeVersion,
}) => belowMinimum ? binary : runningVersion(binary, code: code);

/// The build under [runningVersion], for support: "Build 4294", or
/// "Build 4258 of 40.10.0, patch 3" once a patch runs on an older store build.
String buildLine(PackageInfo info, {int patch = 0, String code = codeVersion}) {
  final older = runningVersion(info.version, code: code) != info.version;
  return [
    'Build ${info.buildNumber}${older ? ' of ${info.version}' : ''}',
    if (patch > 0) 'patch $patch',
  ].join(', ');
}
