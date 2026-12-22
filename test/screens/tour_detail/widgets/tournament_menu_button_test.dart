import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/tournament_menu_button.dart';
import 'package:flutter/services.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_tabs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The Games-tab menu reads the event's pin store, which opens the local
  // database. Answer its platform calls with a failure at once, so the stores
  // fall back to empty inside the test clock instead of waiting on a plugin
  // that is not there.
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'unavailable'),
      );
    }
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  group('standingsShareTab', () {
    test('team event Players share links the Players tab', () {
      expect(
        standingsShareTab(
          mode: TournamentDetailScreenMode.players,
          isTeamEvent: true,
        ),
        'players',
      );
      // The app opens that tab from the link (the deep-link router reads it).
      expect(
        tournamentDetailModeFromTabQuery(
          standingsShareTab(
            mode: TournamentDetailScreenMode.players,
            isTeamEvent: true,
          ),
        ),
        TournamentDetailScreenMode.players,
      );
    });

    test('individual events keep ?tab=standings', () {
      expect(
        standingsShareTab(
          mode: TournamentDetailScreenMode.standings,
          isTeamEvent: false,
        ),
        'standings',
      );
      expect(
        standingsShareTab(
          mode: TournamentDetailScreenMode.standings,
          isTeamEvent: true,
        ),
        'standings',
      );
    });
  });

  group('standingsShareActionsFor', () {
    test('games tab never includes standings share actions', () {
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.games,
          isTeamEvent: false,
        ),
        isEmpty,
      );
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.games,
          isTeamEvent: true,
        ),
        isEmpty,
      );
    });

    test('about and bracket tabs never include standings share actions', () {
      for (final mode in [
        TournamentDetailScreenMode.about,
        TournamentDetailScreenMode.bracket,
      ]) {
        expect(
          standingsShareActionsFor(mode: mode, isTeamEvent: false),
          isEmpty,
        );
        expect(
          standingsShareActionsFor(mode: mode, isTeamEvent: true),
          isEmpty,
        );
      }
    });

    test('non-team standings tab shows Share standings only', () {
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.standings,
          isTeamEvent: false,
        ),
        [TournamentMenuAction.shareStandings],
      );
    });

    test('team standings tab shows Share team standings only', () {
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.standings,
          isTeamEvent: true,
        ),
        [TournamentMenuAction.shareTeamStandings],
      );
    });

    test('team players tab (individual table) shows Share standings only', () {
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.players,
          isTeamEvent: true,
        ),
        [TournamentMenuAction.shareStandings],
      );
    });

    test('players mode on non-team events shows nothing (tab not used)', () {
      expect(
        standingsShareActionsFor(
          mode: TournamentDetailScreenMode.players,
          isTeamEvent: false,
        ),
        isEmpty,
      );
    });
  });
}

const _storageChannels = [
  MethodChannel('com.tekartik.sqflite'),
  MethodChannel('plugins.flutter.io/path_provider'),
];
