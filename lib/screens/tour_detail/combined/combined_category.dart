import 'dart:async';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_category_ordering.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The synthetic "Combined" category of the tournament-detail picker.
///
/// An event with several categories (Group A-D, Open/Women, Masters/
/// Challengers) makes a viewer switch back and forth to follow all of them.
/// Combined is a client-side category that lists every real category's games
/// in one Games tab, and every category's own table in one Standings tab
/// (see `combined_standings.dart`). It never exists in the database: it
/// reuses each category's own games provider, so nothing is fetched twice. An
/// organizer's own Combined section is never merged in, so no board is listed
/// twice.
///
/// Free for everyone. The choice is remembered per event.

/// Label shown for the synthetic category in the picker and on the chip.
const String kCombinedCategoryLabel = 'Combined';

/// Analytics/paywall identifier for the feature.
const String kCombinedCategoryFeatureId = 'combined_category';

final RegExp _combinedLabel = RegExp(r'(^|[^a-z0-9])combined([^a-z0-9]|$)');

/// Whether a tour is an organizer-published "Combined" section, which repeats
/// the boards of the real sections beside it (Total Chess "Group Stage
/// Combined"). Same rule as the server's `tour_label_is_combined`.
bool isCombinedSectionLabel({String? name, String? slug}) =>
    _combinedLabel.hasMatch('${name ?? ''} ${slug ?? ''}'.toLowerCase());

/// The event's categories as the picker lists them: an organizer's own
/// Combined section (flagged as a mirror, or named "Combined") is hidden
/// wherever real categories sit beside it, so only the generated Combined
/// row offers the merged view. A feed with nothing else keeps its section.
List<TourModel> visibleEventCategories(List<TourModel> tours) {
  final real = [
    for (final model in tours)
      if (!model.tour.isMirror &&
          !isCombinedSectionLabel(name: model.tour.name, slug: model.tour.slug))
        model,
  ];
  return real.isEmpty ? tours : real;
}

final RegExp _labelSeparators = RegExp(r'^[\s|:\-–—]+');
final RegExp _endsWithSeparator = RegExp(r'[|:\-–—]\s*$');

/// How Combined names each category, the way chessever.com does: the tour's
/// title without the event's own name ("Group Stage | B", "Blitz
/// Tiebreak"), not just its last word. When every category shares a leading
/// part that ends in a separator ("Open | ", "Open | "), that part goes too.
List<String> combinedGroupLabels(List<String> names, {String? groupName}) {
  String label(String name) {
    final title = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty) return 'Section';
    final event = groupName?.trim() ?? '';
    if (event.isNotEmpty &&
        title.toLowerCase().startsWith(event.toLowerCase())) {
      final rest = title
          .substring(event.length)
          .replaceFirst(_labelSeparators, '');
      if (rest.isNotEmpty) return rest;
    }
    return title;
  }

  final labels = [for (final name in names) label(name)];
  if (labels.length < 2) return labels;
  var shared = labels.first;
  for (final other in labels.skip(1)) {
    var i = 0;
    while (i < shared.length && i < other.length && shared[i] == other[i]) {
      i++;
    }
    shared = shared.substring(0, i);
  }
  if (!_endsWithSeparator.hasMatch(shared)) return labels;
  final trimmed = [
    for (final value in labels) value.substring(shared.length).trim(),
  ];
  return trimmed.any((value) => value.isEmpty) ? labels : trimmed;
}

/// What the picker calls each category, by tour id.
///
/// The last part of the name is enough while every category has its own
/// ("Open", "Women"). World Rapid & Blitz has "Women" three times and
/// "Boards 1-30" twice, so when any two would read the same, every category
/// takes its whole title ("Rapid | Women", "Blitz | Stage 1 | Women").
Map<String, String> categoryPickerLabels(
  List<TourModel> categories, {
  String? groupName,
}) {
  final short = [
    for (final model in categories)
      tourCategoryLabel(model.tour.name, groupName: groupName),
  ];
  final distinct = {for (final label in short) label.toLowerCase()};
  final labels = distinct.length == short.length
      ? short
      : combinedGroupLabels([
          for (final model in categories) model.tour.name,
        ], groupName: groupName);
  return {
    for (final (index, model) in categories.indexed)
      model.tour.id: labels[index],
  };
}

/// One real category merged into Combined.
@immutable
class CombinedCategory {
  const CombinedCategory({
    required this.tourId,
    required this.label,
    required this.avgElo,
    required this.order,
    this.startsAt,
  });

  final String tourId;

  /// The category as the picker names it ("Group A").
  final String label;
  final int? avgElo;

  /// Position in the picker, used as the last ordering tie-break.
  final int order;

  /// When the category begins. Between two equally rated categories the one
  /// that starts later reads first.
  final DateTime? startsAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CombinedCategory &&
          other.tourId == tourId &&
          other.label == label &&
          other.avgElo == avgElo &&
          other.order == order &&
          other.startsAt == startsAt;

  @override
  int get hashCode => Object.hash(tourId, label, avgElo, order, startsAt);
}

/// The categories Combined merges for one event. Value-equal, so a metadata
/// refresh that changes nothing here does not rebuild the combined list.
@immutable
class CombinedCategories {
  const CombinedCategories(this.items);

  static const none = CombinedCategories(<CombinedCategory>[]);

  /// Picks the real categories out of [tours].
  ///
  /// An organizer's own Combined section is left out: it mirrors the others,
  /// so merging it would list every board twice. It is recognised by the
  /// database's mirror flag or by its name. With no real section beside it, a
  /// tour that merely has "combined" in its name is an ordinary category and
  /// stays. A mirror nobody flagged or named is still caught later, from its
  /// boards (see `findMirrorTourIds`).
  factory CombinedCategories.fromTours(
    List<TourModel> tours, {
    String? groupName,
  }) {
    final real = [
      for (final model in tours)
        if (!model.tour.isMirror &&
            !isCombinedSectionLabel(
              name: model.tour.name,
              slug: model.tour.slug,
            ))
          model,
    ];
    // A category the backend sends twice is merged once, or every one of
    // its boards would be listed twice.
    final seen = <String>{};
    final source = [
      for (final model in real.isEmpty ? tours : real)
        if (seen.add(model.tour.id)) model,
    ];
    final labels = combinedGroupLabels([
      for (final model in source) model.tour.name,
    ], groupName: groupName);
    return CombinedCategories(
      List<CombinedCategory>.unmodifiable([
        for (var i = 0; i < source.length; i++)
          CombinedCategory(
            tourId: source[i].tour.id,
            label: labels[i],
            avgElo: source[i].tour.avgElo,
            order: i,
            startsAt: source[i].tour.dates.isEmpty
                ? null
                : source[i].tour.dates.first,
          ),
      ]),
    );
  }

  final List<CombinedCategory> items;

  /// Combined only means something with at least two categories to merge.
  bool get canCombine => items.length >= 2;

  List<String> get tourIds => [for (final item in items) item.tourId];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CombinedCategories && listEquals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);
}

/// Which events the user opened in Combined.
@immutable
class CombinedCategoryPrefs {
  const CombinedCategoryPrefs({this.selected = const <String>{}});

  /// Events (group broadcast ids) opened in Combined.
  final Set<String> selected;

  bool isSelected(String groupId) => selected.contains(groupId);
}

class CombinedCategoryPrefsNotifier
    extends StateNotifier<CombinedCategoryPrefs> {
  CombinedCategoryPrefsNotifier(this._store)
    : super(const CombinedCategoryPrefs());

  static String selectedKey(String groupId) => 'combined_category_$groupId';

  final TourSelectionStore _store;
  final Map<String, Future<void>> _loads = <String, Future<void>>{};

  /// Whether [groupId] is shown in Combined. Call [ensureLoaded] first.
  bool isSelected(String groupId) => state.isSelected(groupId);

  // A choice made while the stored value is still being read wins over it.
  final Set<String> _selectionTouched = <String>{};

  /// Reads the stored choice for [groupId] once per app session.
  Future<void> ensureLoaded(String groupId) {
    if (groupId.isEmpty) return Future<void>.value();
    return _loads.putIfAbsent(groupId, () => _load(groupId));
  }

  Future<void> _load(String groupId) async {
    String? selected;
    try {
      selected = await _store.getString(selectedKey(groupId));
    } catch (_) {
      // Unreadable storage means "nothing saved": the event opens normally.
    }
    if (!mounted || selected != '1' || _selectionTouched.contains(groupId)) {
      return;
    }
    state = CombinedCategoryPrefs(selected: {...state.selected, groupId});
  }

  /// Opens (or leaves) Combined for [groupId], and remembers it.
  Future<void> setSelected(String groupId, bool selected) async {
    if (groupId.isEmpty) return;
    _selectionTouched.add(groupId);
    if (selected == state.isSelected(groupId)) return;
    state = CombinedCategoryPrefs(
      selected: selected
          ? {...state.selected, groupId}
          : ({...state.selected}..remove(groupId)),
    );
    try {
      if (selected) {
        await _store.setString(selectedKey(groupId), '1');
      } else {
        await _store.remove(selectedKey(groupId));
      }
    } catch (_) {
      // The session keeps the choice; only persistence was lost.
    }
  }
}

/// App-scoped, so the choice survives leaving and re-entering an event.
final combinedCategoryPrefsProvider =
    StateNotifierProvider<CombinedCategoryPrefsNotifier, CombinedCategoryPrefs>(
      (ref) =>
          CombinedCategoryPrefsNotifier(ref.watch(tourSelectionStoreProvider)),
    );

/// The open event's id, as Combined keys its stored answers.
final combinedCategoryGroupIdProvider = Provider<String?>((ref) {
  final groupId = ref.watch(
    selectedBroadcastModelProvider.select((b) => b?.id),
  );
  if (groupId == null || groupId.isEmpty || isVirtualGamebaseId(groupId)) {
    return null;
  }
  return groupId;
});

/// The real categories of the open event. `canCombine` decides whether the
/// picker offers Combined at all.
final combinedCategoriesProvider = Provider<CombinedCategories>((ref) {
  if (ref.watch(combinedCategoryGroupIdProvider) == null) {
    return CombinedCategories.none;
  }
  final groupName = ref.watch(
    selectedBroadcastModelProvider.select((b) => b?.name),
  );
  final tours = ref.watch(
    tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
  );
  if (tours == null || tours.length < 2) return CombinedCategories.none;
  return CombinedCategories.fromTours(tours, groupName: groupName);
});

/// Whether the viewer may use Combined. Combined is free for everyone, so
/// this is always true: no lock in the picker, no paywall. Kept as the one
/// switch should Combined become Premium again.
final combinedCategoryEntitledProvider = Provider<bool>((ref) => true);

/// True while the open event is shown in Combined: the user chose it and the
/// event still has categories to merge.
final combinedCategorySelectedProvider = Provider<bool>((ref) {
  final groupId = ref.watch(combinedCategoryGroupIdProvider);
  if (groupId == null) return false;
  if (!ref.watch(combinedCategoriesProvider).canCombine) return false;
  if (!ref.watch(combinedCategoryEntitledProvider)) return false;
  return ref.watch(
    combinedCategoryPrefsProvider.select((prefs) => prefs.isSelected(groupId)),
  );
});

/// Events a board is paging through in Combined without their screen being
/// open: a Total Chess game opened from For You, a pinned round, a link.
///
/// The event screen's own providers only describe the event that is open, so
/// the board cannot ask them which tours are categories of this one. Whoever
/// widens a board's list to Combined records the event here, and the board
/// reads it to name each category's rounds and to keep one stream playing
/// across them.
final combinedBoardEventsProvider = StateProvider<List<CombinedCategories>>(
  (ref) => const <CombinedCategories>[],
);

/// The recorded event [tourId] is a category of, if any.
CombinedCategories? combinedEventForTour(
  List<CombinedCategories> events,
  String tourId,
) {
  for (final event in events) {
    for (final item in event.items) {
      if (item.tourId == tourId) return event;
    }
  }
  return null;
}

/// Whether [tourId] is a category the Combined lists show other than the one
/// selected underneath.
///
/// Everything outside the Combined lists still describes the selected
/// category: its games provider, its standings. A surface opened from a
/// Combined game or standings row (a player's score card above all) must ask
/// for that row's own category instead, or it comes up empty for every
/// category but one.
final combinedOtherCategoryProvider = Provider.autoDispose.family<bool, String>(
  (ref, tourId) {
    if (tourId.isEmpty || !ref.watch(combinedCategorySelectedProvider)) {
      return false;
    }
    final selectedTourId = ref.watch(
      tourDetailScreenProvider.select(
        (state) => state.valueOrNull?.aboutTourModel.id,
      ),
    );
    return tourId != selectedTourId &&
        ref.watch(combinedCategoriesProvider).tourIds.contains(tourId);
  },
);

/// The tabs Combined changes: Games lists every category's boards, Standings
/// and Players every category's table. About and Bracket keep describing the
/// category selected underneath.
bool combinedAppliesToMode(TournamentDetailScreenMode mode) => switch (mode) {
  TournamentDetailScreenMode.games ||
  TournamentDetailScreenMode.standings ||
  TournamentDetailScreenMode.players => true,
  TournamentDetailScreenMode.about ||
  TournamentDetailScreenMode.bracket => false,
};

/// True while the tab on screen is one Combined is changing: the event is in
/// Combined and the tab is Games, Standings or Players. The category chip
/// reads "Combined" exactly then.
final combinedTabActiveProvider = Provider<bool>((ref) {
  return combinedAppliesToMode(ref.watch(selectedTourModeProvider)) &&
      ref.watch(combinedCategorySelectedProvider);
});

/// Tours whose games a Combined list is showing right now. Their games
/// providers poll at the combined cadence instead of the slow sibling one, so
/// a new round or result in any category appears promptly. Empty on the tabs
/// Combined leaves alone.
final combinedLiveTourIdsProvider = Provider<Set<String>>((ref) {
  if (!ref.watch(combinedTabActiveProvider)) return const <String>{};
  return ref.watch(combinedCategoriesProvider).tourIds.toSet();
});

/// Bumped whenever Combined is opened. The event screen answers by showing
/// the Games tab, unless the tab on screen is one Combined changes too
/// (Standings, Players): that one turns Combined where it is.
final combinedGamesTabRequestProvider = StateProvider<int>((ref) => 0);
