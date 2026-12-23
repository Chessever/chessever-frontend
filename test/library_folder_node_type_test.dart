import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/utils/library_utils.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _folderJson({String? nodeType}) {
  return {
    'id': 'folder-1',
    'user_id': 'user-1',
    'name': 'Study',
    'color': '#0FB4E5',
    'icon': 'folder',
    'order_index': 0,
    'created_at': '2026-05-30T00:00:00Z',
    'updated_at': '2026-05-30T00:00:00Z',
    'parent_id': null,
    if (nodeType != null) 'node_type': nodeType,
  };
}

void main() {
  test('LibraryFolder defaults legacy rows to database node type', () {
    final folder = LibraryFolder.fromSupabase(_folderJson());

    expect(folder.nodeType, LibraryFolder.nodeTypeDatabase);
    expect(folder.isDatabase, isTrue);
    expect(folder.isFolder, isFalse);
    expect(
      folder.toSupabaseInsert()['node_type'],
      LibraryFolder.nodeTypeDatabase,
    );
  });

  test('LibraryFolder preserves folder node type through map and copyWith', () {
    final folder = LibraryFolder.fromSupabase(
      _folderJson(nodeType: LibraryFolder.nodeTypeFolder),
    );

    expect(folder.nodeType, LibraryFolder.nodeTypeFolder);
    expect(folder.isFolder, isTrue);
    expect(folder.toSupabaseMap()['node_type'], LibraryFolder.nodeTypeFolder);

    final renamed = folder.copyWith(name: 'Openings');
    expect(renamed.nodeType, LibraryFolder.nodeTypeFolder);
    expect(renamed.isDatabase, isFalse);
  });

  test(
    'Likes and the starter database leave a free account its 3 databases',
    () {
      LibraryFolder row(
        String id,
        String name, {
        String type = 'database',
        String? parent,
        String at = '2026-01-01T00:00:00Z',
        bool likes = false,
      }) => LibraryFolder.fromSupabase({
        ..._folderJson(nodeType: type),
        'id': id,
        'name': name,
        'parent_id': parent,
        'created_at': at,
        'is_liked_games': likes,
      });
      LibraryFolder made(String id, {String name = 'Study', String? parent}) =>
          row(id, name, parent: parent, at: '2026-02-0${id}T00:00:00Z');

      final likes = row('likes', 'My Likes', likes: true);
      final folder = row('folder', 'My Database', type: 'folder');
      final starter = row('starter', 'My Subdatabase', parent: 'folder');
      final fresh = [likes, folder, starter];

      expect(ownedDatabaseCount(fresh), 0);
      expect(
        ownedDatabaseCount([
          ...fresh,
          made('1'),
          made('2', parent: 'folder'),
          made('3'),
        ]),
        kFreeBookCreationLimit,
      );
      // Renamed, the starter is still the starter.
      final renamed = row(
        'starter',
        'Games',
        parent: 'folder',
        at: '2026-01-01T00:00:01.4Z',
      );
      expect(ownedDatabaseCount([likes, folder, renamed, made('1')]), 1);
      // Builds since 36.9.8 named it "Database".
      final later = row(
        'starter',
        'Database',
        parent: 'folder',
        at: '2026-01-01T00:01:00Z',
      );
      expect(later.name, 'My Database');
      expect(ownedDatabaseCount([likes, folder, later, made('1')]), 1);
      // Its name is not a way around the limit.
      expect(
        ownedDatabaseCount([
          ...fresh,
          for (final id in ['1', '2', '3']) made(id, name: 'My Database'),
        ]),
        kFreeBookCreationLimit,
      );
    },
  );
}
