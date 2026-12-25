import 'package:chessever2/services/app_package_info.dart';
import 'package:chessever2/services/code_version.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// The version people really run, a patch's code included ([runningVersion]).
final appVersionProvider = FutureProvider<String>((ref) async {
  final packageInfo = await appPackageInfo();
  return runningVersion(packageInfo.version) ?? packageInfo.version;
});

/// The store build and patch under it, for support ([buildLine]).
final appBuildLineProvider = FutureProvider<String>((ref) async {
  final packageInfo = await appPackageInfo();
  var patch = 0;
  try {
    patch =
        (await ShorebirdUpdater().readCurrentPatch().timeout(
          const Duration(seconds: 5),
        ))?.number ??
        0;
  } catch (_) {}
  return buildLine(packageInfo, patch: patch);
});
