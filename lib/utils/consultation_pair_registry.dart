import 'dart:async';

import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every tour's parsed `info.consultationPairs` this app has read, by tour id.
///
/// [Tour.fromJson] records each tour it parses, so any surface holding a game
/// (whose `tourId` names its tour) can find a side's pair without a fetch.
/// Tours without pairs leave nothing here, and every lookup on an empty
/// registry is a null: a side that is not a pair renders exactly as before.
///
/// Game lists build their models in a background isolate, where this
/// registry is empty; their widgets therefore resolve the pair at render
/// time ([resolveConsultationPair]) and rebuild through
/// [consultationPairsRevisionProvider] when a tour's pairs arrive later.
class ConsultationPairRegistry extends ChangeNotifier {
  ConsultationPairRegistry._();

  static final ConsultationPairRegistry instance = ConsultationPairRegistry._();

  final Map<String, ConsultationPairs> _byTour = {};
  final Set<String> _sideKeys = {};
  int _revision = 0;
  bool _notifyScheduled = false;

  /// Bumps whenever a tour's pairs change. Widgets watch it through
  /// [consultationPairsRevisionProvider].
  int get revision => _revision;

  bool get isEmpty => _byTour.isEmpty;

  /// Records [tourId]'s pairs. No pairs removes the tour. Notifies (on a
  /// microtask, never inside a build) only when something changed.
  void record(String tourId, ConsultationPairs pairs) {
    final id = tourId.trim();
    if (id.isEmpty) return;
    final previous = _byTour[id];
    if (pairs.isEmpty) {
      if (previous == null) return;
      _byTour.remove(id);
    } else {
      if (previous != null && _samePairs(previous, pairs)) return;
      _byTour[id] = pairs;
    }
    _rebuildSideKeys();
    _revision++;
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  /// The pair [sideName] names in [tourId]'s map, or null.
  ConsultationPair? lookup(String? tourId, String? sideName) {
    if (_byTour.isEmpty || tourId == null || sideName == null) return null;
    return _byTour[tourId.trim()]?.lookup(sideName);
  }

  /// The first pair [sideName] names in any of [tourIds], or null.
  ConsultationPair? lookupInTours(Iterable<String?> tourIds, String? sideName) {
    if (_byTour.isEmpty || sideName == null) return null;
    for (final tourId in tourIds) {
      final pair = lookup(tourId, sideName);
      if (pair != null) return pair;
    }
    return null;
  }

  /// Whether [sideName] is a pair side in any recorded tour: a cheap
  /// pre-check only, false for every name while no tour with pairs has been
  /// read. It is not tour-scoped, so never gate a behaviour on it alone;
  /// follow it with [lookup] or [lookupInTours] for the side's own tour.
  bool isPairSide(String? sideName) {
    if (_sideKeys.isEmpty || sideName == null) return false;
    return _sideKeys.contains(consultationSideKey(sideName));
  }

  void _rebuildSideKeys() {
    _sideKeys
      ..clear()
      ..addAll([
        for (final pairs in _byTour.values)
          for (final pair in pairs.pairs) pair.key,
      ]);
  }

  static bool _samePairs(ConsultationPairs a, ConsultationPairs b) =>
      listEquals(a.pairs, b.pairs);

  @visibleForTesting
  void clear() {
    if (_byTour.isEmpty) return;
    _byTour.clear();
    _sideKeys.clear();
    _revision++;
    notifyListeners();
  }
}

/// The registry's revision. Watching it rebuilds a widget when a tour's
/// pairs are read or change; it does not change for tours without pairs.
final consultationPairsRevisionProvider = Provider<int>((ref) {
  final registry = ConsultationPairRegistry.instance;
  void bump() => ref.invalidateSelf();
  registry.addListener(bump);
  ref.onDispose(() => registry.removeListener(bump));
  return registry.revision;
});

/// The pair a game side stands for: the card's own [PlayerCard.pair], else
/// the registry's entry for [tourId]. Null for every 1v1 side.
ConsultationPair? resolveConsultationPair(PlayerCard card, String? tourId) =>
    card.pair ?? ConsultationPairRegistry.instance.lookup(tourId, card.name);

/// The pair short label ("Sarin & Ilfeld") of [sideName] in [tourId]'s
/// `info.consultationPairs`, or null for a side that is not a pair there.
/// For slots that name a side by surname and know the side's tour.
String? consultationPairShortLabel(String? tourId, String? sideName) =>
    ConsultationPairRegistry.instance.lookup(tourId, sideName)?.shortLabel;

/// [resolveConsultationPair] for a widget, rebuilt when the tour's pairs
/// arrive after the widget first painted.
ConsultationPair? watchConsultationPair(
  WidgetRef ref,
  PlayerCard card,
  String? tourId,
) {
  ref.watch(consultationPairsRevisionProvider);
  return resolveConsultationPair(card, tourId);
}
