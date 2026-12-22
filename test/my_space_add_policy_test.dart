import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Uses the real add method, with only initial reads replaced. A rejected
/// add must return before touching SQLite, Supabase or an optimistic list.
class _ReadOnlyStore extends SpaceShortcutsNotifier {
  _ReadOnlyStore(this.initial);
  final List<SpaceShortcut> initial;

  @override
  Future<List<SpaceShortcut>> build() async => initial;
}

SpaceShortcut _draft(
  SpaceShortcutKind kind, {
  Map<String, dynamic> params = const {},
}) => SpaceShortcut.draft(
  kind: kind,
  targetId: 'target',
  title: kind.name,
  params: params,
);

void main() {
  test(
    'events, databases, prep profiles and smart events qualify while folders remain navigation-only',
    () {
      const permitted = {
        SpaceShortcutKind.event,
        SpaceShortcutKind.folder,
        SpaceShortcutKind.collection,
        SpaceShortcutKind.smartEvent,
        SpaceShortcutKind.prepProfile,
      };
      for (final kind in SpaceShortcutKind.values) {
        expect(
          _draft(kind).canAddToMySpace,
          permitted.contains(kind),
          reason: kind.name,
        );
      }
      for (final section in SpaceSection.values) {
        expect(
          section.supportsAddingToMySpace,
          {
            SpaceSection.events,
            SpaceSection.library,
            SpaceSection.smartEvents,
          }.contains(section),
          reason: section.name,
        );
      }
      expect(
        _draft(
          SpaceShortcutKind.folder,
          params: {'nodeType': 'folder'},
        ).canAddToMySpace,
        isFalse,
      );
      expect(
        _draft(
          SpaceShortcutKind.folder,
          params: {'nodeType': 'database'},
        ).canAddToMySpace,
        isTrue,
      );
    },
  );

  test(
    'real write boundary refuses every forbidden kind without changing legacy rows',
    () async {
      final legacy = _draft(SpaceShortcutKind.game).copyWith(id: 'legacy-game');
      final container = ProviderContainer(
        overrides: [
          spaceShortcutsProvider.overrideWith(() => _ReadOnlyStore([legacy])),
        ],
      );
      addTearDown(container.dispose);
      await container.read(spaceShortcutsProvider.future);
      final store = container.read(spaceShortcutsProvider.notifier);
      for (final kind in SpaceShortcutKind.values) {
        final draft = _draft(kind);
        if (draft.canAddToMySpace) continue;
        expect(await store.add(draft), isFalse, reason: kind.name);
        expect(container.read(spaceShortcutsProvider).requireValue, [legacy]);
      }
      expect(
        await store.add(
          _draft(SpaceShortcutKind.folder, params: {'nodeType': 'folder'}),
        ),
        isFalse,
      );
      expect(container.read(spaceShortcutsProvider).requireValue, [legacy]);
    },
  );

  test(
    'home and edit expose only allowed pins without changing legacy data',
    () async {
      final seed = [for (final kind in SpaceShortcutKind.values) _draft(kind)];
      final container = ProviderContainer(
        overrides: [
          spaceShortcutsProvider.overrideWith(() => _ReadOnlyStore(seed)),
        ],
      );
      addTearDown(container.dispose);
      await container.read(spaceShortcutsProvider.future);
      final groups = container.read(spaceCompactDatabaseGroupsProvider)!;
      expect(
        [for (final group in groups) ...group.items.map((pin) => pin.kind)],
        [
          SpaceShortcutKind.event,
          SpaceShortcutKind.folder,
          SpaceShortcutKind.smartEvent,
          SpaceShortcutKind.collection,
          SpaceShortcutKind.prepProfile,
        ],
      );
      expect(container.read(spaceShortcutsProvider).requireValue, seed);
      expect(
        seed.map((pin) => SpaceShortcut.fromJson(pin.toJson())!.kind),
        SpaceShortcutKind.values,
      );
    },
  );
}
