import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// `Folder Created` after the reader made a folder or a database.
/// [nodeType] is the folder's node type (`folder`, `database`...).
void logLibraryFolderCreated({
  required String? nodeType,
  required String source,
  bool hasParent = false,
}) {
  Telemetry.log(TelemetryEvents.folderCreated, {
    'folder_kind': nodeType,
    'source': source,
    'has_parent': hasParent,
  });
}

/// `Game Saved` after games landed in the Library.
void logLibraryGamesSaved({
  required String source,
  required int gamesCount,
  int foldersCount = 1,
  String destination = 'library',
}) {
  if (gamesCount <= 0) return;
  Telemetry.log(TelemetryEvents.gameSaved, {
    'destination': destination,
    'source': source,
    'games_count': gamesCount,
    'folders_count': foldersCount,
  });
}
