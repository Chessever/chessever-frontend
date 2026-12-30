import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final selectedPlayerStandingSectionProvider = StateProvider.autoDispose
    .family<String?, String>((ref, tourId) => null);

OfficialPlayerSection? selectedOfficialPlayerSection(
  List<OfficialPlayerSection> sections,
  String? selectedId,
) {
  if (sections.isEmpty) return null;
  for (final section in sections) {
    if (section.id == selectedId) return section;
  }
  return sections.first;
}

final _sectionNameSeparatorsRegex = RegExp(r'[,\.\s]+');

String _normalizeSectionPlayerName(String name) =>
    name.toLowerCase().replaceAll(_sectionNameSeparatorsRegex, ' ').trim();

List<GamesTourModel> scopeOfficialSectionGames(
  OfficialPlayerSection section,
  List<GamesTourModel> games,
) {
  final fideIds = <int>{};
  final namesWithoutFideId = <String>{};
  final allNormalizedNames = <String>{};
  for (final player in section.players) {
    final normalized = _normalizeSectionPlayerName(player.name);
    allNormalizedNames.add(normalized);
    if (player.fideId != null) {
      fideIds.add(player.fideId!);
    } else {
      namesWithoutFideId.add(normalized);
    }
  }
  bool contains(PlayerCard card) {
    if (card.fideId != null) {
      if (fideIds.contains(card.fideId)) return true;
      // Only fall back to name match against section entries that lacked a
      // FIDE ID, matching the original pairwise semantics.
      return namesWithoutFideId.isNotEmpty &&
          namesWithoutFideId.contains(_normalizeSectionPlayerName(card.name));
    }
    return allNormalizedNames.contains(_normalizeSectionPlayerName(card.name));
  }

  return games
      .where((game) => contains(game.whitePlayer) && contains(game.blackPlayer))
      .toList();
}
