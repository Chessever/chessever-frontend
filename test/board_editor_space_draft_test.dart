import 'package:chessever2/screens/board_editor/board_editor_space_draft.dart';
import 'package:chessever2/screens/board_editor/board_editor_state.dart';
import 'package:chessever2/screens/my_space/defaults/space_defaults.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

/// The board editor's "Add to My Space": it saves the position keyed by its
/// FEN, the same shortcut the seeded defaults, the + picker and search save
/// for a line, named and lined by the catalogue when the position is in it;
/// and an editor opened on a position shows it from the first frame.
void main() {
  final index = buildEcoPositionIndex();

  String fenAfter(List<String> sans) {
    Position position = Chess.initial;
    for (final san in sans) {
      position = position.play(position.parseSan(san)!);
    }
    return position.fen;
  }

  /// What the editor's FEN reads once it is opened on [fen].
  String editorFen(String fen) => BoardEditorNotifier(fen).state.fullFen;

  group('boardEditorSpaceDraft', () {
    test('a catalogue position saves as that position, named by the line', () {
      final fen = fenAfter(['e4', 'e5']);
      final record = index[ecoPositionKey(fen)]!;
      final draft = boardEditorSpaceDraft(fen, index)!;
      expect(draft.kind, SpaceShortcutKind.position);
      expect(draft.targetId, fen);
      expect(draft.title, record.name);
      expect(draft.subtitle, 'C20 · Move 1');
      expect(draft.params['eco'], 'C20');
      expect(draft.params['moves'], ['e2e4', 'e7e5']);
    });

    test('every seeded opening reads as the same shortcut in the editor', () {
      for (final o in [...kSpaceDefaultOpenings, ...kSpacePopularOpenings]) {
        final seeded = spaceEliteOpeningDraft(o)!;
        final fen = editorFen(seeded.targetId);
        expect(
          boardEditorSpaceDraft(fen, index)!.key,
          seeded.key,
          reason: o.tileName,
        );
        expect(
          boardEditorSpaceDraft(fen, null)!.key,
          seeded.key,
          reason: o.tileName,
        );
      }
    });

    test('two positions under one ECO code stay two shortcuts', () {
      final a = boardEditorSpaceDraft(fenAfter(['e4', 'e5']), index)!;
      final b = boardEditorSpaceDraft(fenAfter(['e4', 'e5', 'Qh5']), index)!;
      expect(b.params['eco'], a.params['eco']);
      expect(a.key, isNot(b.key));
    });

    test('a transposed move order still finds the line', () {
      // 1.Nf3 d5 2.d4 and 1.d4 d5 2.Nf3 reach the same position.
      final a = boardEditorSpaceDraft(fenAfter(['Nf3', 'd5', 'd4']), index)!;
      final b = boardEditorSpaceDraft(fenAfter(['d4', 'd5', 'Nf3']), index)!;
      expect(a.title, b.title);
      expect(a.title, isNot('Custom position'));
      expect(a.params['moves'], b.params['moves']);
      expect(a.params['moves'], hasLength(3));
    });

    test('move counters do not change what the position is', () {
      final fen = fenAfter(['e4', 'e5']).split(' ');
      fen[4] = '7';
      fen[5] = '31';
      final draft = boardEditorSpaceDraft(fen.join(' '), index)!;
      expect(draft.params['eco'], 'C20');
      expect(draft.params['moves'], ['e2e4', 'e7e5']);
    });

    test('an en passant square nobody can use does not split a position', () {
      final fen = fenAfter(['e4']);
      final withEp = fen.replaceFirst(' - ', ' e3 ');
      expect(withEp, isNot(fen));
      expect(
        boardEditorSpaceDraft(withEp, index)!.key,
        boardEditorSpaceDraft(fen, index)!.key,
      );
    });

    test('a custom position saves as a position, keyed by its FEN', () {
      const fen = '8/8/4k3/8/3K4/8/5Q2/8 w - - 0 1';
      final draft = boardEditorSpaceDraft(fen, index)!;
      expect(draft.kind, SpaceShortcutKind.position);
      expect(draft.targetId, fen);
      expect(draft.title, 'Custom position');
    });

    test('while the catalogue is still loading the key is already final', () {
      final fen = fenAfter(['e4', 'e5']);
      final loading = boardEditorSpaceDraft(fen, null)!;
      expect(loading.kind, SpaceShortcutKind.position);
      expect(loading.key, boardEditorSpaceDraft(fen, index)!.key);
    });
  });

  // The app bar gained a 44pt My Space button beside Analyze; the title must
  // still read whole on the narrowest phone at a large text size.
}
