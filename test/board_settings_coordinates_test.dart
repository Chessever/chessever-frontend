import 'package:chessever2/repository/board_settings/models/board_settings_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BoardSettingsModel coordinates', () {
    test('fromSupabase falls back to showing coordinates for older rows', () {
      final model = BoardSettingsModel.fromSupabase({
        'id': 'settings-1',
        'user_id': 'user-1',
        'created_at': '2026-05-26T00:00:00.000Z',
        'updated_at': '2026-05-26T00:00:00.000Z',
      });

      expect(model.showCoordinates, isTrue);
    });

    test('serializes show_coordinates for Supabase upserts', () {
      final model = BoardSettingsModel.defaultSettings(
        'user-1',
      ).copyWith(showCoordinates: false);

      expect(model.toSupabaseUpsert('user-1')['show_coordinates'], isFalse);
    });
  });
}
