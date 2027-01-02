import 'package:chessever2/repository/local_storage/local_storage_repository.dart';

/// The preferences of a phone that holds only [values], as the app reads them.
/// The app keeps one instance for the whole process, and all test files share
/// that process, so a test must not assume it is the first to open it.
Future<SharedPreferences> phonePrefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues(values);
  final prefs = (await SharedPreferencesService.instance.initialize())!;
  await prefs.reload();
  return prefs;
}
