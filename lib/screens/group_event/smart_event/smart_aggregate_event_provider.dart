import 'dart:async';
import 'package:chessever2/utils/smart_event_mutation.dart';
import 'dart:convert';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart'
    show filterBroadcastsByPopupState, liveBroadcastIdsProvider;
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/eco_openings.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show RangeValues;
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum SmartEventSource { forYou, current }

bool isSmartFavoriteEvent(FavoriteEvent favorite) {
  return favorite.metadata['type'] == 'smart_event' ||
      favorite.eventId.startsWith('smart_event:');
}

@immutable
class SmartEventOpeningContext {
  SmartEventOpeningContext({
    required String hierarchyLabel,
    required List<String> movePath,
    required this.isAggregate,
  }) : hierarchyLabel = hierarchyLabel.trim(),
       movePath = List<String>.unmodifiable(
         movePath.map((move) => move.trim()).where((move) => move.isNotEmpty),
       );

  factory SmartEventOpeningContext.fromSelection(
    OpeningSearchSelection selection,
  ) {
    return SmartEventOpeningContext(
      hierarchyLabel: selection.hierarchyLabel,
      movePath: selection.movePath,
      isAggregate: selection.isAggregate,
    );
  }

  static SmartEventOpeningContext? fromMetadata(Object? raw) {
    if (raw is! Map) return null;
    final hierarchyLabel = raw['hierarchyLabel']?.toString().trim() ?? '';
    if (hierarchyLabel.isEmpty) return null;
    final rawMoves = raw['movePath'];
    final rawAggregate = raw['isAggregate'];
    return SmartEventOpeningContext(
      hierarchyLabel: hierarchyLabel,
      movePath: rawMoves is List
          ? rawMoves.map((move) => move.toString()).toList(growable: false)
          : const [],
      isAggregate: rawAggregate is bool ? rawAggregate : true,
    );
  }

  final String hierarchyLabel;
  final List<String> movePath;
  final bool isAggregate;

  Map<String, dynamic> toMetadata() => {
    'hierarchyLabel': hierarchyLabel,
    'movePath': movePath,
    'isAggregate': isAggregate,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmartEventOpeningContext &&
          other.hierarchyLabel == hierarchyLabel &&
          other.isAggregate == isAggregate &&
          listEquals(other.movePath, movePath);

  @override
  int get hashCode =>
      Object.hash(hierarchyLabel, isAggregate, Object.hashAll(movePath));
}

@immutable
class SmartEventOpeningExplanation {
  const SmartEventOpeningExplanation({
    required this.codeLabel,
    required this.title,
    required this.scope,
    this.moves,
  });

  final String codeLabel;
  final String title;
  final String scope;
  final String? moves;
}

String formatOpeningMovePath(List<String> moves) {
  final numberedMoves = <String>[];
  for (var index = 0; index < moves.length; index += 2) {
    final moveNumber = index ~/ 2 + 1;
    final blackMove = index + 1 < moves.length ? ' ${moves[index + 1]}' : '';
    numberedMoves.add('$moveNumber. ${moves[index]}$blackMove');
  }
  return numberedMoves.join(' ');
}

@immutable
class SmartEventRequest {
  SmartEventRequest({
    required this.source,
    required this.tierLabel,
    required this.titleSuffix,
    required this.minElo,
    required this.maxElo,
    required this.caption,
    required this.countSingular,
    required this.countPlural,
    required List<GroupEventCardModel> events,
    Set<String> formatsAndStates = const {},
    GameEcoFilter? eco,
    this.openingContext,
    this.savedAt,
  }) : events = List<GroupEventCardModel>.unmodifiable(events),
       eco = eco ?? GameEcoFilter.all,
       formatsAndStates = Set<String>.unmodifiable(
         formatsAndStates
             .map((value) => value.trim().toLowerCase())
             .where((value) => value.isNotEmpty),
       );

  /// Creates a global opening smart event directly from search.
  ///
  /// No source event IDs are required: the aggregate providers already apply
  /// ECO criteria to the shared game index and derive the event list from the
  /// matching games.
  factory SmartEventRequest.forOpening(
    GameEcoFilter eco, {
    SmartEventOpeningContext? openingContext,
  }) {
    assert(!eco.isAll, 'Opening smart events require an ECO code or family');
    final label = _smartEventEcoLabel(eco) ?? eco.code!;
    return SmartEventRequest(
      source: SmartEventSource.forYou,
      tierLabel: label,
      titleSuffix: '',
      minElo: kFilterMinElo.round(),
      maxElo: kFilterMaxElo.round(),
      caption: 'From your $label opening filter',
      countSingular: 'event',
      countPlural: 'events',
      events: const [],
      eco: eco,
      openingContext: openingContext,
    );
  }

  factory SmartEventRequest.forOpeningSelection(
    OpeningSearchSelection selection,
  ) {
    return SmartEventRequest.forOpening(
      selection.filter,
      openingContext: SmartEventOpeningContext.fromSelection(selection),
    );
  }

  final SmartEventSource source;
  final String tierLabel;
  final String titleSuffix;
  final int minElo;
  final int maxElo;
  final String caption;
  final String countSingular;
  final String countPlural;
  final List<GroupEventCardModel> events;

  /// The format/state criteria the smart event was generated from (subset of
  /// {live, completed, standard, rapid, blitz}). The in-event filter dialog
  /// seeds from these via [seedGameFilter] so they arrive pre-selected, and
  /// overrides flow back through [withGameFilterOverrides].
  final Set<String> formatsAndStates;
  final GameEcoFilter eco;
  final SmartEventOpeningContext? openingContext;
  final DateTime? savedAt;

  SmartEventOpeningExplanation? get openingExplanation {
    if (eco.isAll) return null;
    final family = EcoOpenings.getFamily(eco.code);
    final codeLabel = family?.rangeLabel ?? eco.displayText;
    final contextualTitle = openingContext?.hierarchyLabel.trim() ?? '';
    final title = openingLabel(
      contextualTitle.isNotEmpty
          ? contextualTitle
          : family?.name ?? eco.openingName ?? eco.displayText,
    );
    final moves = formatOpeningMovePath(
      openingContext?.movePath ?? const <String>[],
    );

    if (family != null) {
      return SmartEventOpeningExplanation(
        codeLabel: codeLabel,
        title: title,
        scope: 'All $codeLabel variations.',
        moves: moves.isNotEmpty ? moves : null,
      );
    }

    final namedLine = openingContext?.isAggregate == false;
    return SmartEventOpeningExplanation(
      codeLabel: codeLabel,
      title: title,
      scope: namedLine
          ? '$codeLabel games, including related variations.'
          : 'All $codeLabel variations.',
      moves: moves.isNotEmpty ? moves : null,
    );
  }

  static const _timeControlCriteria = {'standard', 'rapid', 'blitz'};
  static const _stateCriteria = {'live', 'completed'};

  /// The dialog-representable projection of the criteria this smart event
  /// was generated from. Seeds the in-event Games tab filter so the root
  /// filters arrive pre-selected (and counted by the filter-button badge)
  /// instead of hidden; the dialog and the tier dropdown then act as
  /// override surfaces on top. A live+completed pair cancels out to "all",
  /// and a multi-value time-control set falls back to "all" because the
  /// dialog's single-select can't represent it.
  GameFilter seedGameFilter() {
    final hasLive = formatsAndStates.contains('live');
    final hasCompleted = formatsAndStates.contains('completed');
    final live = hasLive == hasCompleted
        ? GameLiveFilter.all
        : (hasLive ? GameLiveFilter.live : GameLiveFilter.completed);

    final timeControls = formatsAndStates
        .where(_timeControlCriteria.contains)
        .toList();
    final timeControl = timeControls.length != 1
        ? GameTimeControlFilter.all
        : switch (timeControls.first) {
            'standard' => GameTimeControlFilter.classical,
            'rapid' => GameTimeControlFilter.rapid,
            'blitz' => GameTimeControlFilter.blitz,
            _ => GameTimeControlFilter.all,
          };

    return GameFilter(live: live, timeControl: timeControl, eco: eco);
  }

  /// The request re-keyed to the in-event dialog's overrides of its
  /// generating criteria. A dimension is replaced only when the dialog value
  /// diverges from [seedGameFilter]'s projection (an "all" selection clears
  /// it); untouched dimensions keep their original — possibly multi-value —
  /// criteria. Returns `this` unchanged when nothing diverges.
  SmartEventRequest withGameFilterOverrides(GameFilter filter) {
    final seed = seedGameFilter();
    final updated = <String>{...formatsAndStates};

    if (filter.live != seed.live) {
      updated.removeAll(_stateCriteria);
      switch (filter.live) {
        case GameLiveFilter.live:
          updated.add('live');
        case GameLiveFilter.completed:
          updated.add('completed');
        case GameLiveFilter.all:
          break;
      }
    }
    if (filter.timeControl != seed.timeControl) {
      updated.removeAll(_timeControlCriteria);
      switch (filter.timeControl) {
        case GameTimeControlFilter.classical:
          updated.add('standard');
        case GameTimeControlFilter.rapid:
          updated.add('rapid');
        case GameTimeControlFilter.blitz:
          updated.add('blitz');
        case GameTimeControlFilter.all:
          break;
      }
    }

    final updatedEco = filter.eco != seed.eco ? filter.eco : eco;
    if (setEquals(updated, formatsAndStates) && updatedEco == eco) return this;
    return _withCriteria(updated, updatedEco);
  }

  /// Rebuilds the request around a new criteria set, re-deriving the name
  /// and caption exactly like [SmartEventCardData.fromState] /
  /// [withTierSelection] so all three produce identical labels.
  SmartEventRequest _withCriteria(
    Set<String> newFormatsAndStates,
    GameEcoFilter newEco,
  ) {
    // The tier the floor reaches ("Super GM" for 2700), from the one table.
    final eloPart = hasEloRange ? smartTierAtOrBelow(minElo)?.name : null;

    final rawFormat = _labelForFormatsAndStates(newFormatsAndStates);
    final formatPart =
        rawFormat == null || (eloPart != null && rawFormat == 'Filtered')
        ? null
        : rawFormat;
    final ecoPart = _smartEventEcoLabel(newEco);
    final combined = [
      eloPart,
      formatPart,
      ecoPart,
    ].whereType<String>().join(' ').trim();

    final captionSegments = <String>[
      if (hasEloRange) '$minElo+',
      if (formatPart != null) formatPart,
      if (ecoPart != null) ecoPart,
    ];

    return SmartEventRequest(
      source: source,
      tierLabel: combined.isEmpty ? 'All' : combined,
      titleSuffix: newEco.isAll ? 'Games' : '',
      minElo: minElo,
      maxElo: maxElo,
      caption: captionSegments.isEmpty
          ? 'From your filters'
          : 'From your ${captionSegments.join(' ')} filter',
      countSingular: countSingular,
      countPlural: countPlural,
      events: events,
      formatsAndStates: newFormatsAndStates,
      eco: newEco,
      openingContext: newEco == eco ? openingContext : null,
      savedAt: savedAt,
    );
  }

  /// The same smart event re-keyed to a different level tier — what the
  /// in-event tier dropdown produces. Naming, caption and the Elo floor
  /// follow the new tier immediately; the included events, format criteria
  /// and labels otherwise stay.
  SmartEventRequest withTierSelection(String tier) {
    final floor = smartTierNamed(tier)?.floor;
    final newMinElo = floor ?? kFilterMinElo.round();
    final eloPart = floor == null ? null : tier;

    // Mirrors SmartEventCardData.fromState: single-value format labels stay,
    // multi-value "Filtered" is dropped next to a tier part.
    final rawFormat = _labelForFormatsAndStates(formatsAndStates);
    final formatPart =
        rawFormat == null || (eloPart != null && rawFormat == 'Filtered')
        ? null
        : rawFormat;
    final ecoPart = _smartEventEcoLabel(eco);
    final combined = [
      eloPart,
      formatPart,
      ecoPart,
    ].whereType<String>().join(' ').trim();

    final captionSegments = <String>[
      if (floor != null) '$newMinElo+',
      if (formatPart != null) formatPart,
      if (ecoPart != null) ecoPart,
    ];

    return SmartEventRequest(
      source: source,
      tierLabel: combined.isEmpty ? 'All' : combined,
      titleSuffix: titleSuffix,
      minElo: newMinElo,
      maxElo: maxElo,
      caption: captionSegments.isEmpty
          ? 'From your filters'
          : 'From your ${captionSegments.join(' ')} filter',
      countSingular: countSingular,
      countPlural: countPlural,
      events: events,
      formatsAndStates: formatsAndStates,
      eco: eco,
      openingContext: openingContext,
      savedAt: savedAt,
    );
  }

  List<String> get eventIds =>
      events.map((event) => event.id).toList(growable: false);

  List<String> get stableEventIds {
    final ids = eventIds.toList(growable: false)..sort();
    return ids;
  }

  bool get hasEloRange => minElo > kFilterMinElo || maxElo < kFilterMaxElo;

  /// The criteria this smart event is generated from, as a value object —
  /// the key everything self-refreshing hangs off (server resolution,
  /// saved-favorite identity, accent color). Deliberately excludes the
  /// resolved event set and the source tab: a smart event IS its criteria;
  /// the events matching them are recomputed from the server at view time.
  SmartEventCriteria get criteria => SmartEventCriteria(
    minElo: minElo,
    maxElo: maxElo,
    formatsAndStates: formatsAndStates,
    eco: eco,
  );

  /// Stable string form of [criteria].
  String get criteriaKey => criteria.key;

  String get scopeId => criteriaKey;

  /// The same request carrying a different (freshly resolved) event set.
  SmartEventRequest withEvents(List<GroupEventCardModel> newEvents) {
    return SmartEventRequest(
      source: source,
      tierLabel: tierLabel,
      titleSuffix: titleSuffix,
      minElo: minElo,
      maxElo: maxElo,
      caption: caption,
      countSingular: countSingular,
      countPlural: countPlural,
      events: newEvents,
      formatsAndStates: formatsAndStates,
      eco: eco,
      openingContext: openingContext,
      savedAt: savedAt,
    );
  }

  /// The same request remembering which opening line was picked, so the
  /// event can explain it. Criteria, name and caption are unchanged.
  SmartEventRequest withOpeningContext(SmartEventOpeningContext? context) {
    return SmartEventRequest(
      source: source,
      tierLabel: tierLabel,
      titleSuffix: titleSuffix,
      minElo: minElo,
      maxElo: maxElo,
      caption: caption,
      countSingular: countSingular,
      countPlural: countPlural,
      events: events,
      formatsAndStates: formatsAndStates,
      eco: eco,
      openingContext: context,
      savedAt: savedAt,
    );
  }

  /// The same request with the Elo range opened up to the full scale. The
  /// Games / Events tabs load through this so the tier dropdown can move
  /// BELOW the saved floor — the selected band travels in the query's
  /// [GameFilter] instead.
  SmartEventRequest withNeutralEloRange() {
    if (!hasEloRange) return this;
    return SmartEventRequest(
      source: source,
      tierLabel: tierLabel,
      titleSuffix: titleSuffix,
      minElo: kFilterMinElo.round(),
      maxElo: kFilterMaxElo.round(),
      caption: caption,
      countSingular: countSingular,
      countPlural: countPlural,
      events: events,
      formatsAndStates: formatsAndStates,
      eco: eco,
      openingContext: openingContext,
      savedAt: savedAt,
    );
  }

  /// Criteria-keyed saved identity (v2). v1 embedded the event-id snapshot,
  /// which froze a saved smart event to whatever was live at save time —
  /// v2 keys the row on the criteria alone so the same saved event resolves
  /// fresh members forever. Legacy v1 rows are matched by parsed criteria
  /// (see [smartEventSavedFavoriteProvider]) and re-keyed on explicit edit.
  String get favoriteEventId => 'smart_event:v2:$criteriaKey';

  String get displayName => '$tierLabel $titleSuffix'.trim();

  Map<String, dynamic> toFavoriteMetadata() {
    return {
      'type': 'smart_event',
      'source': source.name,
      'tierLabel': tierLabel,
      'titleSuffix': titleSuffix,
      'minElo': minElo,
      'maxElo': maxElo,
      'caption': caption,
      // Starring a smart event subscribes to its evening "new games" push and
      // unstarring is the opt-out: there is no separate switch.
      'notificationsEnabled': true,
      'countSingular': countSingular,
      'countPlural': countPlural,
      'formatsAndStates': (formatsAndStates.toList(growable: false)..sort()),
      if (!eco.isAll) 'ecoCode': eco.code,
      if (openingContext != null)
        'openingContext': openingContext!.toMetadata(),
      'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
      'events': encodeSmartEventsForMetadata(events),
    };
  }

  factory SmartEventRequest.fromFavoriteEvent(FavoriteEvent favorite) {
    final metadata = favorite.metadata;
    final sourceName = metadata['source']?.toString();
    final source = SmartEventSource.values.firstWhere(
      (value) => value.name == sourceName,
      orElse: () => SmartEventSource.forYou,
    );
    final eventRows = metadata['events'] is List
        ? metadata['events'] as List
        : const <dynamic>[];
    final events = eventRows
        .whereType<Map>()
        .map((row) => _eventFromMetadata(row.cast<String, dynamic>()))
        .whereType<GroupEventCardModel>()
        .toList(growable: false);

    return SmartEventRequest(
      source: source,
      tierLabel: _normalizedTierLabel(
        metadata['tierLabel'],
        favorite.eventName,
      ),
      titleSuffix: _normalizedTitleSuffix(metadata['titleSuffix']),
      minElo: _intFromMetadata(metadata['minElo']) ?? kFilterMinElo.round(),
      maxElo: _intFromMetadata(metadata['maxElo']) ?? kFilterMaxElo.round(),
      caption: _normalizedCaption(
        metadata['caption'],
        _intFromMetadata(metadata['minElo']) ?? kFilterMinElo.round(),
      ),
      countSingular: _normalizedCountLabel(
        metadata['countSingular'],
        singular: true,
      ),
      countPlural: _normalizedCountLabel(
        metadata['countPlural'],
        singular: false,
      ),
      events: events,
      formatsAndStates: _formatsAndStatesFromMetadata(
        metadata['formatsAndStates'],
        fallbackLabel: _normalizedTierLabel(
          metadata['tierLabel'],
          favorite.eventName,
        ),
      ),
      eco: _ecoFilterFromMetadata(metadata['ecoCode'] ?? metadata['eco']),
      openingContext: SmartEventOpeningContext.fromMetadata(
        metadata['openingContext'],
      ),
      savedAt: _dateFromMetadata(metadata['savedAt']) ?? favorite.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SmartEventRequest) return false;
    if (source != other.source ||
        tierLabel != other.tierLabel ||
        titleSuffix != other.titleSuffix ||
        minElo != other.minElo ||
        maxElo != other.maxElo ||
        caption != other.caption ||
        countSingular != other.countSingular ||
        countPlural != other.countPlural ||
        savedAt != other.savedAt ||
        eco != other.eco ||
        openingContext != other.openingContext ||
        !setEquals(formatsAndStates, other.formatsAndStates) ||
        events.length != other.events.length) {
      return false;
    }
    for (var i = 0; i < events.length; i++) {
      if (events[i] != other.events[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    source,
    tierLabel,
    titleSuffix,
    minElo,
    maxElo,
    caption,
    countSingular,
    countPlural,
    savedAt,
    eco,
    openingContext,
    Object.hashAllUnordered(formatsAndStates),
    Object.hashAll(events),
  );
}

@immutable
class SmartEventCardData {
  const SmartEventCardData({
    required this.request,
    required this.eventCount,
    required this.avgElo,
  });

  final SmartEventRequest request;
  final int eventCount;
  final int avgElo;

  static SmartEventCardData? fromState({
    required FilterPopupState filter,
    required List<GroupEventCardModel> events,
    required SmartEventSource source,
  }) {
    if (events.isEmpty) return null;
    if (filter.formatsAndStates.isEmpty &&
        !filter.hasEloFilter &&
        filter.eco.isAll) {
      return null;
    }

    final minElo = filter.minElo ?? kFilterMinElo.round();
    final maxElo = filter.maxElo ?? kFilterMaxElo.round();

    // ELO segment: the tier the floor reaches ("Super GM", "GM" ... "CM"),
    // from the one tier table. Null when no ELO filter.
    final eloPart = filter.hasEloFilter
        ? smartTierAtOrBelow(minElo)?.name
        : null;

    // Format / state segment: single-value labels stay as-is; multi-value
    // combinations fall back to "Filtered". When the user has both an ELO
    // tier AND a multi-value format set, prefer the cleaner tier-only label
    // (the format ambiguity reads worse than its absence).
    final rawFormat = _labelForNonEloFilters(filter);
    final formatPart =
        rawFormat == null || (eloPart != null && rawFormat == 'Filtered')
        ? null
        : rawFormat;
    final ecoPart = _smartEventEcoLabel(filter.eco);

    final combined = [
      eloPart,
      formatPart,
      ecoPart,
    ].whereType<String>().join(' ').trim();
    final tierLabel = combined.isEmpty ? 'All' : combined;

    final captionSegments = <String>[
      if (filter.hasEloFilter) '$minElo+',
      if (formatPart != null) formatPart,
      if (ecoPart != null) ecoPart,
    ];
    final caption = captionSegments.isEmpty
        ? 'From your filters'
        : 'From your ${captionSegments.join(' ')} filter';

    final elos = events.map((e) => e.maxAvgElo).where((e) => e > 0).toList();
    final avgElo = elos.isEmpty
        ? 0
        : (elos.reduce((a, b) => a + b) / elos.length).round();

    return SmartEventCardData(
      request: SmartEventRequest(
        source: source,
        tierLabel: tierLabel,
        titleSuffix: filter.eco.isAll ? 'Games' : '',
        minElo: minElo,
        maxElo: maxElo,
        caption: caption,
        countSingular: 'event',
        countPlural: 'events',
        events: events,
        formatsAndStates: filter.formatsAndStates,
        eco: filter.eco,
      ),
      eventCount: events.length,
      avgElo: avgElo,
    );
  }

  /// Returns a friendly label for the non-ELO portion of the filter, or null
  /// when no format/state filter is applied.
  /// Multi-value combinations collapse to "Filtered".
  static String? _labelForNonEloFilters(FilterPopupState filter) =>
      _labelForFormatsAndStates(filter.formatsAndStates);
}

/// The Smart Event a set of Events filters describes, named and captioned
/// by [SmartEventCardData.fromState], with no events attached (members
/// resolve from the criteria when it opens). Null when no
/// filter is set. Every path that turns filters into a Smart Event goes
/// through here, so none of them can drift.
SmartEventRequest? smartEventRequestFromFilterState(FilterPopupState filter) {
  // The card needs an event to exist; its criteria never read it.
  const placeholder = GroupEventCardModel(
    id: '',
    title: '',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.live,
    timeControl: '',
    endDate: null,
    startDate: null,
  );
  return SmartEventCardData.fromState(
    filter: filter,
    events: const [placeholder],
    source: SmartEventSource.forYou,
  )?.request.withEvents(const []);
}

/// Shared by card generation and tier re-keying so both produce identical
/// format/state name parts.
String? _labelForFormatsAndStates(Set<String> formatsAndStates) {
  final values = formatsAndStates
      .map((value) => value.trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toSet();
  if (values.isEmpty) return null;
  if (values.length == 1) {
    final only = values.first;
    if (only == 'live') return 'Live';
    if (only == 'completed') return 'Completed';
    if (only == 'standard') return 'Classical';
    if (only == 'rapid') return 'Rapid';
    if (only == 'blitz') return 'Blitz';
  }
  return 'Filtered';
}

String? _smartEventEcoLabel(GameEcoFilter eco) {
  if (eco.isAll) return null;
  return EcoOpenings.getFilterName(eco.code) ?? eco.code;
}

GameEcoFilter _ecoFilterFromMetadata(Object? raw) {
  final code = raw?.toString().trim() ?? '';
  return code.isEmpty ? GameEcoFilter.all : GameEcoFilter.forCode(code);
}

@immutable
class SmartEventGamesQuery {
  const SmartEventGamesQuery({
    required this.request,
    this.filter,
    this.searchQuery = '',
    this.repertoire,
  });

  final SmartEventRequest request;
  final GameFilter? filter;
  final String searchQuery;

  /// Set for a Repertoire feed: the games are the ones this matches, by
  /// position or ECO code, in place of the ECO part of [filter] and
  /// [request]. Part of the key by value, so an equal match built again
  /// reads the same feed.
  final RepertoireMatch? repertoire;

  String get normalizedSearchQuery => searchQuery.trim().toLowerCase();

  bool get hasActiveControls =>
      normalizedSearchQuery.isNotEmpty ||
      filter?.hasActiveFilters == true ||
      filter?.hasActiveSorts == true;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SmartEventGamesQuery &&
            other.request == request &&
            other.filter == filter &&
            other.normalizedSearchQuery == normalizedSearchQuery &&
            other.repertoire == repertoire;
  }

  @override
  int get hashCode =>
      Object.hash(request, filter, normalizedSearchQuery, repertoire);
}

/// The generating criteria of a smart event as a value object — the family
/// key for server-fresh member resolution.
@immutable
class SmartEventCriteria {
  SmartEventCriteria({
    required this.minElo,
    required this.maxElo,
    required Set<String> formatsAndStates,
    GameEcoFilter? eco,
  }) : eco = eco ?? GameEcoFilter.all,
       formatsAndStates = Set<String>.unmodifiable(
         formatsAndStates
             .map((value) => value.trim().toLowerCase())
             .where((value) => value.isNotEmpty),
       );

  final int minElo;
  final int maxElo;
  final Set<String> formatsAndStates;
  final GameEcoFilter eco;

  String get key {
    final criteria = formatsAndStates.toList(growable: false)..sort();
    final base = '$minElo-$maxElo:${criteria.join('|')}';
    // Preserve every pre-ECO identity byte-for-byte. Only opening smart
    // events add a suffix, so legacy favorites continue resolving unchanged.
    return eco.isAll ? base : '$base:eco=${eco.criteriaKey}';
  }

  /// Projects only event-level criteria onto the home tabs' filter state.
  /// Rating is deliberately left unfiltered here: smart-event rating tiers
  /// apply to each game's two-player average after candidate tournaments are
  /// resolved, not to a broadcast's `max_avg_elo`.
  FilterPopupState toPopupState() {
    return FilterPopupState(
      formatsAndStates: formatsAndStates,
      eloRange: const RangeValues(kFilterMinElo, kFilterMaxElo),
      eco: eco,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SmartEventCriteria &&
            other.minElo == minElo &&
            other.maxElo == maxElo &&
            other.eco == eco &&
            setEquals(other.formatsAndStates, formatsAndStates);
  }

  @override
  int get hashCode => Object.hash(
    minElo,
    maxElo,
    eco,
    Object.hashAllUnordered(formatsAndStates),
  );
}

/// What a smart-event games fetch counts as one of its games.
///
/// Shared by the day probe and the day fetch so they never disagree.
/// GM is "average player rating 2500 or higher" with **no** event-level
/// scoping — a floor on the event's own average (or a restriction to
/// currently-running broadcasts) silently drops qualifying games played
/// inside opens, which is what left older days showing a handful of boards.
@immutable
class SmartEventFetchScope {
  const SmartEventFetchScope({
    required this.liveOnly,
    required this.completedOnly,
    this.minGameAverageElo,
    this.maxGameAverageElo,
    this.eventTimeControls,
  });

  final bool liveOnly;
  final bool completedOnly;
  final int? minGameAverageElo;
  final int? maxGameAverageElo;
  final List<String>? eventTimeControls;
}

/// Scope of the smart collection [query] serves — same contract as desktop.
SmartEventFetchScope smartEventFetchScopeFor(SmartEventGamesQuery query) {
  final minElo = _effectiveMinAverageElo(query.request, query.filter);
  final maxElo = _effectiveMaxAverageElo(query.request, query.filter);
  final hasLowerBound = minElo > GameFilter.defaultMinRating;
  final hasUpperBound = maxElo < GameFilter.absoluteMaxRating;

  final formats = query.request.formatsAndStates;
  final filterLive = query.filter?.live ?? GameLiveFilter.all;
  final hasLive = formats.contains('live') || filterLive == GameLiveFilter.live;
  final hasCompleted =
      formats.contains('completed') || filterLive == GameLiveFilter.completed;
  final liveOnly = hasLive && !hasCompleted;
  final completedOnly = hasCompleted && !hasLive;

  final timeControlTokens = <String>{
    ...formats.where((token) => timeControlBucketFor(token) != null),
  };
  switch (query.filter?.timeControl) {
    case GameTimeControlFilter.classical:
      timeControlTokens
        ..removeWhere((token) => timeControlBucketFor(token) != null)
        ..add('standard');
    case GameTimeControlFilter.rapid:
      timeControlTokens
        ..removeWhere((token) => timeControlBucketFor(token) != null)
        ..add('rapid');
    case GameTimeControlFilter.blitz:
      timeControlTokens
        ..removeWhere((token) => timeControlBucketFor(token) != null)
        ..add('blitz');
    case GameTimeControlFilter.all:
    case null:
      break;
  }

  final eventTimeControls = postgrestTimeControlValues(timeControlTokens);

  return SmartEventFetchScope(
    liveOnly: liveOnly,
    completedOnly: completedOnly,
    minGameAverageElo: hasLowerBound ? minElo : null,
    maxGameAverageElo: hasUpperBound ? maxElo : null,
    eventTimeControls: eventTimeControls.isEmpty
        ? null
        : eventTimeControls.toSet().toList(growable: false),
  );
}

/// Whether a game of a smart event is being played now.
///
/// One of its events being live does not say so: an open's beginners play
/// while its masters rest, and "Game average 2200+" read LIVE over a list of
/// finished games. Asked the way the list itself asks for its live games, when
/// it is shown, when a round starts or ends, on return to the app, and every
/// minute while games are on.
final smartEventLiveProvider = FutureProvider.autoDispose
    .family<bool, SmartEventCriteria>((ref, criteria) async {
      ref.watch(liveRoundsIdProvider.select((r) => r.valueOrNull?.join(',')));
      final scope = smartEventFetchScopeFor(
        SmartEventGamesQuery(
          request: SmartEventRequest(
            source: SmartEventSource.forYou,
            tierLabel: '',
            titleSuffix: '',
            minElo: criteria.minElo,
            maxElo: criteria.maxElo,
            caption: '',
            countSingular: '',
            countPlural: '',
            events: const [],
            formatsAndStates: criteria.formatsAndStates,
            eco: criteria.eco,
          ),
        ),
      );
      if (scope.completedOnly) return false;
      // Paused with the app, as every poll is.
      if (ref.watch(appInForegroundProvider)) {
        final again = Timer(const Duration(minutes: 1), ref.invalidateSelf);
        ref.onDispose(again.cancel);
      }
      final day = await ref
          .read(gameRepositoryProvider)
          .getCurrentSmartEventDay(
            liveOnly: true,
            minGameAverageElo: scope.minGameAverageElo,
            maxGameAverageElo: scope.maxGameAverageElo,
            eventTimeControls: scope.eventTimeControls,
            extraFilter: GameFilter(eco: criteria.eco),
          );
      return day != null;
    });

/// SERVER-FRESH membership of a smart event: every broadcast in the server's
/// `group_broadcasts_current` view that matches the event-level criteria now.
/// Live/completed and format reuse [filterBroadcastsByPopupState]; rating is
/// intentionally deferred to each game's two-player average in the aggregate
/// pipeline so an event average can neither admit weak boards nor hide a
/// qualifying board.
///
/// Watches the strict live-id stream, so live/completed criteria (and the
/// live badges on resolved cards) re-evaluate whenever liveness changes —
/// this is what keeps a saved smart event refreshing itself while open.
final smartEventResolvedEventsProvider = FutureProvider.autoDispose
    .family<List<GroupEventCardModel>, SmartEventCriteria>((
      ref,
      criteria,
    ) async {
      List<String> liveIds;
      try {
        liveIds = await ref.watch(liveGroupBroadcastIdsProvider.future);
      } catch (_) {
        liveIds = ref.read(liveBroadcastIdsProvider);
      }

      final broadcasts = await ref
          .read(groupBroadcastRepositoryProvider)
          .getCurrentGroupBroadcasts();
      final matching = filterBroadcastsByPopupState(
        broadcasts,
        criteria.toPopupState(),
        liveIds: liveIds,
      );
      return matching
          .map(
            (broadcast) =>
                GroupEventCardModel.fromGroupBroadcast(broadcast, liveIds),
          )
          .toList(growable: false);
    });

/// Generated level games gathered from every currently-live broadcast
/// (optionally narrowed by the applied ELO tier) into one place, plus the
/// aggregate metadata the event view needs for its About header.
class SmartAggregateEvent {
  const SmartAggregateEvent({
    required this.games,
    required this.tournamentCount,
    required this.avgElo,
    required this.minElo,
    required this.tournamentNames,
    required this.dateStart,
    required this.dateEnd,
    required this.timeControls,
    required this.pinnedGameIds,
    required this.events,
    required this.gameEventNames,
    required this.gameEventIds,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.repertoireEcoOnly = false,
  });

  /// Ordered by day, then pinned games, then average rating.
  final List<GamesTourModel> games;
  final int tournamentCount;
  final int avgElo;
  final int? minElo;
  final List<String> tournamentNames;
  final DateTime? dateStart;
  final DateTime? dateEnd;
  final List<String> timeControls;
  final List<String> pinnedGameIds;
  final List<GroupEventCardModel> events;
  final Map<String, String> gameEventNames;
  final Map<String, String> gameEventIds;
  final bool hasMore;
  final bool isLoadingMore;

  /// Why the last read of an older day failed, null when it did not. The
  /// games already loaded stay, [hasMore] stays true, and
  /// [SmartAggregateEventNotifier.loadMore] asks for that day again.
  final Object? loadMoreError;

  /// A Repertoire feed answered by ECO code alone, because the server has no
  /// position RPCs: saved positions bring no games, and a named line brings
  /// every game of its ECO code. Always false for other feeds.
  final bool repertoireEcoOnly;

  int get liveGameCount => games.where(GameFilterHelper.isInPlay).length;

  static const empty = SmartAggregateEvent(
    games: <GamesTourModel>[],
    tournamentCount: 0,
    avgElo: 0,
    minElo: null,
    tournamentNames: <String>[],
    dateStart: null,
    dateEnd: null,
    timeControls: <String>[],
    pinnedGameIds: <String>[],
    events: <GroupEventCardModel>[],
    gameEventNames: <String, String>{},
    gameEventIds: <String, String>{},
  );

  SmartAggregateEvent copyWith({
    List<GamesTourModel>? games,
    int? tournamentCount,
    int? avgElo,
    int? minElo,
    List<String>? tournamentNames,
    DateTime? dateStart,
    DateTime? dateEnd,
    List<String>? timeControls,
    List<String>? pinnedGameIds,
    List<GroupEventCardModel>? events,
    Map<String, String>? gameEventNames,
    Map<String, String>? gameEventIds,
    bool? hasMore,
    bool? isLoadingMore,
    Object? loadMoreError = _keep,
    bool? repertoireEcoOnly,
  }) {
    return SmartAggregateEvent(
      games: games ?? this.games,
      tournamentCount: tournamentCount ?? this.tournamentCount,
      avgElo: avgElo ?? this.avgElo,
      minElo: minElo ?? this.minElo,
      tournamentNames: tournamentNames ?? this.tournamentNames,
      dateStart: dateStart ?? this.dateStart,
      dateEnd: dateEnd ?? this.dateEnd,
      timeControls: timeControls ?? this.timeControls,
      pinnedGameIds: pinnedGameIds ?? this.pinnedGameIds,
      events: events ?? this.events,
      gameEventNames: gameEventNames ?? this.gameEventNames,
      gameEventIds: gameEventIds ?? this.gameEventIds,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadMoreError: identical(loadMoreError, _keep)
          ? this.loadMoreError
          : loadMoreError,
      repertoireEcoOnly: repertoireEcoOnly ?? this.repertoireEcoOnly,
    );
  }

  /// [SmartAggregateEvent.copyWith] leaves [loadMoreError] as it is unless
  /// one is passed, null included.
  static const Object _keep = Object();
}

class SmartEventGameGroup {
  const SmartEventGameGroup({required this.event, required this.games});

  final GroupEventCardModel event;
  final List<GamesTourModel> games;
}

/// Groups the currently visible game slice beneath its source event.
///
/// Events are chronological (newest start datetime first). When two events
/// start at the same instant, the event's displayed average Elo is the
/// tie-breaker, descending. Games retain the chronological order supplied by
/// the aggregate query, so appending an older `game_day` page never reshuffles
/// games inside a group.
List<SmartEventGameGroup> groupSmartEventGames({
  required SmartAggregateEvent event,
  required Iterable<GamesTourModel> visibleGames,
}) {
  final gamesByEventId = <String, List<GamesTourModel>>{};
  for (final game in visibleGames) {
    final eventId = event.gameEventIds[game.gameId];
    if (eventId == null) continue;
    gamesByEventId.putIfAbsent(eventId, () => []).add(game);
  }

  final groups = <SmartEventGameGroup>[];
  for (final includedEvent in event.events) {
    final games = gamesByEventId[includedEvent.id];
    if (games == null || games.isEmpty) continue;
    groups.add(SmartEventGameGroup(event: includedEvent, games: games));
  }

  DateTime eventDate(SmartEventGameGroup group) {
    return group.event.startDate ??
        group.event.endDate ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  int eventAverageElo(SmartEventGameGroup group) {
    if (group.event.maxAvgElo > 0) return group.event.maxAvgElo;
    final ratings = group.games
        .map(smartGameAverageElo)
        .where((rating) => rating > 0)
        .toList(growable: false);
    if (ratings.isEmpty) return 0;
    return (ratings.reduce((a, b) => a + b) / ratings.length).round();
  }

  groups.sort((a, b) {
    final byDate = eventDate(b).compareTo(eventDate(a));
    if (byDate != 0) return byDate;
    final byElo = eventAverageElo(b).compareTo(eventAverageElo(a));
    if (byElo != 0) return byElo;
    final byTitle = a.event.title.compareTo(b.event.title);
    if (byTitle != 0) return byTitle;
    return a.event.id.compareTo(b.event.id);
  });
  return groups;
}

/// The smart event a four-hour "new games" push was sent for (push data
/// `type: smart_event_games`): the reader's own saved row when [favorites]
/// holds it, otherwise one rebuilt from the criteria the push carries, so a
/// smart event unstarred since the push still opens. Null when [data] names
/// no smart event.
SmartEventRequest? smartEventRequestFromPushData(
  Map<String, dynamic> data, {
  Iterable<FavoriteEvent> favorites = const [],
}) {
  final id = data['smart_event_id']?.toString().trim() ?? '';
  if (!id.startsWith('smart_event:')) return null;
  for (final favorite in favorites) {
    if (favorite.eventId == id) {
      return SmartEventRequest.fromFavoriteEvent(favorite);
    }
  }
  // FCM carries strings only: the formats arrive as "blitz,live" (or JSON
  // text), a missing value as "null". OneSignal keeps the JSON as sent.
  String text(Object? value) {
    final string = value?.toString().trim() ?? '';
    return string == 'null' ? '' : string;
  }

  List<Object?> list(Object? raw) {
    if (raw is List) return raw;
    final string = text(raw);
    if (!string.startsWith('[')) return string.split(',');
    try {
      final decoded = jsonDecode(string);
      return decoded is List ? decoded : const [];
    } on FormatException {
      return const [];
    }
  }

  final formats = [for (final value in list(data['formats'])) text(value)]
    ..removeWhere((value) => value.isEmpty);
  final ecoCode = text(data['eco_code']);
  final label = text(data['label']);
  final now = DateTime.now();
  return SmartEventRequest.fromFavoriteEvent(
    FavoriteEvent(
      id: id,
      userId: '',
      eventId: id,
      eventName: text(data['smart_event_name']),
      metadata: {
        'type': 'smart_event',
        'minElo': text(data['min_elo']),
        'maxElo': text(data['max_elo']),
        'formatsAndStates': formats,
        if (ecoCode.isNotEmpty) 'ecoCode': ecoCode,
        if (label.isNotEmpty) 'tierLabel': label,
      },
      createdAt: now,
      updatedAt: now,
    ),
  );
}

/// The saved favorite (if any) whose smart event matches [criteriaKey]
/// ([SmartEventRequest.criteriaKey]). Matching parses each smart favorite and
/// compares criteria — never row eventIds — so legacy v1 rows (whose ids
/// embed a frozen event-id snapshot) resolve exactly like v2 rows.
final smartEventSavedFavoriteProvider = Provider.family<FavoriteEvent?, String>(
  (ref, criteriaKey) {
    final favorites = ref.watch(favoriteEventsProvider).valueOrNull ?? const [];
    for (final favorite in favorites) {
      if (!isSmartFavoriteEvent(favorite)) continue;
      if (SmartEventRequest.fromFavoriteEvent(favorite).criteriaKey ==
          criteriaKey) {
        return favorite;
      }
    }
    return null;
  },
);

/// The `metadata.events` encoding shared by saving and snapshot refreshing.
List<Map<String, dynamic>> encodeSmartEventsForMetadata(
  List<GroupEventCardModel> events,
) {
  return events
      .map(
        (event) => <String, dynamic>{
          'id': event.id,
          'title': event.title,
          'dates': event.dates,
          'maxAvgElo': event.maxAvgElo,
          'timeUntilStart': event.timeUntilStart,
          'tourEventCategory': event.tourEventCategory.name,
          'timeControl': event.timeControl,
          'startDate': event.startDate?.toIso8601String(),
          'endDate': event.endDate?.toIso8601String(),
          'location': event.location,
          'searchTerms': event.searchTerms,
          'eventSource': event.eventSource.name,
        },
      )
      .toList(growable: false);
}

/// Rows currently being rewritten, keyed by row eventId — prevents duplicate
/// concurrent writes while a refresh is in flight (rebuilds re-enter here).
final _smartSnapshotRefreshInFlight = <String>{};

/// Sync a saved smart event's server row to its freshly resolved membership.
///
/// The favorites row (`user_favorite_events`) is the server-side home of a
/// saved smart event; its `metadata.events` snapshot exists only as an
/// offline / first-paint fallback. Whenever the resolver produces a
/// different member set, write it back so the row — and every other device
/// reading it — stays current. Reading never deletes/migrates subscriptions;
/// legacy rows are matched by criteria and re-keyed only on an explicit edit.
Future<void> refreshSavedSmartEventSnapshot({
  required WidgetRef ref,
  required FavoriteEvent favorite,
  required List<GroupEventCardModel> resolvedEvents,
}) async {
  final parsed = SmartEventRequest.fromFavoriteEvent(favorite);
  final fresh = parsed.withEvents(resolvedEvents);
  final sameEvents = listEquals(parsed.stableEventIds, fresh.stableEventIds);
  if (sameEvents) return;

  if (!_smartSnapshotRefreshInFlight.add(favorite.eventId)) return;
  final container = ProviderScope.containerOf(ref.context, listen: false);
  try {
    // Resolver callbacks may originate during build. Never mutate a provider
    // synchronously while the tree is building.
    await Future<void>.delayed(Duration.zero);
    if (container.read(smartEventMutationBusyProvider)) return;
    await withSmartEventMutation(container, () async {
      final notifier = ref.read(favoriteEventsProvider.notifier);
      // The resolution can finish after an explicit unstar or criteria edit.
      // Never recreate a subscription from that stale captured favorite.
      final current = ref.read(favoriteEventsProvider).valueOrNull ?? const [];
      if (!current.any(
        (row) =>
            row.eventId == favorite.eventId &&
            SmartEventRequest.fromFavoriteEvent(row).criteriaKey ==
                parsed.criteriaKey,
      )) {
        return;
      }

      await notifier.updateMetadata(favorite.eventId, {
        'events': encodeSmartEventsForMetadata(resolvedEvents),
      });
    });
  } catch (_) {
    // Best-effort background sync — the next resolution retries it.
  } finally {
    _smartSnapshotRefreshInFlight.remove(favorite.eventId);
  }
}

/// THE single data path for the smart event view.
///
/// Games are fetched the same way desktop GM / Live / Classical collections
/// are: globally by `game_day`, one whole day at a time, with no restriction
/// to currently-running broadcasts. First paint is the newest day; older days
/// append in the background and on scroll. Event cards for About / Events
/// are derived from the loaded games' broadcast metadata.
final smartAggregateEventRepositoryProvider = StateNotifierProvider.autoDispose
    .family<
      SmartAggregateEventNotifier,
      AsyncValue<SmartAggregateEvent>,
      SmartEventGamesQuery
    >((ref, query) {
      return SmartAggregateEventNotifier(ref, query);
    });

class SmartAggregateEventNotifier
    extends StateNotifier<AsyncValue<SmartAggregateEvent>> {
  SmartAggregateEventNotifier(this._ref, this._query)
    : super(const AsyncValue.loading()) {
    unawaited(_initialize());
  }

  final Ref _ref;
  final SmartEventGamesQuery _query;

  DateTime? _nextDay;
  bool _nextDayIsBoundary = false;
  bool _cursorReady = false;
  bool _isFetching = false;
  bool _didPrefetch = false;
  bool _isRefreshing = false;

  /// A Repertoire feed's refresh state ([refresh]). The UTC day the last
  /// successful read began on: a refresh reads every day from it through
  /// today.
  DateTime? _lastReadDay;

  /// The stamp ([RepertoireRowStamp.key]) of every loaded game as it was
  /// read, and of each row a refresh read that the feed's own filters left
  /// out: neither is read in full again until its stamp changes.
  final Map<String, String> _loadedStamps = {};
  final Map<String, String> _rejectedStamps = {};

  /// Games in play that the last read of their day did not return. One
  /// such read can be the server's index catching up; the next one decides.
  final Set<String> _missedOnce = {};

  int _largestDayRows = 0;

  /// Rows of the largest day the feed last read, before its own filters:
  /// what its refresh interval follows ([RepertoireFeedRefresher]).
  int get largestDayRows => _largestDayRows;

  /// Days to pull in after first paint so Yesterday / older headers appear
  /// without waiting on a scroll. First paint itself is still one day.
  static const int _prefetchOlderDays = 6;

  /// Every loaded state is written here. A Repertoire feed says whether the
  /// server answered it by ECO code alone; every other feed is written as is.
  void _show(SmartAggregateEvent event) {
    state = AsyncValue.data(
      _query.repertoire == null
          ? event
          : event.copyWith(
              repertoireEcoOnly: GameRepository.repertoireRpcsMissing,
            ),
    );
  }

  Future<void> _initialize() async {
    final started = DateTime.now();
    await _fetchNextNonEmptyDay(append: false);
    if (!mounted) return;
    if (state.hasValue && !state.hasError) {
      _lastReadDay = smartEventUtcDay(started);
    }
    if (_didPrefetch) return;
    _didPrefetch = true;
    unawaited(_prefetch());
  }

  Future<void> _prefetch() async {
    for (var i = 0; i < _prefetchOlderDays; i++) {
      if (!mounted) return;
      final current = state.valueOrNull;
      if (current == null || !current.hasMore) return;
      // A Repertoire feed shows a failed older day with its retry: the
      // background does not ask again behind it.
      if (_query.repertoire != null && current.loadMoreError != null) return;
      await _fetchNextNonEmptyDay(append: true);
    }
  }

  /// Loads the next older day. After a read that failed
  /// ([SmartAggregateEvent.loadMoreError]) this asks for the same day again.
  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || current.isLoadingMore || !current.hasMore) return;
    await _fetchNextNonEmptyDay(append: true);
  }

  /// Keeps a Repertoire feed current without reloading it: reads every day
  /// from the last read through today ([smartEventRefreshDays]) and merges
  /// them into the loaded games by id ([mergeRefreshedSmartEventDays]).
  ///
  /// Each day is read light first ([GameRepository.getRepertoireDayStamps]),
  /// then in full only for the games that are new or changed
  /// ([GameRepository.getRepertoireGamesByIds]). A new game takes its place,
  /// a changed one is replaced, and one its day no longer returns leaves,
  /// unless it is in play and this is the first read to miss it: the
  /// server's index can lag a game's move by seconds. Games that did not
  /// change keep their instances and their order, the paging cursor does
  /// not move, and the state never passes through loading. With nothing
  /// changed, no state is written at all.
  ///
  /// Asks for a reload ([SmartEventRefresh.reload]) when the last read is
  /// more than [smartEventRefreshDayCap] days back, or when the server
  /// moved between the position RPCs and the ECO-only read since the feed
  /// loaded. A feed whose first load failed loads again instead. A refresh
  /// that fails changes nothing and says so ([SmartEventRefresh.failed]).
  Future<SmartEventRefresh> refresh({DateTime? now}) async {
    final match = _query.repertoire;
    if (!mounted || _isRefreshing || match == null) {
      return SmartEventRefresh.none;
    }
    if (state.hasError) {
      if (_isFetching) return SmartEventRefresh.none;
      _nextDay = null;
      _nextDayIsBoundary = false;
      _cursorReady = false;
      _didPrefetch = false;
      await _initialize();
      return SmartEventRefresh.none;
    }
    final loaded = state.valueOrNull;
    // The first load is still on its way: it reads these days itself.
    if (loaded == null) return SmartEventRefresh.none;

    final clock = now ?? DateTime.now();
    final days = smartEventRefreshDays(
      loaded.games,
      now: clock,
      lastReadDay: _lastReadDay,
    );
    if (days == null) return const SmartEventRefresh(reload: true);

    _isRefreshing = true;
    try {
      final repository = _ref.read(gameRepositoryProvider);
      final scope = smartEventFetchScopeFor(_query);
      final extraFilter = _residualSmartEventFilter(
        _query.filter,
        requestEco: _query.request.eco,
      );
      final search = _query.normalizedSearchQuery.isEmpty
          ? null
          : _query.normalizedSearchQuery;

      final stamps = <DateTime, List<RepertoireRowStamp>>{};
      final seenOn = <String, DateTime>{};
      var largest = 0;
      for (final day in days) {
        final rows = await repository.getRepertoireDayStamps(
          day: day,
          repertoire: match,
          liveOnly: scope.liveOnly,
          completedOnly: scope.completedOnly,
          minGameAverageElo: scope.minGameAverageElo,
          eventTimeControls: scope.eventTimeControls,
          searchQuery: search,
          extraFilter: extraFilter,
        );
        if (!mounted) return SmartEventRefresh.none;
        stamps[day] = rows;
        if (rows.length > largest) largest = rows.length;
        for (final row in rows) {
          seenOn.putIfAbsent(row.id, () => day);
        }
      }
      // Loaded from the other read: its rows mean something else now.
      if (loaded.repertoireEcoOnly != GameRepository.repertoireRpcsMissing) {
        return const SmartEventRefresh(reload: true);
      }

      final loadedById = {for (final game in loaded.games) game.gameId: game};
      final liveIds = _ref.read(liveBroadcastIdsProvider);
      final refreshed = <DateTime, SmartAggregateEvent>{};
      for (final day in days) {
        final rows = stamps[day]!;
        final keep = <String, GamesTourModel>{};
        final wanted = <String, String>{};
        for (final row in rows) {
          final key = row.key;
          final held = loadedById[row.id];
          if (held != null &&
              _loadedStamps[row.id] == key &&
              _smartGameDay(held) == day) {
            keep[row.id] = held;
          } else if (held != null || _rejectedStamps[row.id] != key) {
            wanted[row.id] = key;
          }
        }

        final read = wanted.isEmpty
            ? RepertoireGamesById.none
            : await repository.getRepertoireGamesByIds(
                day: day,
                ids: wanted.keys,
                liveOnly: scope.liveOnly,
                completedOnly: scope.completedOnly,
                minGameAverageElo: scope.minGameAverageElo,
                maxGameAverageElo: scope.maxGameAverageElo,
                eventTimeControls: scope.eventTimeControls,
                searchQuery: search,
                extraFilter: extraFilter,
              );
        if (!mounted) return SmartEventRefresh.none;

        final built = read.games.isEmpty
            ? SmartAggregateEvent.empty
            : _buildAggregateEventFromGameRows(
                request: _query.request,
                games: read.games,
                liveIds: liveIds,
                minAverageElo:
                    scope.minGameAverageElo ?? GameFilter.defaultMinRating,
                maxAverageElo:
                    scope.maxGameAverageElo ?? GameFilter.absoluteMaxRating,
              );
        final builtIds = {for (final game in built.games) game.gameId};
        final rejected = {
          ...read.rejected,
          for (final game in read.games)
            if (!builtIds.contains(game.id)) game.id,
        };
        // Every id asked for and not listed is not asked for again until its
        // stamp changes: one the feed's filters left out, and one the read
        // by id did not find (it left the day or the match between the two
        // reads). A loaded game in play among them still has its one miss
        // below, and is read again because it is loaded.
        wanted.forEach((id, key) {
          if (builtIds.contains(id)) {
            _rejectedStamps.remove(id);
          } else {
            _rejectedStamps[id] = key;
          }
        });
        for (final game in read.games) {
          if (builtIds.contains(game.id)) {
            _loadedStamps[game.id] = RepertoireRowStamp.ofGame(game).key;
          }
        }

        // The loaded games of this day that are not listed again.
        for (final held in loaded.games) {
          final id = held.gameId;
          if (_smartGameDay(held) != day) continue;
          if (keep.containsKey(id) || builtIds.contains(id)) {
            _missedOnce.remove(id);
            continue;
          }
          final elsewhere = seenOn[id] != null && seenOn[id] != day;
          if (!rejected.contains(id) &&
              !elsewhere &&
              GameFilterHelper.isInPlay(held, now: clock) &&
              _missedOnce.add(id)) {
            keep[id] = held;
            continue;
          }
          _missedOnce.remove(id);
        }

        refreshed[day] = _withLoadedGames(built, keep.values, from: loaded);
      }

      // An older day may have been appended meanwhile: merge into what is
      // loaded now, not into what was loaded when the reads began.
      final current = state.valueOrNull;
      if (current == null) return SmartEventRefresh.none;
      final merged = mergeRefreshedSmartEventDays(current, refreshed);
      if (merged != null) _show(merged);
      final listed = {
        for (final game in (merged ?? current).games) game.gameId,
      };
      _loadedStamps.removeWhere((id, _) => !listed.contains(id));
      _rejectedStamps.removeWhere((id, _) => !seenOn.containsKey(id));
      _missedOnce.retainWhere(listed.contains);
      _lastReadDay = smartEventUtcDay(clock);
      _largestDayRows = largest;
      return SmartEventRefresh(days: refreshed, largestDayRows: largest);
    } catch (_) {
      // The list on screen is still true to its last read. Never replace it
      // with an error or an empty state because a background read failed.
      return const SmartEventRefresh(failed: true);
    } finally {
      _isRefreshing = false;
    }
  }

  /// A Repertoire feed's Live section takes the games in play from what its
  /// list just read ([refresh]) for the days it read: the same refresh,
  /// with no read of its own. A state still loading is left to its load.
  void absorbLive(SmartEventRefresh pass, {DateTime? now}) {
    if (!mounted || pass.days.isEmpty) return;
    final current = state.valueOrNull;
    if (current == null || state.hasError) return;
    final clock = now ?? DateTime.now();
    final inPlay = {
      for (final entry in pass.days.entries)
        entry.key: _onlyInPlay(entry.value, clock),
    };
    final merged = mergeRefreshedSmartEventDays(current, inPlay);
    if (merged != null) _show(merged);
  }

  Future<void> _fetchNextNonEmptyDay({required bool append}) async {
    if (_isFetching) return;
    _isFetching = true;
    if (append) {
      final current = state.valueOrNull;
      if (current != null) {
        state = AsyncValue.data(
          current.copyWith(isLoadingMore: true, loadMoreError: null),
        );
      }
    }

    try {
      final repository = _ref.read(gameRepositoryProvider);
      final scope = smartEventFetchScopeFor(_query);
      final extraFilter = _residualSmartEventFilter(
        _query.filter,
        requestEco: _query.request.eco,
      );
      final search = _query.normalizedSearchQuery.isEmpty
          ? null
          : _query.normalizedSearchQuery;

      var targetDay = _cursorReady && !_nextDayIsBoundary
          ? _nextDay
          : await repository.getCurrentSmartEventDay(
              liveOnly: scope.liveOnly,
              completedOnly: scope.completedOnly,
              minGameAverageElo: scope.minGameAverageElo,
              maxGameAverageElo: scope.maxGameAverageElo,
              eventTimeControls: scope.eventTimeControls,
              before: _cursorReady ? _nextDay : null,
              searchQuery: search,
              extraFilter: extraFilter,
              repertoire: _query.repertoire,
            );
      if (!mounted) return;
      _cursorReady = true;

      if (targetDay == null) {
        _nextDay = null;
        if (!append) {
          _show(SmartAggregateEvent.empty);
        } else {
          final current = state.valueOrNull;
          if (current != null) {
            _show(current.copyWith(hasMore: false, isLoadingMore: false));
          }
        }
        return;
      }

      while (targetDay != null) {
        final page = await repository.getCurrentSmartEventGamesOnDay(
          day: targetDay,
          liveOnly: scope.liveOnly,
          completedOnly: scope.completedOnly,
          minGameAverageElo: scope.minGameAverageElo,
          maxGameAverageElo: scope.maxGameAverageElo,
          eventTimeControls: scope.eventTimeControls,
          searchQuery: search,
          extraFilter: extraFilter,
          deferNextDayLookup: true,
          repertoire: _query.repertoire,
        );
        if (!mounted) return;
        _nextDay = page.nextDay;
        _nextDayIsBoundary = page.nextDayIsBoundary;
        if (_query.repertoire != null) {
          for (final game in page.games) {
            _loadedStamps[game.id] = RepertoireRowStamp.ofGame(game).key;
          }
          if (!append && page.games.length > _largestDayRows) {
            _largestDayRows = page.games.length;
          }
        }

        if (page.games.isNotEmpty) {
          final liveIds = _ref.read(liveBroadcastIdsProvider);
          final dayEvent = _buildAggregateEventFromGameRows(
            request: _query.request,
            games: page.games,
            liveIds: liveIds,
            minAverageElo:
                scope.minGameAverageElo ?? GameFilter.defaultMinRating,
            maxAverageElo:
                scope.maxGameAverageElo ?? GameFilter.absoluteMaxRating,
          );
          final merged = append
              ? _mergeOlderDay(
                  state.valueOrNull ?? SmartAggregateEvent.empty,
                  dayEvent,
                )
              : dayEvent;
          if (!mounted) return;
          _show(merged.copyWith(hasMore: page.hasMore, isLoadingMore: false));
          return;
        }

        if (page.nextDay == null) {
          if (!append) {
            _show(SmartAggregateEvent.empty);
          } else {
            final current = state.valueOrNull;
            if (current != null) {
              _show(current.copyWith(hasMore: false, isLoadingMore: false));
            }
          }
          return;
        }
        targetDay = !page.nextDayIsBoundary
            ? page.nextDay
            : await repository.getCurrentSmartEventDay(
                liveOnly: scope.liveOnly,
                completedOnly: scope.completedOnly,
                minGameAverageElo: scope.minGameAverageElo,
                maxGameAverageElo: scope.maxGameAverageElo,
                eventTimeControls: scope.eventTimeControls,
                before: page.nextDay,
                searchQuery: search,
                extraFilter: extraFilter,
                repertoire: _query.repertoire,
              );
        if (!mounted) return;
      }

      final current = state.valueOrNull;
      _nextDay = null;
      if (!append) {
        _show(SmartAggregateEvent.empty);
      } else if (current != null) {
        _show(current.copyWith(hasMore: false, isLoadingMore: false));
      }
    } catch (error, stackTrace) {
      if (!mounted) return;
      if (!append) {
        state = AsyncValue.error(error, stackTrace);
      } else {
        // The loaded games stay and the day can be asked for again: the
        // failure is kept as state, never shown as the end of the list.
        final current = state.valueOrNull;
        if (current != null) {
          _show(current.copyWith(isLoadingMore: false, loadMoreError: error));
        }
      }
    } finally {
      _isFetching = false;
    }
  }
}

/// Filters that are not already expressed as day-query scope (live / time
/// control / rating floor). Passing those through again would either double
/// apply or take the slow inner-join-on-broadcasts path.
GameFilter? _residualSmartEventFilter(
  GameFilter? filter, {
  required GameEcoFilter requestEco,
}) {
  if (filter == null && requestEco.isAll) return null;
  final base = filter ?? GameFilter();
  final residual = base.copyWith(
    live: GameLiveFilter.all,
    timeControl: GameTimeControlFilter.all,
    minRating: GameFilter.defaultMinRating,
    maxRating: GameFilter.absoluteMaxRating,
    // ECO is generating criteria, not merely a Games-tab view control.
    // Carry it even in consumers such as Events that intentionally omit
    // the rest of the local filter object.
    eco: base.eco.isAll ? requestEco : base.eco,
  );
  return residual.hasActiveFilters ? residual : null;
}

@visibleForTesting
GameFilter? smartEventResidualFilterForTest(
  GameFilter? filter, {
  GameEcoFilter requestEco = GameEcoFilter.all,
}) => _residualSmartEventFilter(filter, requestEco: requestEco);

/// The most days one refresh reads, today included. A feed last read
/// longer ago than that loads again from the top instead.
const int smartEventRefreshDayCap = 7;

/// The UTC calendar day of [time], as the feed keys its days
/// (`DateTime(year, month, day)`).
DateTime smartEventUtcDay(DateTime time) {
  final utc = time.toUtc();
  return DateTime(utc.year, utc.month, utc.day);
}

/// The game days a refresh reads again, newest first: every UTC day from
/// [lastReadDay], the day the feed was last read on, through today, and
/// the day of each [loaded] game still in play ([GameFilterHelper.isInPlay],
/// which lets a game go once it has not moved for a while).
///
/// Null when that would be more than [smartEventRefreshDayCap] days: the
/// feed is read again from the top.
@visibleForTesting
List<DateTime>? smartEventRefreshDays(
  Iterable<GamesTourModel> loaded, {
  required DateTime now,
  DateTime? lastReadDay,
}) {
  final today = smartEventUtcDay(now);
  final last = lastReadDay == null
      ? today
      : DateTime(lastReadDay.year, lastReadDay.month, lastReadDay.day);
  // Calendar days apart, counted in UTC so a daylight-saving change never
  // makes a day 23 or 25 hours long.
  final span = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(last.year, last.month, last.day)).inDays;
  if (span >= smartEventRefreshDayCap) return null;
  final days = <DateTime>{
    for (var back = 0; back <= (span < 0 ? 0 : span); back++)
      DateTime(today.year, today.month, today.day - back),
  };
  for (final game in loaded) {
    if (!GameFilterHelper.isInPlay(game, now: now)) continue;
    final day = _smartGameDay(game);
    if (!day.isAfter(today)) days.add(day);
  }
  return days.toList(growable: false)..sort((a, b) => b.compareTo(a));
}

/// What one Repertoire refresh did ([SmartAggregateEventNotifier.refresh]).
@immutable
class SmartEventRefresh {
  const SmartEventRefresh({
    this.days = const {},
    this.largestDayRows = 0,
    this.reload = false,
    this.failed = false,
  });

  /// Nothing was read: the feed was loading, already refreshing, or gone.
  static const none = SmartEventRefresh();

  /// Every day the refresh read, as it reads now. The feed's Live section
  /// takes its games in play from here
  /// ([SmartAggregateEventNotifier.absorbLive]).
  final Map<DateTime, SmartAggregateEvent> days;

  /// Rows of the largest day read, before the feed's own filters.
  final int largestDayRows;

  /// The feed has to load again from the top, as a pull to refresh does:
  /// it was last read more than [smartEventRefreshDayCap] days ago, or the
  /// server moved between the position RPCs and the ECO-only read since.
  final bool reload;

  /// A read failed. The feed shows what it showed; the next refresh asks
  /// again.
  final bool failed;
}

/// [day] as read again, with [kept], loaded games the refresh keeps as they
/// are, listed beside its games under their loaded events.
SmartAggregateEvent _withLoadedGames(
  SmartAggregateEvent day,
  Iterable<GamesTourModel> kept, {
  required SmartAggregateEvent from,
}) {
  final keptGames = kept.toList(growable: false);
  if (keptGames.isEmpty) return day;
  final gameEventIds = {...day.gameEventIds};
  final gameEventNames = {...day.gameEventNames};
  for (final game in keptGames) {
    final id = game.gameId;
    if (from.gameEventIds[id] case final eventId?) gameEventIds[id] = eventId;
    if (from.gameEventNames[id] case final name?) gameEventNames[id] = name;
  }
  final listed = gameEventIds.values.toSet();
  return SmartAggregateEvent(
    games: [...day.games, ...keptGames],
    tournamentCount: 0,
    avgElo: 0,
    minElo: day.minElo,
    tournamentNames: const <String>[],
    dateStart: null,
    dateEnd: null,
    timeControls: const <String>[],
    pinnedGameIds: const <String>[],
    events: <GroupEventCardModel>[
      ...{
        for (final event in from.events)
          if (listed.contains(event.id)) event.id: event,
        for (final event in day.events) event.id: event,
      }.values,
    ],
    gameEventNames: gameEventNames,
    gameEventIds: gameEventIds,
  );
}

/// The games of [day] in play at [now], with their events.
SmartAggregateEvent _onlyInPlay(SmartAggregateEvent day, DateTime now) {
  final games = [
    for (final game in day.games)
      if (GameFilterHelper.isInPlay(game, now: now)) game,
  ];
  if (games.length == day.games.length) return day;
  final ids = {for (final game in games) game.gameId};
  final gameEventIds = {
    for (final entry in day.gameEventIds.entries)
      if (ids.contains(entry.key)) entry.key: entry.value,
  };
  final listed = gameEventIds.values.toSet();
  return day.copyWith(
    games: games,
    events: [
      for (final event in day.events)
        if (listed.contains(event.id)) event,
    ],
    gameEventIds: gameEventIds,
    gameEventNames: {
      for (final entry in day.gameEventNames.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    },
  );
}

/// [current] with every day of [refreshed] as it reads now, each keyed by
/// its game day: a game read again replaces the loaded one of the same id
/// (the loaded instance stays when nothing in it changed), a loaded game on
/// one of those days that was not read again leaves, and every other loaded
/// game stays. Paging state is carried over untouched.
///
/// Null when that changes nothing, so a refresh with no news writes no state.
@visibleForTesting
SmartAggregateEvent? mergeRefreshedSmartEventDays(
  SmartAggregateEvent current,
  Map<DateTime, SmartAggregateEvent> refreshed,
) {
  final days = {
    for (final day in refreshed.keys) DateTime(day.year, day.month, day.day),
  };
  final loadedById = {for (final game in current.games) game.gameId: game};
  final fresh = <String, GamesTourModel>{};
  final freshEvents = <String, GroupEventCardModel>{};
  final freshEventIds = <String, String>{};
  final freshEventNames = <String, String>{};
  for (final day in refreshed.values) {
    for (final game in day.games) {
      final loaded = loadedById[game.gameId];
      fresh.putIfAbsent(game.gameId, () => loaded == game ? loaded! : game);
    }
    for (final event in day.events) {
      freshEvents[event.id] = event;
    }
    freshEventIds.addAll(day.gameEventIds);
    freshEventNames.addAll(day.gameEventNames);
  }

  final games = _sortSmartGames([
    for (final game in current.games)
      if (!fresh.containsKey(game.gameId) &&
          !days.contains(_smartGameDay(game)))
        game,
    ...fresh.values,
  ], pinnedIds: current.pinnedGameIds);

  var changed = games.length != current.games.length;
  for (var i = 0; !changed && i < games.length; i++) {
    changed = !identical(games[i], current.games[i]);
  }
  if (!changed) return null;

  final gameEventIds = <String, String>{};
  final gameEventNames = <String, String>{};
  for (final game in games) {
    final id = game.gameId;
    final eventId = freshEventIds[id] ?? current.gameEventIds[id];
    if (eventId != null) gameEventIds[id] = eventId;
    final eventName = freshEventNames[id] ?? current.gameEventNames[id];
    if (eventName != null) gameEventNames[id] = eventName;
  }
  final listed = gameEventIds.values.toSet();
  final eventsById = <String, GroupEventCardModel>{
    for (final event in current.events)
      if (listed.contains(event.id)) event.id: event,
    for (final event in freshEvents.values)
      if (listed.contains(event.id)) event.id: event,
  };

  return _createSmartAggregateEvent(
    minElo:
        current.minElo ??
        refreshed.values.map((day) => day.minElo).whereType<int>().firstOrNull,
    participatingEvents: _sortEventsByAvgElo(
      eventsById.values.toList(growable: false),
      games: games,
      gameEventIds: gameEventIds,
    ),
    orderedGames: games,
    gameEventNames: gameEventNames,
    gameEventIds: gameEventIds,
    pinnedIds: current.pinnedGameIds,
    hasMore: current.hasMore,
  ).copyWith(
    isLoadingMore: current.isLoadingMore,
    loadMoreError: current.loadMoreError,
    repertoireEcoOnly: current.repertoireEcoOnly,
  );
}

SmartAggregateEvent _mergeOlderDay(
  SmartAggregateEvent newer,
  SmartAggregateEvent older,
) {
  final seenGameIds = <String>{};
  final games = <GamesTourModel>[];
  for (final game in [...newer.games, ...older.games]) {
    if (seenGameIds.add(game.gameId)) games.add(game);
  }
  final eventsById = <String, GroupEventCardModel>{
    for (final event in newer.events) event.id: event,
    for (final event in older.events) event.id: event,
  };
  final gameEventNames = {...newer.gameEventNames, ...older.gameEventNames};
  final gameEventIds = {...newer.gameEventIds, ...older.gameEventIds};
  return _createSmartAggregateEvent(
    minElo: newer.minElo,
    participatingEvents: _sortEventsByAvgElo(
      eventsById.values.toList(growable: false),
      games: games,
      gameEventIds: gameEventIds,
    ),
    orderedGames: games,
    gameEventNames: gameEventNames,
    gameEventIds: gameEventIds,
    pinnedIds: const <String>[],
    hasMore: older.hasMore,
  );
}

SmartAggregateEvent _buildAggregateEventFromGameRows({
  required SmartEventRequest request,
  required List<Games> games,
  required List<String> liveIds,
  required int minAverageElo,
  required int maxAverageElo,
}) {
  final eventsById = <String, GroupEventCardModel>{};
  final gamesById = <String, GamesTourModel>{};
  final gameEventIds = <String, String>{};

  for (final game in games) {
    late final GamesTourModel gameModel;
    try {
      gameModel = GamesTourModel.fromGame(game);
    } catch (_) {
      continue;
    }

    if (!_matchesAverageEloRange(
      gameModel,
      minAverageElo: minAverageElo,
      maxAverageElo: maxAverageElo,
    )) {
      continue;
    }

    gamesById.putIfAbsent(gameModel.gameId, () => gameModel);

    final eventId = game.groupBroadcastId ?? game.tourId;
    gameEventIds[gameModel.gameId] = eventId;
    eventsById.putIfAbsent(eventId, () => _eventCardFromGame(game, liveIds));
  }

  final orderedGames = _sortSmartGames(
    gamesById.values.toList(growable: false),
    pinnedIds: const <String>[],
  );

  final gameEventNames = <String, String>{};
  for (final game in orderedGames) {
    final eventId = gameEventIds[game.gameId];
    if (eventId == null) continue;
    gameEventNames[game.gameId] = eventsById[eventId]?.title ?? eventId;
  }

  final participatingEvents = _sortEventsByAvgElo(
    eventsById.values.toList(growable: false),
    games: orderedGames,
    gameEventIds: gameEventIds,
  );

  return _createSmartAggregateEvent(
    minElo: request.minElo > kFilterMinElo ? request.minElo : null,
    participatingEvents: participatingEvents,
    orderedGames: orderedGames,
    gameEventNames: gameEventNames,
    gameEventIds: gameEventIds,
    pinnedIds: const <String>[],
  );
}

GroupEventCardModel _eventCardFromGame(Games game, List<String> liveIds) {
  final id = game.groupBroadcastId ?? game.tourId;
  return GroupEventCardModel.fromGroupBroadcast(
    GroupBroadcast(
      id: id,
      createdAt: game.eventDateStart ?? DateTime.fromMillisecondsSinceEpoch(0),
      name: game.eventName ?? game.tourName ?? id,
      search: const <String>[],
      maxAvgElo: game.eventMaxAvgElo ?? game.avgElo,
      dateStart: game.eventDateStart,
      dateEnd: game.eventDateEnd,
      timeControl: game.timeControl,
    ),
    liveIds,
  );
}

SmartAggregateEvent _createSmartAggregateEvent({
  required int? minElo,
  required List<GroupEventCardModel> participatingEvents,
  required List<GamesTourModel> orderedGames,
  required Map<String, String> gameEventNames,
  required Map<String, String> gameEventIds,
  required List<String> pinnedIds,
  bool hasMore = false,
}) {
  final elos = participatingEvents
      .map((event) => event.maxAvgElo)
      .where((elo) => elo > 0)
      .toList();
  final avgElo = elos.isEmpty
      ? 0
      : (elos.reduce((a, b) => a + b) / elos.length).round();

  final dates =
      participatingEvents
          .expand((event) => <DateTime?>[event.startDate, event.endDate])
          .whereType<DateTime>()
          .toList()
        ..sort();

  final timeControls = participatingEvents
      .map((event) => event.timeControl.trim())
      .where((timeControl) => timeControl.isNotEmpty)
      .toSet()
      .toList();

  return SmartAggregateEvent(
    games: orderedGames,
    tournamentCount: participatingEvents.length,
    avgElo: avgElo,
    minElo: minElo,
    tournamentNames: participatingEvents
        .map((event) => event.title)
        .toList(growable: false),
    dateStart: dates.isEmpty ? null : dates.first,
    dateEnd: dates.isEmpty ? null : dates.last,
    timeControls: timeControls,
    pinnedGameIds: pinnedIds,
    events: participatingEvents,
    gameEventNames: gameEventNames,
    gameEventIds: gameEventIds,
    hasMore: hasMore,
  );
}

bool _matchesAverageEloRange(
  GamesTourModel game, {
  required int minAverageElo,
  required int maxAverageElo,
}) {
  final hasLowerBound = minAverageElo > GameFilter.defaultMinRating;
  final hasUpperBound = maxAverageElo < GameFilter.absoluteMaxRating;
  if (!hasLowerBound && !hasUpperBound) return true;
  final gameAvgElo = smartGameAverageElo(game);
  if (gameAvgElo <= 0) return false;
  return gameAvgElo >= minAverageElo && gameAvgElo <= maxAverageElo;
}

/// Exposes the aggregate pipeline's rating gate so the two-player-average
/// contract is pinned by a test — it has flipped between average and
/// strongest-player twice, and each flip shipped as a user-visible bug.
@visibleForTesting
bool matchesSmartEventAverageEloForTest(
  GamesTourModel game, {
  required int minAverageElo,
  required int maxAverageElo,
}) {
  return _matchesAverageEloRange(
    game,
    minAverageElo: minAverageElo,
    maxAverageElo: maxAverageElo,
  );
}

int _effectiveMinAverageElo(SmartEventRequest request, GameFilter? filter) {
  var value = request.hasEloRange
      ? request.minElo
      : GameFilter.defaultMinRating;
  final filterMin = filter?.minRating ?? GameFilter.defaultMinRating;
  if (filterMin > value) value = filterMin;
  return value;
}

int _effectiveMaxAverageElo(SmartEventRequest request, GameFilter? filter) {
  // The home Level chips are open-ended floors (GM 2500+). Their range end is
  // always [kFilterMaxElo], which is a UI ceiling, not a real cap — treating
  // it as one dropped 3200+ boards from every GM/IM/FM/CM collection.
  var value = GameFilter.absoluteMaxRating;
  if (request.hasEloRange && request.maxElo < kFilterMaxElo.round()) {
    value = request.maxElo;
  }
  final filterMax = filter?.maxRating ?? GameFilter.absoluteMaxRating;
  if (filterMax < value) value = filterMax;
  return value;
}

/// Canonical event ordering inside a smart event: average Elo descending.
/// About / Events render the sorted [SmartAggregateEvent.events] list
/// directly.
///
/// Sort key per event: the stored broadcast average ([GroupEventCardModel
/// .maxAvgElo], the Ø figure shown on the event card) when present, otherwise
/// the mean of the event's own game averages so unrated broadcast rows still
/// land in the right place.
List<GroupEventCardModel> _sortEventsByAvgElo(
  List<GroupEventCardModel> events, {
  required Iterable<GamesTourModel> games,
  required Map<String, String> gameEventIds,
}) {
  if (events.length < 2) return events;

  final sums = <String, int>{};
  final counts = <String, int>{};
  for (final game in games) {
    final eventId = gameEventIds[game.gameId];
    if (eventId == null) continue;
    final avg = smartGameAverageElo(game);
    if (avg <= 0) continue;
    sums[eventId] = (sums[eventId] ?? 0) + avg;
    counts[eventId] = (counts[eventId] ?? 0) + 1;
  }

  int sortElo(GroupEventCardModel event) {
    if (event.maxAvgElo > 0) return event.maxAvgElo;
    final count = counts[event.id];
    if (count == null || count == 0) return 0;
    return (sums[event.id]! / count).round();
  }

  final sorted = List<GroupEventCardModel>.from(events);
  sorted.sort((a, b) {
    final byElo = sortElo(b).compareTo(sortElo(a));
    if (byElo != 0) return byElo;
    return a.title.compareTo(b.title);
  });
  return sorted;
}

int smartGameAverageElo(GamesTourModel game) {
  final ratings = <int>[
    game.whitePlayer.rating,
    game.blackPlayer.rating,
  ].where((rating) => rating > 0).toList(growable: false);
  if (ratings.isEmpty) return 0;
  return (ratings.reduce((a, b) => a + b) / ratings.length).round();
}

@visibleForTesting
List<GamesTourModel> sortSmartGamesForTest(
  List<GamesTourModel> games, {
  required List<String> pinnedIds,
}) {
  return _sortSmartGames(games, pinnedIds: pinnedIds);
}

@visibleForTesting
List<GamesTourModel> trimTrailingPartialDayForTest(
  List<GamesTourModel> sortedGames,
) {
  return _trimTrailingPartialDay(sortedGames);
}

/// Drops the oldest day from a day-desc sorted games list. Kept for tests
/// of the old capped-fetch path; day pagination no longer produces a
/// half-fetched trailing day. A single-day list stays untouched — an empty
/// list would be worse than a partial one.
List<GamesTourModel> _trimTrailingPartialDay(List<GamesTourModel> sortedGames) {
  if (sortedGames.isEmpty) return sortedGames;
  final oldestDay = _smartGameDay(sortedGames.last);
  if (_smartGameDay(sortedGames.first) == oldestDay) return sortedGames;
  final cut =
      sortedGames.lastIndexWhere((game) => _smartGameDay(game) != oldestDay) +
      1;
  return sortedGames.sublist(0, cut);
}

/// Deterministic games ordering: day (newest first) → pinned → average Elo
/// descending, with fixed tie-breakers down to the game id. Every key is a
/// stable property of the fetched row — deliberately NOT live status — so the
/// list can never reshuffle while the user is looking at it.
List<GamesTourModel> _sortSmartGames(
  List<GamesTourModel> games, {
  required List<String> pinnedIds,
}) {
  final pinned = pinnedIds.toSet();
  final sorted = List<GamesTourModel>.from(games);
  sorted.sort((a, b) {
    final ad = _smartGameDay(a);
    final bd = _smartGameDay(b);
    final byDay = bd.compareTo(ad);
    if (byDay != 0) return byDay;

    final aPinned = pinned.contains(a.gameId) ? 1 : 0;
    final bPinned = pinned.contains(b.gameId) ? 1 : 0;
    if (aPinned != bPinned) return bPinned.compareTo(aPinned);

    final byAvgElo = smartGameAverageElo(b).compareTo(smartGameAverageElo(a));
    if (byAvgElo != 0) return byAvgElo;

    final byTopElo = b.cardElo.compareTo(a.cardElo);
    if (byTopElo != 0) return byTopElo;

    final aBoard = a.boardNr;
    final bBoard = b.boardNr;
    if (aBoard != null && bBoard != null) return aBoard.compareTo(bBoard);
    if (aBoard != null) return -1;
    if (bBoard != null) return 1;
    return a.gameId.compareTo(b.gameId);
  });
  return sorted;
}

DateTime _smartGameDay(GamesTourModel game) {
  // `game_day` is the pagination cursor and the desktop section key. Prefer
  // it over lastMoveTime so a game that finished the next morning still
  // sits on the round it was played.
  final raw =
      game.gameDay ?? game.bucketDate ?? game.lastMoveTime ?? DateTime(0);
  return DateTime(raw.year, raw.month, raw.day);
}

String _normalizedTierLabel(Object? value, String fallbackName) {
  final text = value?.toString().trim();
  final label = text == null || text.isEmpty
      ? _tierLabelFromDisplayName(fallbackName)
      : text;
  return label.isEmpty ? 'All' : openingLabel(label);
}

String _tierLabelFromDisplayName(String value) {
  final text = value.trim();
  const suffix = ' Games';
  if (text.endsWith(suffix)) {
    return text.substring(0, text.length - suffix.length).trim();
  }
  return text;
}

String _normalizedTitleSuffix(Object? value) {
  final text = value?.toString().trim();
  if (text == null || text.isEmpty || text == 'Live Games') return 'Games';
  return text;
}

String _normalizedCountLabel(Object? value, {required bool singular}) {
  final fallback = singular ? 'event' : 'events';
  final text = value?.toString().trim();
  if (text == null || text.isEmpty) return fallback;
  // A smart event aggregates every event in the Current view, live or not —
  // heal legacy saves that called the count "live events".
  if (text == 'live event' || text == 'live events') return fallback;
  return text;
}

String _normalizedCaption(Object? value, int minElo) {
  final text = value?.toString().trim();
  if (text == null ||
      text.isEmpty ||
      text == 'Saved smart event' ||
      text.startsWith('Gathered from your')) {
    if (minElo > kFilterMinElo) return 'From your $minElo+ filter';
    return 'From your filters';
  }
  return text;
}

GroupEventCardModel? _eventFromMetadata(Map<String, dynamic> json) {
  final id = json['id']?.toString();
  final title = json['title']?.toString();
  if (id == null || id.isEmpty || title == null || title.isEmpty) return null;

  final categoryName = json['tourEventCategory']?.toString();
  final category = TourEventCategory.values.firstWhere(
    (value) => value.name == categoryName,
    orElse: () => TourEventCategory.ongoing,
  );
  final sourceName = json['eventSource']?.toString();
  final eventSource = EventSource.values.firstWhere(
    (value) => value.name == sourceName,
    orElse: () => EventSource.lichessBroadcast,
  );

  return GroupEventCardModel(
    id: id,
    title: title,
    dates: json['dates']?.toString() ?? '',
    maxAvgElo: _intFromMetadata(json['maxAvgElo']) ?? 0,
    timeUntilStart: json['timeUntilStart']?.toString() ?? '',
    tourEventCategory: category,
    timeControl: json['timeControl']?.toString() ?? 'Standard',
    endDate: _dateFromMetadata(json['endDate']),
    startDate: _dateFromMetadata(json['startDate']),
    location: json['location']?.toString(),
    searchTerms: json['searchTerms'] is List
        ? (json['searchTerms'] as List)
              .map((value) => value.toString())
              .toList(growable: false)
        : const <String>[],
    eventSource: eventSource,
  );
}

Set<String> _formatsAndStatesFromMetadata(
  Object? value, {
  required String fallbackLabel,
}) {
  if (value is List) {
    return value
        .map((entry) => entry.toString().trim().toLowerCase())
        .where((entry) => entry.isNotEmpty)
        .toSet();
  }
  // Legacy saves predate the field — recover what we can from the display
  // label ("GM Blitz", "Live", ...). Multi-value combos collapsed to
  // "Filtered" at save time and stay unrecoverable (empty = nothing pinned).
  final words = fallbackLabel.toLowerCase().split(RegExp(r'\s+'));
  return {
    for (final word in words)
      if (word == 'live' ||
          word == 'completed' ||
          word == 'rapid' ||
          word == 'blitz')
        word
      else if (word == 'classical')
        'standard',
  };
}

int? _intFromMetadata(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _dateFromMetadata(Object? value) {
  final text = value?.toString();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text);
}
