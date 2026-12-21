import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Asks for Premium for [feature]: the paywall sheet, with the watch-an-ad
/// unlock beside the subscription where [rewarded] allows it. Resolves to
/// whether the reader may go on.
typedef RepertoirePremiumPrompt =
    Future<bool> Function(
      BuildContext context,
      String feature, {
      required bool rewarded,
    });

/// The sheet Repertoire asks with, a provider so tests can stand in for it.
final repertoirePremiumPromptProvider = Provider<RepertoirePremiumPrompt>(
  (ref) =>
      (context, feature, {required rewarded}) => showPremiumPaywallSheet(
        context: context,
        featureId: feature,
        returnTo: 'my_space/my_repertoire',
        allowRewarded: rewarded,
      ),
);

/// How many of an opening feed's games a reader without Premium sees before
/// the list stops at its unlock row (2026-12-20). Several screens of cards,
/// usually more than one day, so the reader sees how much the feed brings;
/// a multiple of the 2- and 4-column grids, so the last grid row is full.
const int kRepertoireFreePreviewGames = 20;

/// Paywall feature ids of the Repertoire gate, as the funnel reads them.
const String kRepertoireGameTapFeature = 'repertoire_smart_event_game_tap';
const String kRepertoireScrollFeature = 'repertoire_smart_event_scroll';
const String kRepertoireUnlockRowFeature = 'repertoire_smart_event_unlock';

/// "Older games": Gamebase's every game for an entry's position.
const String kRepertoireOlderGamesFeature =
    'repertoire_smart_event_older_games';

/// A repertoire push that names a game: the tap opens that game.
const String kRepertoirePushGameFeature = 'repertoire_smart_event_push_game';

bool _repertoireAsking = false;

/// Whether the reader may open a Repertoire game now (Trello #1529): at once
/// with Premium access, a rewarded window included ([premiumAccessProvider]),
/// else only after the paywall with the watch-an-ad choice says so. Every
/// Repertoire game, an opening's or a saved position's, goes through here or
/// through the feed's own ask (`RepertoireSmartEventGames.premiumGated`).
/// One sheet at a time: a second ask while one is open is a no. The state
/// is read at the ask, never earlier: unknown entitlement reads as free (the
/// sheet refreshes it first), so the gate never opens a game unasked.
Future<bool> askRepertoireGameAccess(
  BuildContext context,
  WidgetRef ref,
  String feature,
) async {
  if (ref.read(premiumAccessProvider)) return true;
  if (_repertoireAsking || !context.mounted) return false;
  _repertoireAsking = true;
  try {
    return await ref.read(repertoirePremiumPromptProvider)(
      context,
      feature,
      rewarded: true,
    );
  } finally {
    _repertoireAsking = false;
  }
}

/// A gated feed's rows: the first [cap] games, [lead] (Live first) before
/// [rest]. [hidden] is true when any game was left out.
({List<T> lead, List<T> rest, bool hidden}) repertoirePreview<T>({
  required List<T> lead,
  required List<T> rest,
  required int cap,
}) {
  final shownLead = lead.length > cap ? lead.sublist(0, cap) : lead;
  final room = cap - shownLead.length;
  final shownRest = rest.length > room ? rest.sublist(0, room) : rest;
  return (
    lead: shownLead,
    rest: shownRest,
    hidden: shownLead.length < lead.length || shownRest.length < rest.length,
  );
}

/// When a gated feed's reader pushes past its last preview row, the paywall
/// opens once ([shouldOpen]). Closed, it opens again only after the reader
/// scrolls back up by [rearmExtent], or starts a new drag at least
/// [cooldown] after it closed ([dragStarted]): never on every scroll frame.
class RepertoireFeedScrollGate {
  RepertoireFeedScrollGate({
    this.triggerExtent = 24,
    this.rearmExtent = 320,
    this.cooldown = const Duration(milliseconds: 1200),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Within this many pixels of the list's end, a downward scroll opens it.
  final double triggerExtent;

  /// Further than this from the end, the gate is armed again.
  final double rearmExtent;
  final Duration cooldown;
  final DateTime Function() _clock;

  bool _armed = true;
  bool _open = false;
  DateTime? _closedAt;

  bool get isOpen => _open;

  /// A scroll [delta] (positive toward the list's end) that leaves
  /// [extentAfter] pixels below the viewport. True when the paywall should
  /// open now; the gate then counts it open until [closed].
  bool shouldOpen({required double extentAfter, required double delta}) {
    if (_open) return false;
    if (extentAfter > rearmExtent) {
      _armed = true;
      return false;
    }
    if (!_armed || delta <= 0 || extentAfter > triggerExtent) return false;
    _armed = false;
    _open = true;
    return true;
  }

  /// The reader put a finger down to scroll: after the cooldown that is a
  /// new try to load more.
  void dragStarted() {
    final closedAt = _closedAt;
    if (_open || _armed || closedAt == null) return;
    if (_clock().difference(closedAt) >= cooldown) _armed = true;
  }

  void closed() {
    _open = false;
    _closedAt = _clock();
  }
}
