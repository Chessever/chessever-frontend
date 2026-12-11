import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// A card kind as an analytics value: `prepProfile` → `prep_profile`.
String spaceKindValue(SpaceShortcutKind kind) => kind.name.replaceAllMapped(
  RegExp('[A-Z]'),
  (m) => '_${m[0]!.toLowerCase()}',
);

/// `My Space Edited`, once per reader action: `add`, `remove`, `reorder`,
/// `resize`, `edit_mode_entered`.
void logMySpaceEdited(
  String action, {
  SpaceShortcutKind? kind,
  String? tileType,
  int? count,
}) {
  Telemetry.log(TelemetryEvents.mySpaceEdited, {
    'action': action,
    'tile_type': ?(kind == null ? tileType : spaceKindValue(kind)),
    'count': ?count,
  });
}
