import 'dart:async';
import 'dart:io';

import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/code_version.dart';
import 'package:chessever2/services/forced_update_policy.dart';
import 'package:chessever2/services/launch_prompts.dart';
import 'package:chessever2/services/pending_patch.dart';
import 'package:chessever2/services/phone_update_reminder.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:upgrader/upgrader.dart';

/// Custom upgrade messages for localization support
class CustomUpgraderMessages extends UpgraderMessages {
  @override
  String get title => 'Update Available';

  @override
  String get body =>
      'A new version of ChessEver is available. Update now to get the latest features and improvements.';

  @override
  String get buttonTitleIgnore => 'Skip This Version';

  @override
  String get buttonTitleLater => 'Remind me in 3 days';

  @override
  String get buttonTitleUpdate => 'Update Now';

  @override
  String get prompt => '';

  /// Replace [title] and [body] while the update is mandatory.
  static const requiredTitle = 'Update Required';
  static const requiredBody =
      'This version of ChessEver is no longer supported. '
      'Update to keep using the app.';
}

/// Store updates only. Checks are armed on launch/resume, not every rebuild.
///
/// An update is mandatory when Upgrader's `blocked()` says so (install below
/// `minAppVersion`, which [policySource] sets remotely over the store
/// listing's tag, or a critical flag) or when the store offers a new major
/// version and the policy enforces those. See [requiresMajorUpdate].
///
/// Only the minimum looks at the store build. Everything else looks at what
/// the reader runs ([runningVersion]): a phone patched to the store's version
/// is up to date. An offer also waits, up to
/// [PhoneUpdateReminder.patchWait], for a patch that is on its way.
class CustomUpgradeAlert extends StatefulWidget {
  final Widget child;
  final Upgrader upgrader;
  final GlobalKey<NavigatorState> navigatorKey;
  final PhoneUpdateRouteObserver routeObserver;
  final PhoneUpdateReminder? reminder;
  final bool? enabled;

  /// How long the first automatic check waits once a safe screen (Home) is
  /// up, so the store request and its parsing stay out of the first frames
  /// and the first feed request (M15). A manual check never waits.
  final Duration launchDelay;

  /// Remote rules for mandatory updates. Defaults to
  /// [ForcedUpdatePolicy.fallback], which never touches Firebase.
  final ForcedUpdatePolicySource? policySource;

  /// This Dart code's version ([codeVersion]); tests set their own.
  final String code;

  /// [patchBeingReplaced] of this phone; tests answer themselves.
  final Future<int?> Function()? patchBeingReplaced;

  const CustomUpgradeAlert({
    super.key,
    required this.child,
    required this.upgrader,
    required this.navigatorKey,
    required this.routeObserver,
    this.reminder,
    this.enabled,
    this.policySource,
    this.launchDelay = Duration.zero,
    this.code = codeVersion,
    this.patchBeingReplaced,
  });

  @override
  CustomUpgradeAlertState createState() => CustomUpgradeAlertState();
}

class CustomUpgradeAlertState extends State<CustomUpgradeAlert>
    with WidgetsBindingObserver {
  late final PhoneUpdateReminder _reminder;
  late final ForcedUpdatePolicySource _policySource;
  StreamSubscription<void>? _policyChanges;
  ForcedUpdatePolicy _policy = ForcedUpdatePolicy.fallback;

  /// The open dialog's mandatory flag. Remote Config can flip it while the
  /// dialog is up: on to lock an optional offer, off as an emergency release.
  final _dialogMandatory = ValueNotifier<bool>(false);

  /// The store version the open dialog offers; null while none is open.
  String? _dialogOffered;
  GlassDialogRoute<_UpdateChoice>? _storeRoute;

  /// The required, downloaded patch takes priority even on an unsafe page.
  /// A null result re-arms this offer without recording a dismissal.
  void deferForRequiredPatch() {
    final route = _storeRoute;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  /// A policy change landed mid-check, after that check read the policy.
  bool _policyRecheck = false;

  /// The patch an offer waited for a newer one on: it goes on waiting for the
  /// rest of this session, whatever the updater says next.
  int? _waitedOnPatch;
  int _dialogPolicyRead = 0;
  bool _entryArmed = true;
  Timer? _snoozeTimer;
  bool _manualPending = false;
  bool _busy = false;
  bool _initialized = false;
  bool _scheduled = false;
  int _generation = 0;
  int? _checkedGeneration;

  /// The first automatic check's wait ([CustomUpgradeAlert.launchDelay]):
  /// started on the first safe evaluation, done once it has run out.
  Timer? _launchDelayTimer;
  bool _launchDelayDone = false;

  bool get _enabled =>
      widget.enabled ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _safe => _foreground && widget.routeObserver.isSafe;

  @override
  void initState() {
    super.initState();
    _reminder = widget.reminder ?? PhoneUpdateReminder();
    _policySource =
        widget.policySource ?? const FixedForcedUpdatePolicySource();
    WidgetsBinding.instance.addObserver(this);
    widget.routeObserver.safeToPrompt.addListener(_schedule);
    _listenForPolicyChanges();
    _schedule();
  }

  void _listenForPolicyChanges() {
    if (!_enabled || _policyChanges != null) return;
    try {
      _policyChanges = _policySource.changes.listen(
        (_) => _onPolicyChanged(),
        // A failed Firebase initialization ends the stream. Subscribe again
        // on the next resume, without duplicating a healthy subscription.
        onDone: () => _policyChanges = null,
        onError: (Object _) {
          debugPrint('[ForcedUpdate] Remote Config updates unavailable.');
        },
      );
    } catch (_) {
      debugPrint('[ForcedUpdate] Remote Config updates unavailable.');
    }
  }

  @override
  void dispose() {
    _snoozeTimer?.cancel();
    _launchDelayTimer?.cancel();
    unawaited(_policyChanges?.cancel());
    widget.routeObserver.safeToPrompt.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    widget.upgrader.dispose();
    _dialogMandatory.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _generation++;
    if (state == AppLifecycleState.resumed) {
      _listenForPolicyChanges();
      _entryArmed = true;
      _schedule();
      // An open dialog holds the check, so re-read only the policy for it.
      unawaited(_refreshOpenDialog());
    }
  }

  Future<ForcedUpdatePolicy> _loadPolicy() async {
    try {
      // Remote Config's 10s fetch timeout doesn't cover native initialization.
      return await _policySource.load().timeout(const Duration(seconds: 15));
    } catch (_) {
      return _policy;
    }
  }

  void _applyPolicy(ForcedUpdatePolicy policy) {
    _policy = policy;
    applyMinAppVersion(widget.upgrader, policy);
  }

  String? get _running => runningVersion(
    widget.upgrader.currentInstalledVersion,
    code: widget.code,
  );

  /// Whether a patch on its way holds this offer back. Never the minimum: that
  /// asks for the store build itself.
  Future<bool> _waitsForPatch() async {
    if (widget.upgrader.blocked()) return false;
    final patch =
        _waitedOnPatch ??
        await (widget.patchBeingReplaced ??
            () => patchBeingReplaced(ShorebirdUpdater()))();
    if (patch == null) return false;
    final waits = await _reminder.waitForPatch(
      '${widget.upgrader.currentInstalledVersion}#$patch',
    );
    if (waits) _waitedOnPatch = patch;
    return waits;
  }

  /// Display is still gated on the store offering something newer than the
  /// install ([PhoneUpdateReminder.shouldOffer]), so neither rule can lock
  /// anyone out of the app when there is nothing to install.
  bool _isMandatory(String? offered) =>
      widget.upgrader.blocked() ||
      requiresMajorUpdate(
        installedVersion: _running,
        offeredVersion: offered,
        policy: _policy,
      );

  /// A new minimum, or an emergency release, reaches people already in the
  /// app, not only at launch. The store result is reused, not re-queried.
  void _onPolicyChanged() {
    if (!mounted) return;
    if (_dialogOffered != null) {
      unawaited(_refreshOpenDialog());
    } else if (_busy) {
      // The running check may have read the old policy; run it again after.
      _policyRecheck = true;
    } else {
      _entryArmed = true;
      _schedule();
    }
  }

  Future<void> _refreshOpenDialog() async {
    if (_dialogOffered == null) return;
    final read = ++_dialogPolicyRead;
    // If the choice wins the race, the next check still has to see this
    // minimum. A pending save cannot cancel a newly mandatory update.
    _policyRecheck = true;
    final policy = await _loadPolicy();
    if (!mounted || read != _dialogPolicyRead) return;
    _policyRecheck = false;
    _applyPolicy(policy);
    final offered = _dialogOffered;
    if (offered != null) _dialogMandatory.value = _isMandatory(offered);
  }

  /// Explicit checks bypass the snooze, but still wait for a safe route.
  /// No existing settings/store action is rerouted through an automatic gate.
  void checkForUpdate({bool manual = false}) {
    if (!_busy) _checkedGeneration = null;
    _entryArmed = true;
    _manualPending = _manualPending || manual;
    _schedule();
  }

  void _schedule() {
    if (!mounted || !_enabled || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) unawaited(_evaluate());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _evaluate() async {
    if (!mounted || !_enabled || _busy || !_entryArmed || !_safe) return;
    if (!_launchDelayDone && !_manualPending) {
      if (widget.launchDelay <= Duration.zero) {
        _launchDelayDone = true;
      } else {
        _launchDelayTimer ??= Timer(widget.launchDelay, () {
          _launchDelayDone = true;
          _schedule();
        });
        return;
      }
    }
    final generation = _generation;
    _snoozeTimer?.cancel();
    _busy = true;
    var retry = false;
    try {
      // Fetched in parallel with the store check; a failure keeps the last.
      final policy = _loadPolicy();
      if (_checkedGeneration != generation) {
        final upgrader = widget.upgrader;
        if (!_initialized) {
          await upgrader.initialize();
          // Upgrader registers its lifecycle observer at the end of init.
          if (!mounted) {
            upgrader.dispose();
            return;
          }
          _initialized = true;
        } else {
          await upgrader.updateVersionInfo();
        }
        // Navigation can temporarily make a completed check unsafe to show.
        // Reuse this entry's result on the safe route instead of re-querying.
        _checkedGeneration = generation;
      }
      final loaded = await policy;
      if (!mounted || generation != _generation) return;
      _applyPolicy(loaded);
      final offered = widget.upgrader.currentAppStoreVersion;
      final mandatory = _isMandatory(offered);
      final manual = _manualPending;
      final shouldOffer = await _reminder.shouldOffer(
        installedVersion: versionForOffer(
          widget.upgrader.currentInstalledVersion,
          belowMinimum: widget.upgrader.blocked(),
          code: widget.code,
        ),
        offeredVersion: offered,
        mandatory: mandatory,
        manual: manual,
      );
      final waits = shouldOffer && !manual && await _waitsForPatch();
      if (!mounted || generation != _generation || !_safe) return;
      _entryArmed = false;
      _manualPending = false;
      if (!shouldOffer ||
          waits ||
          offered == null ||
          (!mandatory &&
              !manual &&
              widget.upgrader.alreadyIgnoredThisVersion())) {
        return;
      }
      final navigatorContext = widget.navigatorKey.currentContext;
      if (navigatorContext == null || !navigatorContext.mounted) return;
      final messages = widget.upgrader.determineMessages(navigatorContext);
      final theme = _dialogTheme(context);
      _dialogMandatory.value = mandatory;
      _dialogOffered = offered;
      if (_policyRecheck) {
        // A change landed after this check read the policy. Waiting for the
        // dialog to close would never come if it opened locked.
        _policyRecheck = false;
        unawaited(_refreshOpenDialog());
      }
      final _UpdateChoice? choice;
      try {
        // No fade: the dialog's glass is frosted from its first frame (and
        // iOS's own alert keeps its native blur through the open).
        final route = GlassDialogRoute<_UpdateChoice>(
          context: navigatorContext,
          // A mandatory dialog's PopScope also refuses barrier taps, which
          // covers an optional offer that Remote Config locks while open.
          barrierDismissible: !mandatory,
          builder: (dialogContext) => Theme(
            data: theme,
            child: _PhoneStoreUpdateDialog(
              upgrader: widget.upgrader,
              reminder: _reminder,
              offeredVersion: offered,
              mandatory: _dialogMandatory,
              messages: messages,
            ),
          ),
        );
        _storeRoute = route;
        LaunchPrompts.shown(LaunchPrompt.update);
        choice = await Navigator.of(
          navigatorContext,
          rootNavigator: true,
        ).push(route);
      } finally {
        _storeRoute = null;
        _dialogPolicyRead++;
        _dialogOffered = null;
      }
      // Stack resets and popUntil can clear a prompt before it is seen.
      // Only an explicit choice may start another 72 hours.
      final removed = choice == null;
      if (choice == _UpdateChoice.dismissed) {
        Telemetry.log(TelemetryEvents.updatePromptResolved, {
          'prompt_kind': 'soft',
          'action': 'dismissed',
        });
        await _reminder.snooze(offered);
      }
      // Resumes while a dialog is already open are satisfied by that dialog.
      _entryArmed = removed;
      retry = removed;
      _manualPending = removed && manual;
    } catch (_) {
      // Failure is not an update offer. Retry on the next launch/resume or
      // explicit check, rather than spinning on every navigation/rebuild.
      if (generation == _generation) _entryArmed = false;
    } finally {
      _busy = false;
      // A session can span the deadline without a launch or resume. Recheck
      // the store then, through the same foreground and safe-route gates.
      final remaining = _reminder.remaining;
      if (mounted && remaining != null && remaining > Duration.zero) {
        _snoozeTimer = Timer(remaining, checkForUpdate);
      }
      if (_policyRecheck) {
        _policyRecheck = false;
        _entryArmed = true;
        retry = true;
      }
      if (mounted && _entryArmed && (retry || generation != _generation)) {
        _schedule();
      }
    }
  }

  ThemeData _dialogTheme(BuildContext context) {
    return Theme.of(context).copyWith(
      dialogTheme: DialogThemeData(
        backgroundColor: context.colors.popup,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.sp),
        ),
        titleTextStyle: AppTypography.textXlBold.copyWith(
          color: context.colors.textPrimary,
        ),
        contentTextStyle: AppTypography.textSmRegular.copyWith(
          color: context.colors.textPrimaryMuted,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: context.colors.textPrimary,
          padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 24.w),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12.sp),
          ),
          textStyle: AppTypography.textMdMedium,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: kPrimaryColor,
          foregroundColor: context.colors.textPrimary,
          padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 24.w),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12.sp),
          ),
          textStyle: AppTypography.textMdBold,
          elevation: 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(data: _dialogTheme(context), child: widget.child);
  }
}

/// Null is reserved for navigation that removed the route.
enum _UpdateChoice { later, update, dismissed }

class _PhoneStoreUpdateDialog extends StatefulWidget {
  const _PhoneStoreUpdateDialog({
    required this.upgrader,
    required this.reminder,
    required this.offeredVersion,
    required this.mandatory,
    required this.messages,
  });

  final Upgrader upgrader;
  final PhoneUpdateReminder reminder;
  final String offeredVersion;

  /// Live: Remote Config can lock or release the dialog while it is open.
  final ValueListenable<bool> mandatory;
  final UpgraderMessages messages;

  @override
  State<_PhoneStoreUpdateDialog> createState() =>
      _PhoneStoreUpdateDialogState();
}

class _PhoneStoreUpdateDialogState extends State<_PhoneStoreUpdateDialog> {
  bool _acting = false;
  String? _error;

  void _closeDialog(_UpdateChoice choice) {
    final route = ModalRoute.of<_UpdateChoice>(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop(choice);
    } else {
      // A deep link can push a game while a preference/store future is pending.
      // Remove this exact dialog, never pop the newly opened game above it.
      navigator.removeRoute(route, choice);
    }
  }

  void _logChoice(String action) {
    Telemetry.log(TelemetryEvents.updatePromptResolved, {
      'prompt_kind': widget.mandatory.value ? 'forced' : 'soft',
      'action': action,
    });
  }

  Future<void> _later() async {
    if (_acting || widget.mandatory.value) return;
    _logChoice('later');
    setState(() => _acting = true);
    try {
      final saved = await widget.reminder.snooze(widget.offeredVersion);
      if (!mounted || widget.mandatory.value) return;
      if (saved) {
        _closeDialog(_UpdateChoice.later);
      } else {
        setState(() => _error = 'Could not save reminder. Please try again.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save reminder. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _update() async {
    if (_acting) return;
    _logChoice('accepted');
    setState(() => _acting = true);
    try {
      // Keep Upgrader's existing platform-specific store launch contract.
      await widget.upgrader.sendUserToAppStore();
      if (mounted && !widget.mandatory.value) {
        _closeDialog(_UpdateChoice.update);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open update. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.mandatory,
      builder: (context, mandatory, _) => _buildDialog(context, mandatory),
    );
  }

  Widget _buildDialog(BuildContext context, bool mandatory) {
    final messages = widget.messages;
    final cupertino = !kIsWeb && Platform.isIOS;
    final notes = widget.upgrader.releaseNotes;
    Widget button(String label, VoidCallback action) => cupertino
        ? CupertinoDialogAction(
            onPressed: _acting ? null : action,
            textStyle: AppTypography.textMdMedium.copyWith(
              color: context.colors.accentText,
            ),
            child: Text(label),
          )
        : TextButton(onPressed: _acting ? null : action, child: Text(label));
    final title = Text(
      mandatory ? CustomUpgraderMessages.requiredTitle : messages.title,
      key: const Key('upgrader.dialog.title'),
    );
    final content = SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mandatory
                ? CustomUpgraderMessages.requiredBody
                : widget.upgrader.body(messages),
          ),
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 15),
            Text(messages.message(UpgraderMessage.releaseNotes) ?? ''),
            Text(notes),
          ],
          if (_error != null) ...[const SizedBox(height: 12), Text(_error!)],
        ],
      ),
    );
    final actions = [
      if (!mandatory) button(messages.buttonTitleLater, _later),
      button(messages.buttonTitleUpdate, _update),
    ];
    return PopScope<_UpdateChoice>(
      // Back and barrier taps use maybePop. Give them an explicit result
      // so a programmatic pop or route removal cannot silently snooze.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !widget.mandatory.value && !_acting) {
          _closeDialog(_UpdateChoice.dismissed);
        }
      },
      child: cupertino
          // iOS keeps its native alert: it is already the system's own
          // frosted glass.
          ? CupertinoAlertDialog(
              title: title,
              content: content,
              actions: actions,
            )
          : _glassAlert(
              context,
              AlertDialog(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                shadowColor: Colors.transparent,
                elevation: 0,
                title: title,
                content: content,
                actions: actions,
              ),
            ),
    );
  }

  /// [dialog] on the popups' glass, cut to the dialog theme's own surface
  /// and corner.
  Widget _glassAlert(BuildContext context, AlertDialog dialog) {
    final theme = DialogTheme.of(context);
    final shape = theme.shape;
    return GlassAlertFrame(
      tone: theme.backgroundColor ?? context.colors.popup,
      borderRadius: shape is RoundedRectangleBorder
          ? shape.borderRadius.resolve(Directionality.of(context))
          : BorderRadius.circular(28),
      child: dialog,
    );
  }
}
