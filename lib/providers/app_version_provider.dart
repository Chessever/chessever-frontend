import 'package:chessever2/services/app_package_info.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Provider for app version information
final appVersionProvider = FutureProvider<String>((ref) async {
  final packageInfo = await appPackageInfo();
  return packageInfo.version;
});
