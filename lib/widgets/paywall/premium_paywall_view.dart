import 'dart:math' as math;

import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/free_trial.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/widgets/paywall/paywall_picture.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

const kPrivacyUrl = 'https://chessever.com/privacy-policy';
const kTermsUrl = 'https://chessever.com/terms-of-use';

enum PaywallTrigger {
  settings,

  /// One more player than a free account follows.
  favorites,

  /// A game on Favorites.
  favoriteGames,

  /// A game on Countrymen.
  countrymen,
  database,
  pastEvent,
}

enum PlanType { monthly, annual }

/// The scene, what stands in it and the words: all that changes per trigger.
class _Copy {
  const _Copy(this.art, this.subject, this.line1, this.line2, this.sub);
  final PremiumArt art;
  final PaywallSubject subject;
  final String line1; // regular
  final String line2; // italic, tinted
  final String sub;

  static _Copy forTrigger(
    PaywallTrigger t, {
    bool ownCountry = true,
  }) => switch (t) {
    PaywallTrigger.settings => const _Copy(
      PremiumArt.night,
      PaywallSubject.board,
      'Beyond the',
      'live board.',
      'Replay the games, study the turning points and prepare for the next one.',
    ),
    PaywallTrigger.favorites => const _Copy(
      PremiumArt.dusk,
      PaywallSubject.lineup,
      'Follow your',
      'whole lineup.',
      'Add as many players as you like.',
    ),
    PaywallTrigger.favoriteGames => const _Copy(
      PremiumArt.dusk,
      PaywallSubject.lineup,
      'Every game your',
      'favorites play.',
      'Open any of them, live or finished.',
    ),
    // The flag stands in for the scene (PremiumPaywallView.country).
    PaywallTrigger.countrymen => _Copy(
      PremiumArt.night,
      PaywallSubject.none,
      'Every game from',
      ownCountry ? 'your country.' : 'this country.',
      'Open any of them, live or finished.',
    ),
    PaywallTrigger.database => const _Copy(
      PremiumArt.dawn,
      PaywallSubject.stack,
      'Keep every game',
      'you play.',
      'Save your games and preparation without counting slots.',
    ),
    PaywallTrigger.pastEvent => const _Copy(
      PremiumArt.dawn,
      PaywallSubject.replay,
      'Replay past',
      'tournaments.',
      'Open any game from a finished event and step through it at your own pace.',
    ),
  };
}

/// Copy a subscriber's paywall shows: the same for each trigger.
const _subscriberCopy = _Copy(
  PremiumArt.night,
  PaywallSubject.board,
  'Your Premium.',
  'Your plan.',
  'Your current plan, and the ways to change it.',
);

/// The CTA label for switching to [plan].
String switchPlanLabel(PlanType plan) =>
    plan == PlanType.annual ? 'Switch to annual' : 'Switch to monthly';

/// How a plan that is changed on Apple's page is changed
/// ([CurrentPlan.switchesInStore]).
String switchInStoreHint(CurrentPlan plan) =>
    'Change it in your ${planStoreLabel(plan.store)} subscriptions, with the '
    'Apple Account that pays for this plan.';

/// The other way in: an ad for ten minutes of Premium.
class PaywallAd {
  const PaywallAd({
    required this.onWatch,
    this.watching = false,
    this.pending = false,
    this.message,
  });

  final VoidCallback onWatch;

  /// Why the last ad gave nothing. A snack would lie under the paywall.
  final String? message;

  /// An ad is loading or playing, or its reward is being confirmed. Nothing
  /// else on the paywall answers until it is over.
  final bool watching;

  /// An ad was watched and its reward is not confirmed yet.
  final bool pending;
}

class PremiumPaywallView extends StatefulWidget {
  const PremiumPaywallView({
    super.key,
    this.trigger = PaywallTrigger.settings,
    required this.plan,
    required this.annual,
    required this.monthly,
    this.annualTrial,
    this.monthlyTrial,
    required this.busy,
    required this.loadingProducts,
    this.error,
    this.productsError,
    required this.onSelect,
    required this.onPurchase,
    required this.onRestore,
    required this.onRedeem,
    required this.onClose,
    required this.onRetry,
    required this.onOpenUrl,
    this.pricingOnly = false,
    this.current,
    this.onManage,
    this.topInset = 0,
    this.country,
    this.ownCountry = true,
    this.players = const [],
    this.ad,
  });
  final PaywallTrigger trigger;

  /// Null where ten minutes would not help: what is kept for good, such as one
  /// more favorite or saved game, and builds without ads.
  final PaywallAd? ad;

  /// The country on the Countrymen page, whose flag is that paywall's
  /// background.
  final String? country;

  /// False while that page shows a country other than the reader's own.
  final bool ownCountry;

  /// The reader's favorites, for the paywalls about them.
  final List<NotificationStepPlayer> players;
  final PlanType plan;
  final Package? annual, monthly;

  /// The free trial this reader can start on each plan; null where the store
  /// charges at once.
  final FreeTrial? annualTrial, monthlyTrial;
  final bool busy, loadingProducts, pricingOnly;
  final String? error, productsError;
  final ValueChanged<PlanType> onSelect;
  final VoidCallback onPurchase, onRestore, onRedeem, onClose, onRetry;
  final ValueChanged<String> onOpenUrl;

  /// The subscriber's plan; null for a reader without Premium (the paywall
  /// as before). With it the paywall marks the current plan, which cannot
  /// be bought again, and offers only what the store can change.
  final CurrentPlan? current;

  /// Opens the subscription's management (store settings, or chessever.com
  /// for a web subscription).
  final VoidCallback? onManage;

  /// The status bar's height. The art runs under it, the controls do not.
  final double topInset;

  @override
  State<PremiumPaywallView> createState() => _PremiumPaywallViewState();
}

class _PremiumPaywallViewState extends State<PremiumPaywallView> {
  bool _allBenefits = false;

  void _showBenefits(bool open) => setState(() => _allBenefits = open);

  CurrentPlan? get current => widget.current;
  bool get _subscriber => current != null;
  bool get _lifetime => current?.isLifetime ?? false;

  /// Plans can be picked: a free reader, or a subscriber whose store can
  /// change the plan here.
  bool get _plansSelectable =>
      current == null || (current!.canSwitch && !_lifetime);
  Package? _package(PlanType p) => p == PlanType.annual ? _annual : _monthly;
  bool _isCurrent(PlanType p) =>
      current != null && current!.isPackage(_package(p));
  PlanType get _plan => widget.plan;
  Package? get _annual => widget.annual;
  Package? get _monthly => widget.monthly;
  Package? get _selected => _package(_plan);
  FreeTrial? get _trial => _subscriber
      ? null
      : _plan == PlanType.annual
      ? widget.annualTrial
      : widget.monthlyTrial;
  bool get _purchasing => widget.busy;
  bool get _watching => widget.ad?.watching ?? false;

  /// Nothing can be pressed.
  bool get _locked => _purchasing || _watching;
  bool get _loadingOffer => widget.loadingProducts;
  String? get productsError => widget.productsError;

  // "$10.00 a month": the annual price / 12 in the product's currency.
  String? get _annualPerMonth {
    final p = _annual?.storeProduct;
    if (p == null) return null;
    final f = NumberFormat.simpleCurrency(name: p.currencyCode);
    return '${f.format(p.price / 12)} a month';
  }

  // "Save 16%", rounded down so it never promises more than the prices do.
  String? get _saveBadge {
    final a = _annual?.storeProduct.price;
    final m = _monthly?.storeProduct.price;
    if (a == null || m == null || m <= 0) return null;
    final pct = ((1 - a / (m * 12)) * 100).floor();
    return pct > 0 ? 'Save $pct%' : null;
  }

  String get _renewLine {
    final current = this.current;
    if (current != null) {
      if (current.isLifetime) {
        return 'Lifetime never renews. An earlier monthly or annual '
            'subscription has to be canceled where it was bought.';
      }
      if (!current.canSwitch) {
        final where = switch (current.store) {
          PlanStore.unknown ||
          PlanStore.promotional => 'Premium is active on this account.',
          _ when current.isSameStore =>
            'Manage it in your ${planStoreLabel(current.store)} settings.',
          _ =>
            "You're subscribed via ${planStoreLabel(current.store)}. "
                'Manage it there.',
        };
        final renewal = current.renewalLine;
        return renewal == null ? where : '$where $renewal.';
      }
      if (_isCurrent(_plan)) {
        final renewal = current.renewalLine;
        return renewal == null ? 'Your current plan.' : '$renewal.';
      }
      if (current.switchesInStore) {
        return switchInStoreHint(current);
      }
      final price = _selected?.storeProduct.priceString;
      final per = _plan == PlanType.annual ? 'year' : 'month';
      return [
        if (price != null) 'Renews at $price/$per after the change.',
        '${planStoreLabel(current.store)} applies the change and any proration.',
      ].join(' ');
    }
    final price = _selected?.storeProduct.priceString;
    if (price != null) {
      final per = _plan == PlanType.annual ? 'year' : 'month';
      final trial = _trial;
      if (trial != null) {
        // Google Play's subscription policy asks for the way to cancel here.
        final store = Theme.of(context).platform == TargetPlatform.android
            ? 'Google Play'
            : 'the App Store';
        return '${trial.duration} free, then $price/$per.\n'
            'Cancel in $store.';
      }
      return 'Renews at $price/$per. Cancel anytime.';
    }
    if (_loadingOffer) return 'Loading prices…';
    if (_monthly != null) return 'Choose Monthly, or try Annual again.';
    if (_annual != null) return 'Choose Annual, or try Monthly again.';
    return productsError ?? 'Prices did not load. Try again.';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pricingOnly) return _plans(context, largeText: _large(context));
    final copy = _subscriber
        ? _subscriberCopy
        : _Copy.forTrigger(widget.trigger, ownCountry: widget.ownCountry);
    final large = _large(context);
    // A phone on its side: the art runs under the camera, the controls do not.
    final sides = MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0);
    // Back closes the list first, then the paywall.
    return PopScope(
      canPop: !_allBenefits && !_watching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_watching) _showBenefits(false);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Material(
            color: copy.art.tint,
            child: LayoutBuilder(
              builder: (context, box) {
                final short = box.maxHeight < 720;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: switch (widget.country) {
                        final country?
                            when !_subscriber &&
                                widget.trigger == PaywallTrigger.countrymen =>
                          PaywallFlag(
                            country,
                            ground: copy.art.tint,
                            veiled: large || box.maxHeight < 560,
                          ),
                        _ => PremiumArtBackdrop(
                          copy.art,
                          fadeFrom: large ? .1 : (short ? .2 : .26),
                          fadeTo: large ? .3 : (short ? .42 : .48),
                        ),
                      },
                    ),
                    ExcludeSemantics(
                      excluding: _allBenefits,
                      child: Padding(
                        padding: sides,
                        child: Column(
                          children: [
                            Expanded(
                              child: _pitch(copy, short: short, large: large),
                            ),
                            // Checkout stays pinned, but in a short window (folded
                            // Duo in landscape) with larger text it may not take the
                            // whole sheet: past 70% it scrolls within itself.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: box.maxHeight * .7,
                              ),
                              child: SingleChildScrollView(
                                physics: const ClampingScrollPhysics(),
                                child: _checkout(short: short, large: large),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _topBar(sides, short: short),
                    if (_allBenefits) ..._benefits(copy.art.tint, box),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static bool _large(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 12.5;

  /// Where "Restore" and the close button start: right under the status bar,
  /// and a little off the edge where there is none.
  double get _barTop => math.max(widget.topInset + 2, 8);

  /// The space beside the checkout card. The top bar keeps to the same edges.
  static double _edge({required bool short}) => short ? 12 : 16;

  Widget _topBar(EdgeInsets sides, {required bool short}) => Positioned(
    top: _barTop,
    // The word stands on the edge; the room to tap reaches over it.
    left: sides.left + _edge(short: short) - PremiumTextLink.inset,
    right: sides.right + _edge(short: short),
    child: ExcludeSemantics(
      excluding: _allBenefits,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: _subscriber
                ? const SizedBox.shrink()
                : PremiumTextLink(
                    'Restore',
                    semanticLabel: 'Restore purchases',
                    color: PremiumInk.primary,
                    onTap: _locked ? null : widget.onRestore,
                  ),
          ),
          Semantics(
            button: true,
            label: 'Close',
            child: Material(
              color: const Color(0x99050B11),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _watching ? null : widget.onClose,
                child: const SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.close, size: 19, color: PremiumInk.primary),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Ratings, headline and one sentence, resting on the checkout. They
  /// scroll when larger text needs more than the art leaves.
  Widget _pitch(_Copy copy, {required bool short, required bool large}) =>
      LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          reverse: !large,
          child: PictureOverWords(
            height: box.maxHeight,
            top: _barTop + 48,
            children: [
              LayoutBuilder(
                builder: (context, room) => PaywallPicture(
                  copy.subject,
                  room: room.biggest,
                  players: widget.players,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_subscriber) const StoreRatingsPill(),
                    SizedBox(height: short ? 12 : 14),
                    PremiumHeadline(
                      copy.line1,
                      copy.line2,
                      size: short ? 38 : 50,
                    ),
                    SizedBox(height: short ? 6 : 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 330),
                      child: Text(
                        copy.sub,
                        textAlign: TextAlign.center,
                        style: PremiumInk.text(
                          short ? 14 : 15,
                          height: 1.4,
                          color: PremiumInk.secondary,
                        ),
                      ),
                    ),
                    if (large || (!short && widget.ad == null))
                      PremiumTextLink(
                        'See everything in Premium',
                        chevron: true,
                        onTap: () => _showBenefits(true),
                      ),
                    if (large) _legal(benefits: false),
                    SizedBox(height: short ? 14 : 12),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _checkout({required bool short, required bool large}) {
    final margin = large ? 0.0 : _edge(short: short);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        0,
        margin,
        large ? 0 : (safeBottom > 0 ? safeBottom : 10),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: large ? const Color(0xFF111B25) : PremiumInk.panel,
          borderRadius: large
              ? const BorderRadius.vertical(top: Radius.circular(28))
              : BorderRadius.circular(28),
          border: Border.all(color: PremiumInk.panelEdge),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            short ? 18 : 22,
            14,
            large ? 14 + safeBottom : 0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _plans(context, largeText: large),
              SizedBox(height: short ? 10 : 14),
              _renewal(),
              SizedBox(height: short ? 8 : 12),
              _cta(short: short),
              if (widget.ad case final ad?) ...[
                const SizedBox(height: 4),
                _watchAd(ad),
              ],
              for (final said in [widget.error, widget.ad?.message])
                if (said != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        said,
                        textAlign: TextAlign.center,
                        style: PremiumInk.text(
                          13,
                          height: 1.35,
                          color: const Color(0xFFFFB4A8),
                        ),
                      ),
                    ),
                  ),
              if (_subscriber && widget.onManage != null)
                PremiumTextLink(
                  'Manage subscription',
                  onTap: _locked ? null : widget.onManage,
                ),
              if (!large) _legal(benefits: short || widget.ad != null),
            ],
          ),
        ),
      ),
    );
  }

  Widget _renewal() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 8,
    children: [
      if (_selected != null || _subscriber)
        const Icon(
          Icons.verified_user_outlined,
          size: 16,
          color: Color(0xFF7FDDF9),
        ),
      Flexible(
        child: Text(
          _renewLine,
          textAlign: TextAlign.center,
          style: PremiumInk.text(
            13,
            height: 1.38,
            color: const Color(0xFFE3EEF4),
          ),
        ),
      ),
    ],
  );

  /// The two plans: beside each other, or one above the other when larger
  /// text needs the width.
  Widget _plans(BuildContext context, {required bool largeText}) {
    final cards = [
      for (final p in PlanType.values.reversed) _planCard(p, large: largeText),
    ];
    if (largeText) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: cards,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [for (final card in cards) Expanded(child: card)],
      ),
    );
  }

  Widget _planCard(PlanType p, {required bool large}) {
    final package = _package(p);
    final name = p == PlanType.annual ? 'Annual' : 'Monthly';
    if (package == null) return _missingPlan(name);
    final inactive = _rowInactive(p);
    final on = _plan == p && _plansSelectable && !inactive;
    final tappable = _plansSelectable && !_locked && !_loadingOffer;
    final muted = on ? PremiumInk.onLightMuted : PremiumInk.muted;
    final badge = p == PlanType.annual && !_subscriber ? _saveBadge : null;
    final status = _statusLabel(p);
    final note =
        status ?? (p == PlanType.annual ? _annualPerMonth! : 'Billed monthly');
    return MergeSemantics(
      child: Semantics(
        selected: on,
        button: true,
        enabled: tappable,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            Material(
              color: on ? PremiumInk.primary : const Color(0x0DFFFFFF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: on ? PremiumInk.primary : PremiumInk.outline,
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: tappable ? () => widget.onSelect(p) : null,
                child: Opacity(
                  opacity: inactive ? .72 : 1,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 16, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    name,
                                    style: PremiumInk.text(
                                      13.5,
                                      height: 1.3,
                                      weight: FontWeight.w600,
                                      color: muted,
                                    ),
                                  ),
                                  // Larger text would cover the name from the
                                  // card's edge.
                                  if (badge != null && large) _badge(badge),
                                ],
                              ),
                            ),
                            _radio(on),
                          ],
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                package.storeProduct.priceString,
                                style: PremiumInk.text(
                                  24,
                                  height: 1.25,
                                  weight: FontWeight.w700,
                                  spacing: -.4,
                                  color: on
                                      ? PremiumInk.onLight
                                      : PremiumInk.primary,
                                ),
                              ),
                              Text(
                                p == PlanType.annual ? '/year' : '/month',
                                style: PremiumInk.text(
                                  13,
                                  weight: FontWeight.w500,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          note,
                          style: PremiumInk.text(
                            12.5,
                            height: 1.36,
                            weight: status == null
                                ? FontWeight.w400
                                : FontWeight.w600,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (badge != null && !large)
              Positioned(
                top: -11,
                left: 14,
                child: IgnorePointer(child: _badge(badge)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String label) => DecoratedBox(
    decoration: BoxDecoration(
      color: PremiumInk.accent,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Text(
        label,
        style: PremiumInk.text(
          11.5,
          height: 1.3,
          weight: FontWeight.w700,
          color: PremiumInk.onAccent,
        ),
      ),
    ),
  );

  /// A plan the store did not return: it says so, never a blank price.
  Widget _missingPlan(String name) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: PremiumInk.outline, width: 1.5),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: PremiumInk.text(
              13.5,
              height: 1.3,
              weight: FontWeight.w600,
              color: PremiumInk.muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _loadingOffer ? 'Loading price…' : 'Unavailable now',
            style: PremiumInk.text(13, height: 1.4, color: PremiumInk.muted),
          ),
          if (_loadingOffer)
            const SizedBox(height: 44)
          else
            Transform.translate(
              offset: const Offset(-8, 0),
              child: PremiumTextLink(
                'Try again',
                semanticLabel: 'Try loading $name again',
                onTap: widget.onRetry,
              ),
            ),
        ],
      ),
    ),
  );

  /// A card that cannot be bought: the current plan, one Lifetime includes,
  /// or any card while the subscription is billed elsewhere.
  bool _rowInactive(PlanType p) =>
      _subscriber && (_lifetime || !_plansSelectable || _isCurrent(p));

  String? _statusLabel(PlanType p) => _lifetime
      ? 'Included in Lifetime'
      : _isCurrent(p)
      ? 'Current plan'
      : null;

  Widget _radio(bool on) => Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? const Color(0xFF0A7FA5) : null,
      border: on ? null : Border.all(color: PremiumInk.muted, width: 1.5),
    ),
    child: on
        ? const Icon(Icons.check_rounded, size: 14, color: PremiumInk.primary)
        : null,
  );

  Widget _cta({required bool short}) {
    final height = short ? 50.0 : 54.0;
    Widget inactive(String label) =>
        PremiumButton(label: label, onTap: null, height: height);
    final current = this.current;
    final trial = _trial;
    var label = trial == null
        ? 'Get Premium'
        : 'Start ${trial.adjective} free trial';
    if (current != null) {
      if (current.isLifetime) return inactive('Included in Lifetime');
      if (!current.canSwitch) {
        return inactive(
          current.isSameStore ||
                  current.store == PlanStore.unknown ||
                  current.store == PlanStore.promotional
              ? 'Current plan'
              : current.viaLabel,
        );
      }
      if (!_purchasing && _isCurrent(_plan)) return inactive('Current plan');
      label = switchPlanLabel(_plan);
    }
    if (_selected == null && !_purchasing) {
      return inactive(_loadingOffer ? label : 'Select a plan');
    }
    return PremiumButton(
      label: label,
      height: height,
      busy: _purchasing,
      onTap: _loadingOffer || _watching ? null : widget.onPurchase,
    );
  }

  /// A small gray button that hugs its words: plainly one to press, and no
  /// rival to Get Premium above it.
  Widget _watchAd(PaywallAd ad) => Center(
    heightFactor: 1,
    child: TextButton.icon(
      onPressed: _locked ? null : ad.onWatch,
      style: TextButton.styleFrom(
        foregroundColor: PremiumInk.primary,
        disabledForegroundColor: PremiumInk.muted,
        backgroundColor: const Color(0x1FFFFFFF),
        disabledBackgroundColor: const Color(0x1FFFFFFF),
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.fromLTRB(10, 7, 15, 7),
        shape: const StadiumBorder(),
        // 36 to look at, 48 to press.
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        textStyle: PremiumInk.text(13.5, height: 1.3, weight: FontWeight.w500),
      ),
      icon: ad.watching
          ? const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: PremiumInk.muted,
              ),
            )
          : Icon(
              ad.pending ? Icons.refresh_rounded : Icons.play_arrow_rounded,
              size: 19,
            ),
      label: Text(switch ((ad.watching, ad.pending)) {
        (true, false) => 'Loading ad…',
        (true, true) => 'Confirming…',
        (false, true) => 'Retry confirmation',
        _ => 'Watch an ad for 10 free minutes',
      }, textAlign: TextAlign.center),
    ),
  );

  Widget _legal({required bool benefits}) {
    Widget link(String label, VoidCallback onTap) => PremiumTextLink(
      label,
      size: 12.5,
      weight: FontWeight.w400,
      color: PremiumInk.muted,
      onTap: _locked ? null : onTap,
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: benefits ? 0 : 6,
      children: [
        if (benefits)
          PremiumTextLink(
            'All benefits',
            size: 12.5,
            onTap: () => _showBenefits(true),
          ),
        if (!_subscriber) link('Have a code?', widget.onRedeem),
        link('Privacy', () => widget.onOpenUrl(kPrivacyUrl)),
        link('Terms', () => widget.onOpenUrl(kTermsUrl)),
      ],
    );
  }

  List<Widget> _benefits(Color color, BoxConstraints box) => [
    Positioned.fill(
      child: Semantics(
        label: 'Close list',
        button: true,
        child: GestureDetector(
          onTap: () => _showBenefits(false),
          child: const ColoredBox(color: Color(0x99050B11)),
        ),
      ),
    ),
    Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: box.maxHeight - widget.topInset - 24,
        ),
        child: PremiumBenefitsPanel(
          color: color,
          onClose: () => _showBenefits(false),
        ),
      ),
    ),
  ];
}
