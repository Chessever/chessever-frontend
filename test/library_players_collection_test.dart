import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/screens/library/library_screen.dart';
import 'package:chessever2/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/library/widgets/folder_card.dart';
import 'package:chessever2/screens/my_prep/library/prep_library.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _first = PrepProfile(
  id: 'first',
  kind: PrepKind.opponent,
  name: 'First Player',
  createdAtMs: 1,
);
const _second = PrepProfile(
  id: 'second',
  kind: PrepKind.opponent,
  name: 'Second Player',
  createdAtMs: 2,
);

class _Library extends Fake implements LibraryRepository {
  @override
  Future<void> ensureDefaultFolders() async {}
}

class _Profiles extends StateNotifier<AsyncValue<List<PrepProfile>>>
    implements PrepProfilesNotifier {
  _Profiles() : super(const AsyncData([_first]));

  void setProfiles(List<PrepProfile> profiles) => state = AsyncData(profiles);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LibraryFolder _folder(String name, {bool likes = false}) => LibraryFolder(
  id: name,
  userId: 'viewer',
  name: name,
  color: '#0FB4E5',
  icon: 'folder',
  orderIndex: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isLikedGames: likes,
  nodeType: likes
      ? LibraryFolder.nodeTypeDatabase
      : LibraryFolder.nodeTypeFolder,
);

Future<_Profiles> _pumpLibrary(
  WidgetTester tester, {
  List<PrepProfile> initialProfiles = const [_first],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final profiles = _Profiles()..setProfiles(initialProfiles);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(_Library()),
        libraryFoldersStreamProvider.overrideWith(
          (ref) => Stream.value([
            _folder('Liked Games', likes: true),
            _folder('My Folder'),
          ]),
        ),
        subscribedBooksProvider.overrideWith((ref) async => []),
        folderAnalysisCountProvider.overrideWith((ref, id) async => 0),
        twicDatabaseTotalGamesProvider.overrideWith((ref) async => 7100000),
        prepProfilesProvider.overrideWith((ref) => profiles),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const Scaffold(body: LibraryScreen(databasesOnly: true));
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return profiles;
}

Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(FolderCard)).first;

double _y(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('Library groups players without shifting personal folders', (
    tester,
  ) async {
    final profiles = await _pumpLibrary(tester);
    expect(find.text('Players'), findsOneWidget);
    expect(find.text('1 player'), findsOneWidget);
    expect(find.text(_first.name), findsNothing);
    expect(_y(tester, 'Likes'), lessThan(_y(tester, 'ChessEver')));
    expect(_y(tester, 'ChessEver'), lessThan(_y(tester, 'Players')));
    final folderY = _y(tester, 'My Folder');
    expect(_y(tester, 'Players'), lessThan(folderY));
    expect(
      find.descendant(
        of: _card('Players'),
        matching: find.byTooltip('Folder actions'),
      ),
      findsNothing,
    );

    profiles.setProfiles([_first, _second]);
    await tester.pumpAndSettle();
    expect(find.text('2 players'), findsOneWidget);
    expect(find.text(_second.name), findsNothing);
    expect(_y(tester, 'My Folder'), folderY);

    await tester.tap(find.text('Players'));
    await tester.pumpAndSettle();
    expect(find.text(_first.name), findsOneWidget);
    expect(find.text(_second.name), findsOneWidget);
    expect(find.text('My Folder'), findsNothing);
    final recent = _y(tester, _first.name) < _y(tester, _second.name)
        ? _second
        : _first;
    final other = recent == _first ? _second : _first;
    await tester.tap(find.text(recent.name));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PrepLibraryFolderScreen>(find.byType(PrepLibraryFolderScreen))
          .profileId,
      recent.id,
    );
    expect(find.text('Combined'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_y(tester, recent.name), lessThan(_y(tester, other.name)));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('My Folder'), findsOneWidget);
    expect(find.text(_first.name), findsNothing);
  });

  testWidgets('Library search still finds a player by name', (tester) async {
    await _pumpLibrary(tester);
    await tester.enterText(find.byType(TextField), 'first');
    await tester.pumpAndSettle();
    expect(find.text(_first.name), findsOneWidget);
    expect(find.text('My Folder'), findsNothing);
  });

  testWidgets(
    'Players appears for the first profile and hides after the last',
    (tester) async {
      final profiles = await _pumpLibrary(tester, initialProfiles: []);
      expect(find.text('Players'), findsNothing);
      expect(find.text('My Folder'), findsOneWidget);

      profiles.setProfiles([_first]);
      await tester.pumpAndSettle();
      expect(find.text('Players'), findsOneWidget);
      expect(find.text('1 player'), findsOneWidget);

      profiles.setProfiles([]);
      await tester.pumpAndSettle();
      expect(find.text('Players'), findsNothing);
      expect(find.text('My Folder'), findsOneWidget);
    },
  );
}
