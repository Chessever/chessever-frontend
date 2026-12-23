/// Library-related constants and utility functions.
///
/// This file contains shared constants and helper methods used across
/// library-related screens and widgets.
library;

import 'package:chessever2/repository/library/models/library_folder.dart';

/// Maximum number of databases a free user can create, beside the ones every
/// account comes with (see [ownedDatabaseCount]).
/// After reaching this limit, users must upgrade to premium.
const int kFreeBookCreationLimit = 3;

/// How many of [folders] count toward [kFreeBookCreationLimit]: the databases
/// the user made. Folders, followed books, Likes and the database every
/// account starts with are not theirs to spend a slot on.
int ownedDatabaseCount(Iterable<LibraryFolder> folders) {
  final createdAt = {for (final f in folders) f.id: f.createdAt};
  // The starter keeps its place when renamed: the account is given it right
  // after the folder around it, in a second request, so seconds apart.
  bool isStarter(LibraryFolder f) {
    if (f.name == LibraryFolder.starterDatabaseName) return true;
    final around = createdAt[f.parentId];
    return around != null &&
        f.createdAt.difference(around).abs() < const Duration(seconds: 10);
  }

  final owned = folders.where(
    (f) =>
        f.isDatabase &&
        !f.isSubscribed &&
        !f.isLikedGames &&
        // The built-in ChessEver and Miniatures cards belong to nobody.
        f.userId.isNotEmpty,
  );
  // One starter per account, whatever else is called "My Database".
  return owned.length - (owned.any(isStarter) ? 1 : 0);
}

/// Maximum number of saved games a free user can keep across all databases.
/// Counted as total rows in `user_saved_analyses` for the user — not per folder.
const int kFreeSavedGamesLimit = 10;

/// A folder card's second line: what the folder holds, by name when it is
/// all databases ("1 database").
String folderContentsLabel(List<LibraryFolder> children) {
  if (children.isEmpty) return 'Empty folder';
  final noun = children.every((f) => f.isDatabase) ? 'database' : 'item';
  return '${children.length} $noun${children.length == 1 ? '' : 's'}';
}
