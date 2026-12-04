import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/choice_plate.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/premium_marks.dart';
import 'package:flutter/material.dart';

/// The buy popup for a collection sold separately (design §7.1): the
/// Unlock Premium chooser's own shell, plates and type, with the
/// collection's cover in the mark's place. The popup asks the server and the
/// store; it never decides a price itself.

/// How the popup closed.
enum CollectionPurchaseChoiceOutcome {
  /// Bought (or restored, or paid with a credit) and confirmed open: the
  /// celebration follows.
  entitled,

  /// The reader already owned it: the open resumes, with no celebration.
  owned,

  /// The reader's Premium opens it (premium_or_paid, CONTRACT §11.1): the
  /// open resumes, with no celebration.
  includedWithPremium,

  /// The collection is no longer sold separately: the caller reads it again
  /// and takes the way in its mode asks for.
  notForSale,

  dismissed,
}

bool _choiceOpen = false;

/// Forgets a popup a failed test left open.
@visibleForTesting
void debugResetCollectionPurchaseChoice() => _choiceOpen = false;

/// Opens the buy popup for [collection]. [cover] is drawn as its hero;
/// [confirmAccess] re-reads the collection until the server opens it (step
/// 7); [signIn] asks a guest for an account ("Sign in to buy");
/// [getPremium] opens the Premium paywall for the second plate (a
/// discount's lower price, or premium_or_paid's free read).
/// [subscribed] is whether the app already knows the reader as Premium (the
/// Get Premium plate is then never offered).
Future<CollectionPurchaseChoiceOutcome> showCollectionPurchaseChoice(
  BuildContext context, {
  required Collection collection,
  required Widget cover,
  required CollectionPurchaseFlow flow,
  required Future<bool> Function() confirmAccess,
  required Future<bool> Function(BuildContext context) signIn,
  required Future<bool> Function(BuildContext context) getPremium,
  bool subscribed = false,
}) async {
  if (_choiceOpen || !context.mounted) {
    return CollectionPurchaseChoiceOutcome.dismissed;
  }
  _choiceOpen = true;
  try {
    return await showGlassDialog<CollectionPurchaseChoiceOutcome>(
          context: context,
          builder: (_) => CollectionPurchaseChoice(
            collection: collection,
            cover: cover,
            flow: flow,
            confirmAccess: confirmAccess,
            signIn: signIn,
            getPremium: getPremium,
            subscribed: subscribed,
          ),
        ) ??
        CollectionPurchaseChoiceOutcome.dismissed;
  } finally {
    _choiceOpen = false;
  }
}

enum _Busy { none, loading, purchasing, confirming, restoring, premium }

@visibleForTesting
class CollectionPurchaseChoice extends StatefulWidget {
  const CollectionPurchaseChoice({
    super.key,
    required this.collection,
    required this.cover,
    required this.flow,
    required this.confirmAccess,
    required this.signIn,
    required this.getPremium,
    this.subscribed = false,
  });

  final Collection collection;
  final Widget cover;
  final CollectionPurchaseFlow flow;
  final Future<bool> Function() confirmAccess;
  final Future<bool> Function(BuildContext context) signIn;
  final Future<bool> Function(BuildContext context) getPremium;
  final bool subscribed;

  @override
  State<CollectionPurchaseChoice> createState() =>
      _CollectionPurchaseChoiceState();
}

class _CollectionPurchaseChoiceState extends State<CollectionPurchaseChoice> {
  CollectionPurchaseQuote? _quote;
  bool _loadFailed = false;
  _Busy _busy = _Busy.none;

  /// The store charged the reader and the server has not opened the
  /// collection yet: the plate retries the confirmation.
  bool _awaiting = false;

  bool get _guest => widget.flow.userId() == null;

  @override
  void initState() {
    super.initState();
    widget.flow.analytics(kCollectionPurchasePopupShown, {
      'collection_id': widget.collection.id.isEmpty
          ? null
          : widget.collection.id,
      'collection_slug': widget.collection.slug,
      'mode': widget.collection.mode.apiValue,
      'signed_in': !_guest,
    });
    if (!_guest) {
      // Loading from the first frame: the plate says so after a beat.
      _busy = _Busy.loading;
      unawaited(_fetch());
    }
  }

  void _close(CollectionPurchaseChoiceOutcome outcome) {
    if (mounted) Navigator.of(context).pop(outcome);
  }

  void _snack(String text, {AppSnackTone tone = AppSnackTone.neutral}) {
    if (mounted) showAppSnack(context, text, tone: tone);
  }

  Future<void> _load() async {
    setState(() {
      _busy = _Busy.loading;
      _loadFailed = false;
    });
    await _fetch();
  }

  Future<void> _fetch() async {
    try {
      final quote = await widget.flow.quote(widget.collection);
      if (!mounted) return;
      if (quote.owned) {
        _close(CollectionPurchaseChoiceOutcome.owned);
        return;
      }
      if (quote.premiumIncluded) {
        await _openIncluded();
        return;
      }
      if (!quote.forSale) {
        _snack('This collection is no longer sold separately.');
        _close(CollectionPurchaseChoiceOutcome.notForSale);
        return;
      }
      if (quote.salesOpen && quote.storeUnavailable) {
        _snack(
          'Could not open the store. Please try again.',
          tone: AppSnackTone.danger,
        );
      }
      setState(() => _quote = quote);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _busy = _Busy.none);
    }
  }

  /// The sign-in sheet is up over the popup.
  bool _signingIn = false;

  Future<void> _signInThenLoad() async {
    if (_busy != _Busy.none) return;
    setState(() {
      _busy = _Busy.loading;
      _signingIn = true;
    });
    bool signedIn;
    try {
      signedIn = await widget.signIn(context);
    } catch (_) {
      signedIn = false;
    }
    if (!mounted) return;
    setState(() {
      _busy = _Busy.none;
      _signingIn = false;
    });
    if (signedIn && !_guest) await _load();
  }

  /// The server says this reader's Premium opens the collection: re-read it
  /// (holding fresh access) and open it, with no purchase and no
  /// celebration. A server that has not caught up keeps the popup.
  Future<void> _openIncluded() async {
    setState(() => _busy = _Busy.confirming);
    var open = false;
    try {
      open = await widget.confirmAccess();
    } catch (_) {
      open = false;
    }
    if (!mounted) return;
    if (open) {
      _close(CollectionPurchaseChoiceOutcome.includedWithPremium);
      return;
    }
    setState(() => _busy = _Busy.none);
    _snack('Premium includes this collection. It opens in a moment.');
  }

  /// Step 7, and the popup's end on a grant.
  Future<void> _confirmThenClose() async {
    setState(() => _busy = _Busy.confirming);
    var open = false;
    try {
      open = await widget.confirmAccess();
    } catch (_) {
      open = false;
    }
    if (!mounted) return;
    if (open) {
      _close(CollectionPurchaseChoiceOutcome.entitled);
      return;
    }
    setState(() {
      _busy = _Busy.none;
      _awaiting = true;
    });
    _snack(
      'Your payment went through. It unlocks as soon as the store confirms it.',
    );
  }

  Future<void> _buy() async {
    final quote = _quote;
    if (_busy != _Busy.none || quote == null) return;
    if (quote.storeUnavailable) {
      await _load();
      return;
    }
    setState(() => _busy = _Busy.purchasing);
    CollectionBuyResult result;
    try {
      result = await widget.flow.buy(widget.collection, quote);
    } catch (_) {
      result = CollectionBuyResult.failed;
    }
    if (!mounted) return;
    setState(() => _busy = _Busy.none);
    await _handle(result);
  }

  Future<void> _retryConfirmation() async {
    if (_busy != _Busy.none) return;
    setState(() => _busy = _Busy.confirming);
    CollectionBuyResult result;
    try {
      result = await widget.flow.restore(widget.collection);
    } catch (_) {
      result = CollectionBuyResult.failed;
    }
    if (!mounted) return;
    setState(() => _busy = _Busy.none);
    if (result == CollectionBuyResult.signInRequired) {
      await _signInThenLoad();
      return;
    }
    // Whatever the reconcile found, the collection itself is the last
    // word: the store webhook may have credited it meanwhile.
    await _confirmThenClose();
  }

  Future<void> _restore() async {
    if (_busy != _Busy.none) return;
    setState(() => _busy = _Busy.restoring);
    CollectionBuyResult result;
    try {
      result = await widget.flow.restore(widget.collection);
    } catch (_) {
      result = CollectionBuyResult.failed;
    }
    if (!mounted) return;
    setState(() => _busy = _Busy.none);
    switch (result) {
      case CollectionBuyResult.granted:
        await _confirmThenClose();
      case CollectionBuyResult.creditAvailable:
        await _load();
      case CollectionBuyResult.nothingToRestore:
        _snack('No purchase to restore for this collection.');
      case CollectionBuyResult.signInRequired:
        await _signInThenLoad();
      default:
        _snack(
          'Could not reach the store. Please try again.',
          tone: AppSnackTone.danger,
        );
    }
  }

  Future<void> _getPremium() async {
    if (_busy != _Busy.none) return;
    setState(() => _busy = _Busy.premium);
    try {
      await widget.getPremium(context);
    } catch (_) {
      _snack(
        'Could not open Premium checkout. Please try again.',
        tone: AppSnackTone.danger,
      );
    }
    if (!mounted) return;
    setState(() => _busy = _Busy.none);
    // Back in the popup: the price is asked again, and a new member sees
    // their Premium price.
    await _load();
  }

  Future<void> _handle(CollectionBuyResult result) async {
    switch (result) {
      case CollectionBuyResult.granted:
        await _confirmThenClose();
      case CollectionBuyResult.awaitingStore:
        setState(() => _awaiting = true);
        _snack(
          'Your payment went through. It unlocks as soon as the store '
          'confirms it.',
        );
      case CollectionBuyResult.paymentPending:
        _snack(
          'Your payment is pending. It unlocks when the store approves it.',
        );
        _close(CollectionPurchaseChoiceOutcome.dismissed);
      case CollectionBuyResult.cancelled:
        break;
      case CollectionBuyResult.storeUnavailable:
        _snack(
          'Could not open the store. Please try again.',
          tone: AppSnackTone.danger,
        );
      case CollectionBuyResult.salesClosed:
        _snack('Sales are paused. Please try again later.');
        await _load();
      case CollectionBuyResult.notForSale:
        _snack('This collection is no longer sold separately.');
        _close(CollectionPurchaseChoiceOutcome.notForSale);
      case CollectionBuyResult.premiumIncluded:
        await _openIncluded();
      case CollectionBuyResult.signInRequired:
        await _signInThenLoad();
      case CollectionBuyResult.nothingToRestore ||
          CollectionBuyResult.creditAvailable:
        await _load();
      case CollectionBuyResult.failed:
        _snack(
          'Could not complete the purchase. Please try again.',
          tone: AppSnackTone.danger,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final light = context.isLightTheme;
    final quote = _quote;
    final busy = _busy != _Busy.none;
    // The price loading (up to the function's and the store's timeouts)
    // never holds the reader: Not now and back still close the popup.
    // Nothing is under way yet that leaving could interrupt.
    final canLeave = !busy || (_busy == _Busy.loading && !_signingIn);
    final guest = _guest;

    // What the reader is told under the title, in the plates' order.
    String subtitle = 'Yours to keep, on every device.';
    String? aside;
    final buyPrice = quote?.buy?.priceString;
    final premiumPrice = quote?.premium?.priceString;
    if (_awaiting) {
      subtitle =
          'Your payment went through. It unlocks as soon as the store '
          'confirms it.';
    } else if (_loadFailed) {
      subtitle = 'Could not load the price. Please try again.';
    } else if (quote != null && quote.includedWithPremium && !quote.hasCredit) {
      subtitle = quote.salesOpen
          ? 'Free with Premium, or yours to keep.'
          : 'Free with Premium. Sales are paused.';
    } else if (quote != null && !quote.salesOpen) {
      subtitle = 'Sales are paused. Please try again later.';
    } else if (quote != null && quote.hasCredit) {
      subtitle = buyPrice == null
          ? 'You have a purchase credit for this collection.'
          : 'You have a $buyPrice purchase credit.';
    } else if (quote != null && quote.discount && quote.premiumPrice) {
      subtitle = 'Your Premium price.';
      final full = quote.full?.priceString;
      if (full != null) aside = '$full without Premium';
    } else if (quote != null && quote.discount) {
      subtitle = premiumPrice == null
          ? 'Premium members pay less.'
          : 'Premium members pay $premiumPrice.';
    }

    // The lead plate: the one way to pay, or what stands in for it now.
    final salesClosed = quote != null && !quote.salesOpen && !_awaiting;
    String? leadLabel;
    var leadGlyph = ChoiceGlyph.mount;
    VoidCallback? leadTap;
    var leadBusyLabel = 'Opening…';
    if (guest) {
      leadLabel = 'Sign in to buy';
      leadTap = _signInThenLoad;
    } else if (_awaiting) {
      leadLabel = 'Retry confirmation';
      leadGlyph = ChoiceGlyph.retry;
      leadBusyLabel = 'Confirming…';
      leadTap = _retryConfirmation;
    } else if (_loadFailed) {
      leadLabel = 'Try again';
      leadGlyph = ChoiceGlyph.retry;
      leadTap = _load;
    } else if (quote == null) {
      leadLabel = 'Buy';
    } else if (salesClosed) {
      leadLabel = null;
    } else if (quote.hasCredit) {
      leadLabel = 'Use your credit';
      leadBusyLabel = 'Confirming…';
      leadTap = _buy;
    } else if (quote.storeUnavailable) {
      leadLabel = 'Try again';
      leadGlyph = ChoiceGlyph.retry;
      leadTap = _load;
    } else {
      leadLabel = buyPrice == null ? 'Buy' : 'Buy for $buyPrice';
      leadBusyLabel = 'Purchasing…';
      leadTap = _buy;
    }
    if (_busy == _Busy.confirming) leadBusyLabel = 'Confirming…';
    if (_busy == _Busy.purchasing && quote?.hasCredit != true) {
      leadBusyLabel = 'Purchasing…';
    }
    final leadBusy =
        _busy == _Busy.loading ||
        _busy == _Busy.purchasing ||
        _busy == _Busy.confirming;

    // The second way in, for a reader who is not Premium yet: a discount's
    // lower price, or a premium_or_paid read with nothing to pay (offered
    // even while sales are paused, since Premium still opens it).
    final offerPremium =
        !guest &&
        !_awaiting &&
        quote != null &&
        !quote.hasCredit &&
        !widget.subscribed &&
        (quote.includedWithPremium ||
            (quote.salesOpen &&
                quote.discount &&
                !quote.premiumPrice &&
                premiumPrice != null));
    final premiumLabel = quote != null && quote.includedWithPremium
        ? 'Get Premium, read free'
        : 'Get Premium, pay $premiumPrice';

    return PopScope(
      canPop: canLeave,
      child: GlassDialog(
        tone: colors.popup,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 352),
        borderRadius: BorderRadius.circular(20),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: CollectionPurchaseCoverMark(
                    cover: widget.cover,
                    kind: widget.collection.kind,
                  ),
                ),
                const SizedBox(height: 16),
                Semantics(
                  namesRoute: true,
                  header: true,
                  child: Text(
                    widget.collection.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: premiumPopupType(
                      22,
                      1.25,
                      FontWeight.w700,
                      colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  key: const ValueKey('collection_purchase_subtitle'),
                  textAlign: TextAlign.center,
                  style: premiumPopupType(
                    15,
                    1.4,
                    FontWeight.w400,
                    colors.textSecondary,
                  ),
                ),
                if (aside != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    aside,
                    key: const ValueKey('collection_purchase_aside'),
                    textAlign: TextAlign.center,
                    style:
                        premiumPopupType(
                          13,
                          1.35,
                          FontWeight.w400,
                          colors.textSecondary,
                        ).copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
                const SizedBox(height: 24),
                if (leadLabel != null)
                  ChoicePlate(
                    label: leadLabel,
                    busyLabel: leadBusyLabel,
                    glyph: leadGlyph,
                    tone: ChoicePlateTone.upgrade(light: light),
                    onTap: busy ? null : leadTap,
                    busy: leadBusy,
                    dimmed: _busy == _Busy.restoring || _busy == _Busy.premium,
                  ),
                if (offerPremium) ...[
                  const SizedBox(height: 10),
                  ChoicePlate(
                    label: premiumLabel,
                    busyLabel: 'Opening…',
                    glyph: ChoiceGlyph.premium,
                    tone: ChoicePlateTone.watch(colors, light: light),
                    onTap: busy ? null : _getPremium,
                    busy: _busy == _Busy.premium,
                    dimmed: leadBusy,
                  ),
                ],
                const SizedBox(height: 4),
                // The two quiet ways out share one centred line, and stack,
                // still centred, when large type will not fit them side by
                // side.
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    if (!guest)
                      ChoiceDismissButton(
                        label: _busy == _Busy.restoring
                            ? 'Restoring…'
                            : 'Restore purchase',
                        onPressed: busy ? null : _restore,
                      ),
                    ChoiceDismissButton(
                      label: 'Not now',
                      onPressed: !canLeave
                          ? null
                          : () => _close(
                              CollectionPurchaseChoiceOutcome.dismissed,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The popup's hero: the collection's own cover at 56 pt tall (a book's 2:3
/// jacket, an event's 5:4 picture), rounded 8, with a 1 pt edge in the
/// card's own ink so a dark cover still holds its shape on dark glass.
class CollectionPurchaseCoverMark extends StatelessWidget {
  const CollectionPurchaseCoverMark({
    super.key,
    required this.cover,
    required this.kind,
    this.height = 56,
    this.radius = 8,
  });

  final Widget cover;
  final CollectionKind kind;
  final double height;
  final double radius;

  /// Width over height for [kind]'s cover.
  static double aspectOf(CollectionKind kind) =>
      kind == CollectionKind.book ? 2 / 3 : 5 / 4;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: height * aspectOf(kind),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(
              color: context.colors.textPrimary.withValues(alpha: 0.12),
            ),
          ),
          child: ClipRRect(borderRadius: shape, child: cover),
        ),
      ),
    );
  }
}
