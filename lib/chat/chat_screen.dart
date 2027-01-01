import 'dart:async';

import 'package:chessever2/chat/chat_assistant_bubble.dart';

import 'package:chessever2/chat/botvinnik_inbox_section.dart';

import 'package:chessever2/chat/botvinnik_icon.dart';
import 'package:chessever2/chat/chat_api.dart';
import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart'
    show authStateProvider;
import 'package:chessever2/services/app_package_info.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/dismiss_keyboard.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/press_spring.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

Uri? safeChatSourceUri(String? href) {
  if (href == null) return null;
  final uri = Uri.tryParse(href.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri;
}

/// The tablet side panel's slide: a smooth spring, sampled as a curve for
/// the route's transition animation (house rule: springs, not easings).
final Curve _panelCurve = const CupertinoMotion.smooth().toCurve;

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({this.screenContext, this.embedded = false, super.key});

  /// Botvinnik as the home bar's tab: nothing to close (a new chat sits where
  /// the close button would), and the home shell lifts the page over the
  /// keyboard, so this page does not lift it again.
  final bool embedded;

  final ChatScreenContext? screenContext;

  static Future<void> show(
    BuildContext context, {
    ChatScreenContext? screenContext,
  }) async {
    Widget buildChatScreen() => ChatScreen(screenContext: screenContext);
    Telemetry.log(TelemetryEvents.botvinnikOpened, {
      'source': botvinnikTelemetrySource(screenContext?.screen),
      'has_board_context': screenContext?.gameId != null,
    });

    final width = MediaQuery.sizeOf(context).width;
    final light = context.isLightTheme;
    final colors = context.colors;
    if (width < 700) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => buildChatScreen()));
      return;
    }
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Botvinnik',
      barrierColor: light ? colors.scrim : Colors.black38,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerRight,
          child: SafeArea(
            child: Material(
              // A 20dp black elevation smears a grey cloud across paper; in
              // light the scrim and a hairline edge separate the panel.
              elevation: light ? 0 : 20,
              shape: light
                  ? Border(left: BorderSide(color: colors.divider))
                  : null,
              child: SizedBox(
                width: 520,
                height: double.infinity,
                child: buildChatScreen(),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: _panelCurve)),
          child: child,
        );
      },
    );
  }

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final ChatApi _api = ChatApi();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  List<ChatConversation> _conversations = const [];
  List<ChatMessage> _messages = const [];
  ChatConversation? _selected;
  String? _error;
  bool _loading = true;
  bool _sending = false;
  bool _upgradeOpen = false;
  bool _drawerOpen = false;
  final Set<String> _feedbackPending = {};
  String? _appVersion;
  String? _buildNumber;

  /// The account whose chats this page holds: its user id, null for a guest.
  /// The Botvinnik tab outlives a sign-in made in place (the auth sheet, the
  /// guest prompt), so it reloads when the signed-in account stops matching.
  String? _account;
  BotvinnikSession? _session;
  int _loadGeneration = 0;

  Locale get _locale => Localizations.localeOf(context);

  static String? _signedInAccount() {
    final auth = Supabase.instance.client.auth;
    final user = auth.currentUser;
    if (user == null || user.isAnonymous || auth.currentSession == null) {
      return null;
    }
    return user.id;
  }

  /// Loads the signed-in account's chats unless they are already on screen
  /// or on their way.
  void _followAccount() {
    if (_signedInAccount() != _account) unawaited(_load());
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadClientMetadata());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Home keeps this tab alive out of sight, on the same route as the tab
    // in view. An open chats drawer holds a Back entry on that route, so the
    // next Back there would only close a drawer nobody can see. Out of sight,
    // the drawer closes.
    if (TickerMode.valuesOf(context).enabled || widget.embedded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (TickerMode.valuesOf(context).enabled) {
          _followConversation();
        } else {
          _closeDrawer();
        }
      });
    }
  }

  Future<void> _loadClientMetadata() async {
    try {
      final packageInfo = await appPackageInfo();
      _appVersion = packageInfo.version;
      _buildNumber = packageInfo.buildNumber;
    } catch (_) {
      // Platform and form factor are still sent when version lookup is absent.
    }
  }

  @override
  void dispose() {
    _api.close();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final account = _signedInAccount();
    if (_account != account) {
      _account = account;
      _conversations = const [];
      _messages = const [];
      _selected = null;
      _sending = false;
      _feedbackPending.clear();
      _controller.clear();
    }
    if (account == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final session = ref.read(botvinnikSessionProvider);
    _session = session;
    try {
      final conversations = await _api.conversations();
      if (!mounted || generation != _loadGeneration) return;
      final selected =
          chatConversationForOpen(conversations, session.conversationId) ??
          ChatConversation.draft(locale: _locale.toLanguageTag());
      final messages = selected.isDraft
          ? const <ChatMessage>[]
          : await _api.messages(selected.id);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _conversations = conversations;
        _selected = selected;
        _messages = messages;
      });
      if (selected.isDraft &&
          session.conversationId != null &&
          session == ref.read(botvinnikSessionProvider)) {
        _rememberConversation(selected);
      }
    } on ChatApiException catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
        _scrollToEnd(animate: false);
      }
    }
  }

  void _rememberConversation(
    ChatConversation conversation, {
    bool messagesUpdated = false,
  }) {
    if (_account == null || _signedInAccount() != _account) return;
    final session = ref.read(botvinnikSessionProvider);
    final id = conversation.isDraft ? null : conversation.id;
    if (session.conversationId == id && !messagesUpdated) return;
    final next = (conversationId: id, revision: session.revision + 1);
    _session = next;
    ref.read(botvinnikSessionProvider.notifier).state = next;
  }

  void _followConversation() {
    if (!_sending &&
        _account != null &&
        _signedInAccount() == _account &&
        TickerMode.valuesOf(context).enabled &&
        _session != ref.read(botvinnikSessionProvider)) {
      unawaited(_load());
    }
  }

  Future<void> _newConversation() async {
    if (_loading || _sending) return;
    _loadGeneration++;
    final conversation = ChatConversation.draft(
      locale: _locale.toLanguageTag(),
    );
    _controller.clear();
    setState(() {
      _selected = conversation;
      _messages = const [];
      _error = null;
    });
    _rememberConversation(conversation);
    _closeDrawer();
  }

  /// Closes the conversations drawer if it is open. Never a route pop: in
  /// the home tab that would pop Home itself.
  void _closeDrawer() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) scaffold.closeDrawer();
  }

  Future<void> _select(ChatConversation conversation) async {
    if (_loading || _sending) return;
    final generation = ++_loadGeneration;
    try {
      final messages = conversation.isDraft
          ? const <ChatMessage>[]
          : await _api.messages(conversation.id);
      if (!mounted || generation != _loadGeneration || _sending) return;
      setState(() {
        _selected = conversation;
        _messages = messages;
        _error = null;
      });
      _rememberConversation(conversation);
      _scrollToEnd(animate: false);
      _closeDrawer();
    } on ChatApiException catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = error.message);
      }
    }
  }

  Future<void> _delete(ChatConversation conversation) async {
    if (_loading || _sending) return;
    final account = _account;
    try {
      if (!conversation.isDraft) {
        await _api.deleteConversation(conversation.id);
      }
      if (!mounted || _account != account) return;
      final remaining = _conversations
          .where((item) => item.id != conversation.id)
          .toList();
      setState(() => _conversations = remaining);
      if (_selected?.id == conversation.id) {
        if (remaining.isEmpty) {
          await _newConversation();
        } else {
          await _select(remaining.first);
        }
      }
    } on ChatApiException catch (error) {
      if (mounted && _account == account) {
        setState(() => _error = error.message);
      }
    }
  }

  Future<void> _send({String method = 'button'}) async {
    final user = ref.read(currentUserProvider);
    final quota = ref.read(botvinnikQuotaProvider).valueOrNull;
    final access = chatComposerAccess(
      isSignedIn: user != null && !user.isAnonymous,
      quota: quota,
    );
    if (access == ChatComposerAccess.signedOut) {
      unawaited(_showLogin());
      return;
    }
    if (access == ChatComposerAccess.exhausted) {
      return;
    }
    if (access == ChatComposerAccess.upgradeRequired) {
      unawaited(_showUpgrade());
      return;
    }
    final content = _controller.text.trim();
    if (content.isEmpty || _loading || _sending) return;
    // The chats could not be loaded: they come first, or this would start a
    // new one beside the one that was open. It says so when they still cannot.
    if (_selected == null) await _load();
    if (!mounted || _sending) return;
    var selected = _selected;
    if (selected == null) return;
    final generation = ++_loadGeneration;
    Telemetry.log(TelemetryEvents.botvinnikMessageSent, {
      'conversation_turn':
          _messages.where((message) => message.role == 'user').length + 1,
      'has_board_context': widget.screenContext?.gameId != null,
      'method': method,
      'is_new_conversation': selected.isDraft,
    });
    _controller.clear();
    final localUser = ChatMessage(
      id: 'local-user-${DateTime.now().microsecondsSinceEpoch}',
      role: 'user',
      content: content,
    );
    final localAssistant = ChatMessage(
      id: 'local-assistant-${DateTime.now().microsecondsSinceEpoch}',
      role: 'assistant',
      content: '',
    );
    setState(() {
      _sending = true;
      _error = null;
      _messages = [..._messages, localUser, localAssistant];
    });
    _scrollToEnd();
    try {
      if (selected.isDraft) {
        final draftId = selected.id;
        final persisted = await _api.createConversation(
          locale: _locale.toLanguageTag(),
          title: chatTitleFromQuestion(content),
        );
        selected = persisted;
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _conversations = [
            persisted,
            ..._conversations.where(
              (item) => item.id != draftId && item.id != persisted.id,
            ),
          ];
          _selected = persisted;
        });
        _rememberConversation(persisted);
      }
      final viewport = MediaQuery.sizeOf(context);
      await for (final event in _api.send(
        conversationId: selected.id,
        content: content,
        locale: _locale.toLanguageTag(),
        timezone: DateTime.now().timeZoneName,
        clientContext: ChatClientContext.current(
          viewportWidth: viewport.width,
          shortestSide: viewport.shortestSide,
          appVersion: _appVersion,
          buildNumber: _buildNumber,
        ),
        screenContext: widget.screenContext,
      )) {
        if (!mounted || generation != _loadGeneration) return;
        final messages = [..._messages];
        final assistant = messages.last;
        switch (event.type) {
          case 'start':
            _useQuestionAsTitle(selected.id, content);
            _readQuota(event.data);
            break;
          case 'done':
            _readQuota(event.data);
            break;
          case 'delta':
            messages[messages.length - 1] = assistant.copyWith(
              content:
                  '${assistant.content}${event.data['text'] as String? ?? ''}',
            );
            break;
          case 'references':
            final raw = event.data['references'] as List<dynamic>? ?? const [];
            messages[messages.length - 1] = assistant.copyWith(
              references: raw
                  .whereType<Map<String, dynamic>>()
                  .map(ChatReference.fromJson)
                  .toList(),
            );
            break;
          case 'error':
            throw ChatApiException(
              event.data['message'] as String? ?? 'Unable to answer right now',
            );
          default:
            break;
        }
        setState(() => _messages = messages);
        _scrollToEnd();
      }
      final refreshed = await _api.messages(selected.id);
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _messages = refreshed);
      if (_session == ref.read(botvinnikSessionProvider)) {
        _rememberConversation(selected, messagesUpdated: true);
      }
    } on ChatApiException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      if (error.quota != null) {
        ref.read(botvinnikQuotaProvider.notifier).setQuota(error.quota!);
      } else {
        unawaited(ref.read(botvinnikQuotaProvider.notifier).refresh());
      }
      // The worker turned the send away for want of Premium: the quota was
      // not loaded, or had gone stale, when the guard above ran. Nothing was
      // stored, so the message goes back into the composer and the popup the
      // guard would have shown opens. Text typed since the send is left
      // alone: the refused message keeps its bubble instead.
      final upgradeRequired =
          chatComposerAccess(isSignedIn: true, quota: error.quota) ==
          ChatComposerAccess.upgradeRequired;
      final restore = upgradeRequired && _controller.text.isEmpty;
      setState(() {
        _error = error.quota != null && error.quota!.remaining <= 0
            ? null
            : error.message;
        if (restore) {
          _messages = [
            for (final message in _messages)
              if (message.id != localUser.id && message.id != localAssistant.id)
                message,
          ];
        } else if (_messages.isNotEmpty && _messages.last.content.isEmpty) {
          _messages = _messages.sublist(0, _messages.length - 1);
        }
      });
      if (restore) {
        _controller.value = TextEditingValue(
          text: content,
          selection: TextSelection.collapsed(offset: content.length),
        );
      }
      if (upgradeRequired) unawaited(_showUpgrade(resend: restore));
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _sending = false);
        _followConversation();
      }
    }
  }

  Future<void> _setFeedback(ChatMessage message, String feedback) async {
    final selected = _selected;
    if (selected == null ||
        message.id.startsWith('local-') ||
        _feedbackPending.contains(message.id)) {
      return;
    }

    final nextFeedback = message.feedback == feedback ? null : feedback;
    final previousFeedback = message.feedback;
    Telemetry.log(TelemetryEvents.botvinnikResponseRated, {
      'rating': switch (nextFeedback) {
        'like' => 'up',
        'dislike' => 'down',
        _ => 'cleared',
      },
    });
    setState(() {
      _feedbackPending.add(message.id);
      _messages = _messages
          .map(
            (item) =>
                item.id == message.id ? item.withFeedback(nextFeedback) : item,
          )
          .toList();
    });

    try {
      final updated = await _api.setMessageFeedback(
        conversationId: selected.id,
        messageId: message.id,
        feedback: nextFeedback,
      );
      if (!mounted || _selected?.id != selected.id) return;
      setState(() {
        _messages = _messages
            .map((item) => item.id == updated.id ? updated : item)
            .toList();
      });
    } on ChatApiException catch (error) {
      if (!mounted || _selected?.id != selected.id) return;
      setState(() {
        _error = error.message;
        _messages = _messages
            .map(
              (item) => item.id == message.id
                  ? item.withFeedback(previousFeedback)
                  : item,
            )
            .toList();
      });
    } finally {
      if (mounted) setState(() => _feedbackPending.remove(message.id));
    }
  }

  void _sendSuggestion(String suggestion) {
    _controller.text = suggestion;
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    unawaited(_send(method: 'suggestion'));
  }

  Future<void> _showLogin() async {
    final signedIn = await showAuthUpgradeSheet(
      context: context,
      title: 'Sign in to use Botvinnik',
      message: 'Sign in or create an account to start chatting.',
      dismissLabel: 'Not now',
    );
    if (!mounted || !signedIn) return;
    setState(() => _error = null);
    await ref.read(botvinnikQuotaProvider.notifier).refresh();
    // The auth listener in build may have started this load already.
    if (mounted) _followAccount();
  }

  /// Opens the Premium popup. [resend] sends what is in the composer once the
  /// viewer is entitled; it is false when that text is not the message the
  /// popup interrupted.
  Future<void> _showUpgrade({bool resend = true}) async {
    // The paywall checks the store before its sheet appears, long enough for
    // a second tap on send to stack another one.
    if (_upgradeOpen) return;
    _upgradeOpen = true;
    try {
      // onEntitled rather than the returned bool: it holds the resend below
      // until a purchase celebration has closed.
      var entitled = false;
      await showPremiumPaywallSheet(
        context: context,
        onEntitled: () => entitled = true,
      );
      if (!mounted) return;
      await ref.read(botvinnikQuotaProvider.notifier).refresh();
      if (!mounted || !entitled) return;
      final quota = ref.read(botvinnikQuotaProvider).valueOrNull;
      if (chatComposerAccess(isSignedIn: true, quota: quota) ==
          ChatComposerAccess.upgradeRequired) {
        // The app counts the viewer as entitled before the worker does (a
        // purchase it has not heard of yet). An entitled viewer gets no
        // popup, so say why the message did not go.
        showAppSnack(
          context,
          'Premium is still being confirmed. Try again in a moment.',
        );
        return;
      }
      // Send the message the popup interrupted, still in the composer. Only
      // once the worker reports the unlocked allowance: a send it would turn
      // away comes straight back here.
      if (resend && quota != null && quota.remaining > 0) {
        unawaited(_send(method: 'resend'));
      }
    } finally {
      _upgradeOpen = false;
    }
  }

  void _readQuota(Map<String, dynamic> data) {
    final quota = data['quota'] as Map<String, dynamic>?;
    if (quota == null) return;
    ref
        .read(botvinnikQuotaProvider.notifier)
        .setQuota(ChatQuotaStatus.fromJson(quota));
  }

  void _useQuestionAsTitle(String conversationId, String question) {
    final index = _conversations.indexWhere(
      (conversation) => conversation.id == conversationId,
    );
    if (index == -1 || _conversations[index].title != 'New chat') return;

    final renamed = _conversations[index].copyWith(
      title: chatTitleFromQuestion(question),
    );
    final conversations = [..._conversations];
    conversations[index] = renamed;
    _conversations = conversations;
    if (_selected?.id == conversationId) _selected = renamed;
  }

  void _scrollToEnd({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_messages.isEmpty || !_scrollController.hasClients) return;
      final end = _scrollController.position.maxScrollExtent;
      if (!animate) {
        _scrollController.jumpTo(end);
        return;
      }
      unawaited(
        _scrollController.animateTo(
          end,
          duration: const Duration(milliseconds: 220),
          curve: _panelCurve,
        ),
      );
    });
  }

  void _openReference(ChatReference reference) {
    if (reference.id.isEmpty) return;
    if (reference.type == 'game') {
      DeepLinkService.instance.openGameFromApp(reference.id);
      return;
    }
    if (reference.type == 'round') {
      DeepLinkService.instance.openEventFromApp(
        roundId: reference.id,
        tourId: reference.tourId,
      );
      return;
    }
    if (reference.type == 'event') {
      DeepLinkService.instance.openEventFromApp(eventId: reference.id);
      return;
    }
    if (reference.type == 'tournament') {
      DeepLinkService.instance.openEventFromApp(tourId: reference.id);
      return;
    }
    if (reference.type == 'player') {
      final fideId = int.tryParse(reference.id);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerProfileScreen(
            fideId: fideId,
            playerName: reference.label,
            title: reference.title,
            federation: reference.federation,
            rating: reference.rating,
          ),
        ),
      );
      return;
    }
    if (reference.type == 'opening' &&
        RegExp(r'^[A-E][0-9]{2}$').hasMatch(reference.id.toUpperCase())) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SmartEventScreen(
            request: SmartEventRequest.forOpening(
              GameEcoFilter.forCode(reference.id),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final quota = ref.watch(botvinnikQuotaProvider);
    final user = ref.watch(currentUserProvider);
    final composerAccess = chatComposerAccess(
      isSignedIn: user != null && !user.isAnonymous,
      quota: quota.valueOrNull,
    );
    // Keyed on anonymity as well as id: a guest upgraded in place keeps its
    // id, and [currentUserProvider] compares users by id alone.
    ref.listen(
      authStateProvider.select((auth) {
        final user = auth.valueOrNull?.user;
        return (id: user?.id, guest: user?.isAnonymous);
      }),
      (_, _) => _followAccount(),
    );
    ref.listen(botvinnikSessionProvider, (_, _) => _followConversation());
    // Out of sight (the home tab kept alive behind another), nothing on the
    // timeline is being read.
    final inView = TickerMode.valuesOf(context).enabled;
    // As the home bar's tab, Botvinnik wears the bar every root wears: the
    // same inset, height, gutter and centre line, its name set as every
    // root's is, the chats on the start gutter and a new chat on the end
    // one. The bar and the status bar's strip stand on the ground every
    // root's bar stands on, so switching tabs never changes their colour;
    // the conversation's own surface takes over under it without a line
    // ([_ConversationGround]).
    final surface = Theme.of(context).colorScheme.surface;
    final ground = widget.embedded ? context.colors.background : surface;
    return Scaffold(
      key: _scaffoldKey,
      resizeToAvoidBottomInset: !widget.embedded,
      backgroundColor: widget.embedded ? ground : null,
      onDrawerChanged: (open) => setState(() => _drawerOpen = open),
      drawer: _ConversationDrawer(
        conversations: _conversations,
        selectedId: _selected?.id,
        onNew: _newConversation,
        onSelect: _select,
        onDelete: _delete,
      ),
      appBar: widget.embedded
          ? null
          : AppBar(
              toolbarHeight: 72,
              surfaceTintColor: Colors.transparent,
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              leading: IconButton(
                tooltip: 'Chats',
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              titleSpacing: 4,
              // The name alone carries the title; "Beta" rides in the
              // subtitle so the title never truncates at 360dp with a 1.3x
              // text scale.
              title: const Row(
                children: [
                  BotvinnikIcon(size: 40),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Botvinnik',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: 1),
                        Row(
                          children: [
                            _OnlineDot(),
                            SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                'Beta · Chess assistant',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
      body: ColoredBox(
        color: ground,
        child: Column(
          children: [
            if (widget.embedded)
              _BotvinnikBar(
                onChats: () => _scaffoldKey.currentState?.openDrawer(),
                onNewChat: _loading || _sending ? null : _newConversation,
              ),
            if (_error != null)
              MaterialBanner(
                content: Text(_error!),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _error = null),
                    child: const Text('Dismiss'),
                  ),
                ],
              ),
            Expanded(
              child: _ConversationGround(
                handOff: widget.embedded,
                child: BotvinnikInboxTimeline(
                  exposed: inView && !_drawerOpen,
                  scrollController: _scrollController,
                  emptyState: _loading
                      ? Center(
                          child: CircularProgressIndicator(
                            color: context.colors.accentText,
                          ),
                        )
                      : _EmptyChat(
                          embedded: widget.embedded,
                          suggestions: chatSuggestionsForScreen(
                            widget.screenContext?.screen,
                          ),
                          isTournamentContext:
                              widget.screenContext?.screen == 'tournament' ||
                              widget.screenContext?.screen == 'event',
                          onSuggestionPressed: _sendSuggestion,
                        ),
                  conversationItemCount: _loading ? 0 : _messages.length,
                  conversationItemBuilder: (context, index) =>
                      ChatMessageBubble(
                        key: ValueKey(_messages[index].id),
                        message: _messages[index],
                        isStreaming: _sending && index == _messages.length - 1,
                        feedbackPending: _feedbackPending.contains(
                          _messages[index].id,
                        ),
                        onReferencePressed: _openReference,
                        onFeedbackPressed: _setFeedback,
                      ),
                ),
              ),
            ),
            switch (composerAccess) {
              ChatComposerAccess.signedOut => _ChatLoginGate(
                onSignIn: _showLogin,
              ),
              ChatComposerAccess.exhausted => const _ChatDailyLimitNotice(),
              // An account with no allowance keeps the composer: _send opens
              // the Premium popup when the message is sent.
              ChatComposerAccess.upgradeRequired ||
              ChatComposerAccess.enabled => ChatComposer(
                controller: _controller,
                sending: _sending,
                onSend: _send,
              ),
            },
          ],
        ),
      ),
    );
  }
}

/// Botvinnik's bar as a home tab: the chats on the start gutter, the name
/// centred as every root's is, a new chat on the end gutter.
class _BotvinnikBar extends StatelessWidget {
  const _BotvinnikBar({required this.onChats, required this.onNewChat});

  final VoidCallback onChats;

  /// Null while an answer is still coming in.
  final VoidCallback? onNewChat;

  @override
  Widget build(BuildContext context) {
    return HomeTopBarFrame(
      child: HomeTopBarTitleRow(
        leading: _BarGlyphButton(
          tooltip: 'Chats',
          icon: Icons.menu_rounded,
          onTap: onChats,
        ),
        title: const HomeTopBarTitle('Botvinnik'),
        trailing: [
          _BarGlyphButton(
            key: const ValueKey('botvinnik_new_chat'),
            tooltip: 'New chat',
            icon: Icons.edit_note_rounded,
            onTap: onNewChat,
          ),
        ],
      ),
    );
  }
}

/// The conversation's ground: the chat's surface, under the timeline.
///
/// With [handOff] (Botvinnik as a home tab) its top takes over from the
/// root's ground the bar stands on, over [extent] and eased at both ends,
/// so the bar and the conversation meet without a line and with no edge
/// where the hand-off ends. It lies under the timeline: rows scroll over
/// it, never under it.
class _ConversationGround extends StatelessWidget {
  const _ConversationGround({required this.handOff, required this.child});

  final bool handOff;
  final Widget child;

  /// How far below the bar the root's ground has become the surface.
  static const double extent = 48;

  /// Stops along the hand-off: enough that the easing reads as one curve.
  static const int _steps = 12;

  @override
  Widget build(BuildContext context) {
    if (!handOff) return child;
    final from = context.colors.background;
    final to = Theme.of(context).colorScheme.surface;
    // Smoothstep: no slope at either end, so neither end shows as a line.
    double ease(double t) => t * t * (3 - 2 * t);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: to),
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: extent,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    for (var i = 0; i <= _steps; i++)
                      Color.lerp(from, to, ease(i / _steps))!,
                  ],
                  stops: [for (var i = 0; i <= _steps; i++) i / _steps],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// A bare glyph on the bar, in a target as tall as the bar's controls: no
/// tile behind it, the app's press under the finger.
class _BarGlyphButton extends StatelessWidget {
  const _BarGlyphButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tap = onTap;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: tap != null,
        label: tooltip,
        onTap: tap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap == null
              ? null
              : () {
                  HapticFeedbackService.buttonPress();
                  tap();
                },
          child: PressSpring(
            pressedScale: 0.9,
            child: SizedBox(
              width: 44,
              height: HomeTopBarMetrics.controlExtent,
              child: Center(
                child: Icon(
                  icon,
                  size: 24,
                  color: tap == null ? colors.textTertiary : colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum ChatComposerAccess { signedOut, enabled, upgradeRequired, exhausted }

ChatComposerAccess chatComposerAccess({
  required bool isSignedIn,
  required ChatQuotaStatus? quota,
}) {
  if (!isSignedIn) return ChatComposerAccess.signedOut;
  if (quota != null && quota.remaining <= 0) {
    if (!quota.isPremium && quota.limit <= 0) {
      return ChatComposerAccess.upgradeRequired;
    }
    return ChatComposerAccess.exhausted;
  }
  return ChatComposerAccess.enabled;
}

ChatConversation? chatConversationForOpen(
  List<ChatConversation> conversations,
  String? activeId,
) {
  if (activeId == null) return null;
  for (final conversation in conversations) {
    if (conversation.id == activeId) return conversation;
  }
  return null;
}

String normalizeChatMarkdown(String source) {
  final breakTag = RegExp(r'<br\s*/?>', caseSensitive: false);
  return source
      .split('\n')
      .map((line) {
        if (!breakTag.hasMatch(line)) return line;
        final trimmed = line.trim();
        final isTableRow = trimmed.startsWith('|') && trimmed.endsWith('|');
        return line.replaceAll(breakTag, isTableRow ? '; ' : '\n');
      })
      .join('\n');
}

class IntegratedChatReferences {
  const IntegratedChatReferences({
    required this.markdown,
    required this.linkedReferences,
  });

  final String markdown;
  final List<ChatReference> linkedReferences;
}

List<(int, int)> _markdownProtectedRanges(String source) {
  final patterns = [
    RegExp(r'```[\s\S]*?```'),
    RegExp(r'`[^`\n]*`'),
    RegExp(r'!?\[[^\]]*\]\([^\n)]*\)'),
  ];
  return [
    for (final pattern in patterns)
      for (final match in pattern.allMatches(source)) (match.start, match.end),
  ];
}

String _chatReferenceHref(ChatReference reference) => Uri(
  scheme: 'chessever',
  host: 'reference',
  queryParameters: {'type': reference.type, 'id': reference.id},
).toString();

ChatReference? chatReferenceForHref(
  String? href,
  List<ChatReference> references,
) {
  if (href == null) return null;
  final uri = Uri.tryParse(href);
  if (uri == null || uri.scheme != 'chessever' || uri.host != 'reference') {
    return null;
  }
  final type = uri.queryParameters['type'];
  final id = uri.queryParameters['id'];
  for (final reference in references) {
    if (reference.type == type && reference.id == id) return reference;
  }
  return null;
}

List<String> _chatReferenceAliases(ChatReference reference) {
  final label = reference.label.trim();
  final aliases = <String>{if (label.isNotEmpty) label};
  if (reference.type == 'player' && label.contains(',')) {
    final parts = label.split(',').map((part) => part.trim()).toList();
    final familyName = parts.removeAt(0);
    if (familyName.isNotEmpty &&
        parts.isNotEmpty &&
        parts.every((part) => part.isNotEmpty)) {
      aliases.add('${parts.join(' ')} $familyName');
      aliases.add('$familyName ${parts.join(' ')}');
    }
  }
  if (reference.type == 'game') {
    final players = label.split(
      RegExp(r'\s+(?:vs\.?|[-–—])\s+', caseSensitive: false),
    );
    if (players.length == 2 && players.every((player) => player.isNotEmpty)) {
      for (final separator in [' vs ', ' - ', ' – ', ' — ']) {
        aliases.add('${players[0]}$separator${players[1]}');
      }
    }
  }
  return aliases.toList()
    ..sort((left, right) => right.length.compareTo(left.length));
}

const _chatReferenceApostrophes = "'’ʼ";
const _chatReferenceHyphens = '-‐‑‒–—';
const _chatReferenceLatinVariants = <String, String>{
  'a': 'aàáâãäåāăąǎ',
  'c': 'cçćĉċč',
  'd': 'dďđ',
  'e': 'eèéêëēĕėęě',
  'g': 'gĝğġģ',
  'h': 'hĥħ',
  'i': 'iìíîïĩīĭįı',
  'j': 'jĵ',
  'k': 'kķ',
  'l': 'lĺļľŀł',
  'n': 'nñńņňŋ',
  'o': 'oòóôõöøōŏőǒ',
  'r': 'rŕŗř',
  's': 'sśŝşšș',
  't': 'tţťŧț',
  'u': 'uùúûüũūŭůűųǔ',
  'w': 'wŵ',
  'y': 'yýÿŷ',
  'z': 'zźżž',
};
final _chatReferenceWordCharacter = RegExp(r'[A-Za-z0-9À-ÖØ-öø-ÿĀ-ž]');

bool _isChatReferenceWordCharacter(String character) =>
    _chatReferenceWordCharacter.hasMatch(character);

bool _isChatReferenceUppercaseInitial(String character) =>
    _isChatReferenceWordCharacter(character) &&
    character.toUpperCase() == character &&
    character.toLowerCase() != character;

String _chatReferenceLetterPattern(String character) {
  final lower = character.toLowerCase();
  for (final entry in _chatReferenceLatinVariants.entries) {
    if (entry.value.contains(lower)) return '[${entry.value}]';
  }
  return RegExp.escape(character);
}

String _chatReferenceAliasPattern(String alias) {
  final characters = alias.split('');
  final pattern = StringBuffer();
  for (var index = 0; index < characters.length; index++) {
    final character = characters[index];
    if (_chatReferenceApostrophes.contains(character)) continue;
    if (RegExp(r'\s').hasMatch(character) ||
        _chatReferenceHyphens.contains(character)) {
      while (index + 1 < characters.length &&
          (RegExp(r'\s').hasMatch(characters[index + 1]) ||
              _chatReferenceHyphens.contains(characters[index + 1]))) {
        index++;
      }
      pattern.write(r'(?:[\s\u00A0]+|[\s\u00A0]*[-‐‑‒–—][\s\u00A0]*)');
      continue;
    }
    if (character == '.') {
      pattern.write(r'\.?');
      continue;
    }
    pattern.write(_chatReferenceLetterPattern(character));
    if (_isChatReferenceWordCharacter(character)) {
      pattern.write(r'[\u0300-\u036f]*');
    }
    var nextIndex = index + 1;
    while (nextIndex < characters.length &&
        _chatReferenceApostrophes.contains(characters[nextIndex])) {
      nextIndex++;
    }
    if (nextIndex < characters.length &&
        _isChatReferenceWordCharacter(character) &&
        _isChatReferenceWordCharacter(characters[nextIndex])) {
      if (_isChatReferenceUppercaseInitial(character) &&
          _isChatReferenceUppercaseInitial(characters[nextIndex])) {
        pattern.write(r"[.'’ʼ\s\u00A0]*");
      } else {
        pattern.write(r"['’ʼ]?");
      }
    }
  }
  return pattern.toString();
}

bool _hasChatReferenceWordBoundaries(String source, RegExpMatch match) {
  final startsWithWord = _isChatReferenceWordCharacter(match.group(0)![0]);
  final endsWithWord = _isChatReferenceWordCharacter(
    match.group(0)![match.group(0)!.length - 1],
  );
  if (startsWithWord &&
      match.start > 0 &&
      _isChatReferenceWordCharacter(source[match.start - 1])) {
    return false;
  }
  if (endsWithWord &&
      match.end < source.length &&
      _isChatReferenceWordCharacter(source[match.end])) {
    return false;
  }
  return true;
}

IntegratedChatReferences integrateChatReferences(
  String source,
  List<ChatReference> references,
) {
  var markdown = source;
  final linked = <ChatReference>[];
  final unique = <String, ChatReference>{};
  for (final reference in references) {
    unique.putIfAbsent('${reference.type}:${reference.id}', () => reference);
  }
  final candidates = unique.values.toList()
    ..sort((left, right) => right.label.length.compareTo(left.label.length));

  for (final reference in candidates) {
    var linkedReference = false;
    while (true) {
      final protected = _markdownProtectedRanges(markdown);
      RegExpMatch? selected;
      for (final alias in _chatReferenceAliases(reference)) {
        final matcher = RegExp(
          _chatReferenceAliasPattern(alias),
          caseSensitive: false,
        );
        for (final match in matcher.allMatches(markdown)) {
          final overlaps = protected.any(
            (range) => match.start < range.$2 && match.end > range.$1,
          );
          if (!overlaps &&
              _hasChatReferenceWordBoundaries(markdown, match) &&
              (selected == null || match.start < selected.start)) {
            selected = match;
          }
        }
      }
      if (selected == null) break;
      final matchedLabel = selected.group(0)!;
      final escapedLabel = matchedLabel.replaceAllMapped(
        RegExp(r'[\\\[\]]'),
        (match) => '\\${match.group(0)}',
      );
      markdown = markdown.replaceRange(
        selected.start,
        selected.end,
        '[$escapedLabel](${_chatReferenceHref(reference)})',
      );
      linkedReference = true;
    }
    if (linkedReference) linked.add(reference);
  }

  return IntegratedChatReferences(markdown: markdown, linkedReferences: linked);
}

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: chatOnlineDotColor(context),
        shape: BoxShape.circle,
      ),
    );
  }
}

/// The app bar's "online" dot: the historic #35C759 in dark, the paper
/// `success` green in light, where #35C759 sits at ~1.8:1 on the mint bar.
Color chatOnlineDotColor(BuildContext context) =>
    context.isLightTheme ? context.colors.success : const Color(0xff35c759);

/// Markdown styling for Botvinnik's answers. Links take the accent-text ink
/// in both themes, set semibold so a link differs from body ink by more than
/// hue alone: the package's `Colors.blue` read 2.5:1 on the paper bubble and,
/// in dark, put a second, unrelated blue under the cyan BOTVINNIK label.
/// Dark otherwise keeps the package's theme-derived sheet. On paper, code
/// sits on the surface, one step up from the #E2ECEC bubble, seated by a
/// divider edge so a block never reads as a loose white slab.
MarkdownStyleSheet chatMarkdownStyleSheet(BuildContext context) {
  final theme = Theme.of(context);
  final base = MarkdownStyleSheet.fromTheme(theme);
  final colors = context.colors;
  final link = TextStyle(color: colors.accentText, fontWeight: FontWeight.w600);
  if (theme.brightness != Brightness.light) return base.copyWith(a: link);
  return base.copyWith(
    a: link,
    code: base.code?.copyWith(
      color: colors.textPrimary,
      backgroundColor: colors.surface,
    ),
    codeblockDecoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: colors.divider),
    ),
  );
}

class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatLoginGate extends StatelessWidget {
  const _ChatLoginGate({required this.onSignIn});

  final Future<void> Function() onSignIn;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: FilledButton.icon(
            style: mainButtonStyle(context),
            onPressed: onSignIn,
            icon: const Icon(Icons.login_rounded),
            label: const Text('Sign in to chat'),
          ),
        ),
      ),
    );
  }
}

class _ChatDailyLimitNotice extends StatelessWidget {
  const _ChatDailyLimitNotice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            border: Border(top: BorderSide(color: colors.outlineVariant)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: colors.tertiary),
              const SizedBox(width: 12),
              const Expanded(child: Text(chatDailyLimitMessage)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatComposerState extends State<ChatComposer> {
  static const _placeholders = <String>[
    'Your move. Ask Botvinnik',
    '轮到你了，问问博特维尼克',
    'आपकी चाल। बोटविनिक से पूछें',
    'Tu jugada. Pregúntale a Botvinnik',
    'حان دورك، اسأل بوتفينيك',
  ];

  static const _typingDelay = Duration(milliseconds: 70);
  static const _deletingDelay = Duration(milliseconds: 35);
  static const _completedPhrasePause = Duration(milliseconds: 1400);
  static const _betweenPhrasesPause = Duration(milliseconds: 250);

  Timer? _placeholderTimer;
  int _placeholderIndex = 0;
  int _visibleCharacterCount = 0;
  bool _isDeleting = false;
  bool _hasUserTyped = false;
  bool? _reduceMotion;

  List<int> get _currentRunes =>
      _placeholders[_placeholderIndex].runes.toList();

  String get _visiblePlaceholder =>
      String.fromCharCodes(_currentRunes.take(_visibleCharacterCount));

  @override
  void initState() {
    super.initState();
    _hasUserTyped = widget.controller.text.isNotEmpty;
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_reduceMotion == reduceMotion) return;

    _placeholderTimer?.cancel();
    _reduceMotion = reduceMotion;
    _placeholderIndex = 0;
    _isDeleting = false;
    _visibleCharacterCount = reduceMotion || _hasUserTyped
        ? _currentRunes.length
        : 0;
    if (!reduceMotion && !_hasUserTyped) {
      _schedulePlaceholderTick(_typingDelay);
    }
  }

  @override
  void didUpdateWidget(covariant ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_onTextChanged);
    widget.controller.addListener(_onTextChanged);
    if (widget.controller.text.isNotEmpty) _stopPlaceholderAnimation();
  }

  void _onTextChanged() {
    if (_hasUserTyped || widget.controller.text.isEmpty) return;
    _stopPlaceholderAnimation();
  }

  void _stopPlaceholderAnimation() {
    _placeholderTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _hasUserTyped = true;
      _placeholderIndex = 0;
      _visibleCharacterCount = _currentRunes.length;
      _isDeleting = false;
    });
  }

  void _schedulePlaceholderTick(Duration delay) {
    _placeholderTimer = Timer(delay, _updatePlaceholder);
  }

  void _updatePlaceholder() {
    if (!mounted || _reduceMotion != false) return;
    final characterCount = _currentRunes.length;

    if (!_isDeleting && _visibleCharacterCount < characterCount) {
      setState(() => _visibleCharacterCount++);
      _schedulePlaceholderTick(
        _visibleCharacterCount == characterCount
            ? _completedPhrasePause
            : _typingDelay,
      );
      return;
    }

    if (!_isDeleting) {
      _isDeleting = true;
      _schedulePlaceholderTick(_deletingDelay);
      return;
    }

    if (_visibleCharacterCount > 0) {
      setState(() => _visibleCharacterCount--);
      _schedulePlaceholderTick(
        _visibleCharacterCount == 0 ? _betweenPhrasesPause : _deletingDelay,
      );
      return;
    }

    if (_placeholderIndex == _placeholders.length - 1) {
      setState(() {
        _placeholderIndex = 0;
        _visibleCharacterCount = _currentRunes.length;
        _isDeleting = false;
      });
      return;
    }

    _isDeleting = false;
    _placeholderIndex++;
    _schedulePlaceholderTick(_typingDelay);
  }

  @override
  void dispose() {
    _placeholderTimer?.cancel();
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Dark lifts the field a step above the surface; paper recesses it one
    // gentle step (the page background) instead of the deep #C5D6D5, which
    // left the hint at a bare 4.5:1.
    final fieldFill = context.isLightTheme
        ? context.colors.background
        : colorScheme.surfaceContainerHighest;
    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: fieldFill,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            padding: const EdgeInsets.fromLTRB(16, 3, 6, 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    // The global outside-tap listener must not unfocus the
                    // field on pointer-down in its overlay toolbar, before
                    // Android's Paste button receives pointer-up.
                    contextMenuBuilder: (context, editableTextState) {
                      // Preserve the native iOS menu when the engine supports it.
                      if (SystemContextMenu.isSupportedByField(
                        editableTextState,
                      )) {
                        return SystemContextMenu.editableText(
                          editableTextState: editableTextState,
                        );
                      }
                      return KeyboardDismissExclusion(
                        focusNode: editableTextState.widget.focusNode,
                        child: AdaptiveTextSelectionToolbar.editableText(
                          editableTextState: editableTextState,
                        ),
                      );
                    },
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 2000,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: _visiblePlaceholder,
                      hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
                      counterText: '',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: widget.controller,
                    builder: (context, value, child) {
                      final canSend =
                          value.text.trim().isNotEmpty && !widget.sending;
                      return IconButton.filled(
                        tooltip: 'Send',
                        onPressed: canSend ? widget.onSend : null,
                        style: IconButton.styleFrom(
                          // The app's IconTheme colour otherwise outranks the
                          // filled default: white on cyan (2.4:1) in dark,
                          // ink on the teal fill (2.5:1) in light. onPrimary
                          // is the ink each theme picked for its fill.
                          foregroundColor: colorScheme.onPrimary,
                          minimumSize: const Size.square(40),
                          maximumSize: const Size.square(40),
                        ),
                        icon: widget.sending
                            ? SizedBox.square(
                                dimension: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: context.colors.accentText,
                                ),
                              )
                            : const Icon(Icons.arrow_upward_rounded),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({
    required this.embedded,
    required this.suggestions,
    required this.isTournamentContext,
    required this.onSuggestionPressed,
  });

  /// Botvinnik as a home tab: the page opens on every root's lead-in and
  /// gutter, so its first line lands where Home's and Profile's first card
  /// does and switching tabs never moves it.
  final bool embedded;
  final List<ChatSuggestion> suggestions;
  final bool isTournamentContext;
  final ValueChanged<String> onSuggestionPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final side = HomeTopBarMetrics.horizontalPadding;
    return SingleChildScrollView(
      padding: embedded
          ? EdgeInsets.fromLTRB(side, HomeTopBarMetrics.contentGap, side, 24)
          : const EdgeInsets.fromLTRB(24, 48, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BotvinnikAnimatedIcon(size: 76),
              const SizedBox(height: 10),
              Text(
                'How can I help?',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isTournamentContext
                    ? 'Ask about this tournament’s format, schedule, rounds, games, or standings.'
                    : 'Ask about tournaments, schedules, rounds, games or standings, in any language.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              ...suggestions.map(
                (suggestion) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => onSuggestionPressed(suggestion.prompt),
                      icon: Icon(suggestion.icon, size: 18),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(suggestion.label),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.onSurface,
                        side: BorderSide(color: colorScheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatSuggestion {
  const ChatSuggestion({
    required this.label,
    required this.prompt,
    required this.icon,
  });

  final String label;
  final String prompt;
  final IconData icon;
}

List<ChatSuggestion> chatSuggestionsForScreen(String? screen) {
  if (screen == 'tournament' || screen == 'event') {
    return const [
      ChatSuggestion(
        label: 'Tournament overview',
        prompt:
            'Give me an overview of this tournament and explain its format.',
        icon: Icons.emoji_events_outlined,
      ),
      ChatSuggestion(
        label: 'Schedule and rounds',
        prompt: 'Show the schedule and rounds for this tournament.',
        icon: Icons.calendar_month_outlined,
      ),
      ChatSuggestion(
        label: 'Current standings',
        prompt: 'Show the current standings for this tournament.',
        icon: Icons.leaderboard_outlined,
      ),
    ];
  }
  return const [
    ChatSuggestion(
      label: 'Live games',
      prompt: 'Which games are live right now?',
      icon: Icons.radio_button_checked_rounded,
    ),
    ChatSuggestion(
      label: 'Recent events',
      prompt: 'Which events were played last month?',
      icon: Icons.calendar_month_rounded,
    ),
    ChatSuggestion(
      label: 'Tournament format',
      prompt: 'Explain the format of the latest tournament.',
      icon: Icons.account_tree_outlined,
    ),
  ];
}

class ChatMessageBubble extends StatefulWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    required this.isStreaming,
    required this.feedbackPending,
    required this.onReferencePressed,
    required this.onFeedbackPressed,
  });

  final ChatMessage message;
  final bool isStreaming;
  final bool feedbackPending;
  final ValueChanged<ChatReference> onReferencePressed;
  final void Function(ChatMessage message, String feedback) onFeedbackPressed;

  @override
  State<ChatMessageBubble> createState() => _ChatMessageBubbleState();
}

class _ChatMessageBubbleState extends State<ChatMessageBubble> {
  ThemeData? _markdownTheme;
  MarkdownStyleSheet? _markdownStyleSheet;

  MarkdownStyleSheet _styleSheetFor(ThemeData theme) {
    // Markdown reparses and replaces selectable text when this object changes.
    // Keep it stable across message rebuilds so selection handles stay attached.
    if (_markdownStyleSheet != null && _markdownTheme == theme) {
      return _markdownStyleSheet!;
    }
    _markdownTheme = theme;
    return _markdownStyleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
      h1: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      h2: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      h3: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      blockSpacing: 12,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      tableBorder: TableBorder.all(color: theme.colorScheme.outlineVariant),
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isStreaming = widget.isStreaming;
    final feedbackPending = widget.feedbackPending;
    final isUser = message.role == 'user';
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final linkedContent = integrateChatReferences(
      normalizeChatMarkdown(message.content),
      message.references,
    ).markdown;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message.content.isEmpty && isStreaming)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.colors.accentText,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Thinking…',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ],
          )
        else if (isUser)
          _CopyableMessageContent(
            text: message.content,
            child: Text(
              message.content,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onPrimaryContainer,
                height: 1.4,
              ),
            ),
          )
        else
          _CopyableMessageContent(
            text: message.content,
            child: MarkdownBody(
              data: linkedContent,
              softLineBreak: true,
              onTapLink: (text, href, title) {
                final reference = chatReferenceForHref(
                  href,
                  message.references,
                );
                if (reference != null) {
                  widget.onReferencePressed(reference);
                  return;
                }
                final uri = safeChatSourceUri(href);
                if (uri != null) {
                  unawaited(launchUrl(uri, mode: LaunchMode.platformDefault));
                }
              },
              styleSheet: _styleSheetFor(theme),
            ),
          ),
      ],
    );
    final bubble = isUser
        ? Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(5),
              ),
            ),
            child: content,
          )
        : ChatAssistantBubble(child: content);

    final feedbackActions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatMessageCopyButton(text: message.content),
        _FeedbackButton(
          tooltip: 'Helpful',
          icon: Icons.thumb_up_outlined,
          selectedIcon: Icons.thumb_up_rounded,
          selected: message.feedback == 'like',
          disabled: feedbackPending,
          onPressed: () => widget.onFeedbackPressed(message, 'like'),
        ),
        _FeedbackButton(
          tooltip: 'Not helpful',
          icon: Icons.thumb_down_outlined,
          selectedIcon: Icons.thumb_down_rounded,
          selected: message.feedback == 'dislike',
          disabled: feedbackPending,
          onPressed: () => widget.onFeedbackPressed(message, 'dislike'),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: isUser
          ? Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Flexible(child: bubble)],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bubble,
                if (message.content.isNotEmpty && !isStreaming)
                  Padding(
                    padding: const EdgeInsets.only(left: 2, top: 3),
                    child: feedbackActions,
                  ),
              ],
            ),
    );
  }
}

class _CopyableMessageContent extends StatefulWidget {
  const _CopyableMessageContent({required this.text, required this.child});

  final String text;
  final Widget child;

  @override
  State<_CopyableMessageContent> createState() =>
      _CopyableMessageContentState();
}

class _CopyableMessageContentState extends State<_CopyableMessageContent> {
  String? _selectedText;

  @override
  void didUpdateWidget(covariant _CopyableMessageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _selectedText = null;
  }

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      onSelectionChanged: (content) {
        final selected = content?.plainText;
        // Closing the toolbar can clear the selection before Copy runs.
        if (selected != null && selected.isNotEmpty) _selectedText = selected;
      },
      contextMenuBuilder: (menuContext, selectableRegionState) {
        var copied = false;
        void copyOnce(String text) {
          if (copied) return;
          copied = true;
          ContextMenuController.removeAny();
          unawaited(copyChatMessage(context, text));
        }

        final buttons = <ContextMenuButtonItem>[
          for (final item in selectableRegionState.contextMenuButtonItems)
            if (item.type == ContextMenuButtonType.copy)
              item.copyWith(
                onPressed: () {
                  final selectedText = _selectedText;
                  copyOnce(
                    selectedText == null || selectedText.isEmpty
                        ? widget.text
                        : selectedText,
                  );
                },
              )
            else
              item,
          ContextMenuButtonItem(
            label: 'Copy message',
            onPressed: () => copyOnce(widget.text),
          ),
        ];
        final adaptiveButtons = AdaptiveTextSelectionToolbar.getAdaptiveButtons(
          menuContext,
          buttons,
        ).toList();
        final isIos = Theme.of(menuContext).platform == TargetPlatform.iOS;
        return AdaptiveTextSelectionToolbar(
          anchors: selectableRegionState.contextMenuAnchors,
          children: [
            for (var index = 0; index < buttons.length; index++)
              if (isIos &&
                  (buttons[index].type == ContextMenuButtonType.copy ||
                      buttons[index].label == 'Copy message'))
                Listener(
                  // iOS can dismiss selection between pointer down and tap up,
                  // cancelling the Cupertino toolbar button's onPressed.
                  onPointerDown: (_) => buttons[index].onPressed?.call(),
                  child: adaptiveButtons[index],
                )
              else
                adaptiveButtons[index],
          ],
        );
      },
      child: widget.child,
    );
  }
}

/// Copies the complete answer independently of text selection. Native Copy
/// still copies only the selection, including keyboard shortcuts.
Future<void> copyChatMessage(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  ContextMenuController.removeAny();
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    if (messenger != null && messenger.mounted) {
      showAppSnackOn(
        messenger,
        "Couldn't copy this message. Try again.",
        tone: AppSnackTone.danger,
      );
    }
    return;
  }
  unawaited(HapticFeedback.lightImpact());
  if (messenger == null || !messenger.mounted) return;
  showAppSnackOn(messenger, 'Message copied', tone: AppSnackTone.success);
}

class ChatMessageCopyButton extends StatelessWidget {
  const ChatMessageCopyButton({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy message',
    icon: const Icon(Icons.content_copy_rounded, size: 18),
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    visualDensity: VisualDensity.standard,
    onPressed: text.isEmpty
        ? null
        : () => unawaited(copyChatMessage(context, text)),
  );
}

List<List<ChatReference>> structureChatReferences(
  List<ChatReference> references,
) {
  final visible = references.toList();
  if (visible.isEmpty) return const [];

  final consumed = <int>{};
  final groups = <List<ChatReference>>[];
  for (var index = 0; index < visible.length; index++) {
    final tournament = visible[index];
    if (tournament.type != 'tournament') continue;
    consumed.add(index);
    final group = <ChatReference>[tournament];
    for (var gameIndex = 0; gameIndex < visible.length; gameIndex++) {
      final game = visible[gameIndex];
      if (game.type == 'game' && game.tourId == tournament.id) {
        group.add(game);
        consumed.add(gameIndex);
      }
    }
    groups.add(group);
  }

  final pending = <ChatReference>[];
  for (var index = 0; index < visible.length; index++) {
    if (!consumed.contains(index)) pending.add(visible[index]);
  }
  if (pending.isNotEmpty) groups.add(pending);
  return groups;
}

class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton({
    required this.tooltip,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.disabled,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      isSelected: selected,
      icon: Icon(icon, size: 18),
      selectedIcon: Icon(selectedIcon, size: 18),
      onPressed: disabled ? null : onPressed,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor: colorScheme.onSurfaceVariant,
        backgroundColor: selected
            ? colorScheme.secondaryContainer
            : Colors.transparent,
        disabledForegroundColor: colorScheme.onSurfaceVariant.withValues(
          alpha: 0.45,
        ),
      ),
    );
  }
}

class _ConversationDrawer extends ConsumerWidget {
  const _ConversationDrawer({
    required this.conversations,
    required this.selectedId,
    required this.onNew,
    required this.onSelect,
    required this.onDelete,
  });

  final List<ChatConversation> conversations;
  final String? selectedId;
  final Future<void> Function() onNew;
  final Future<void> Function(ChatConversation) onSelect;
  final Future<void> Function(ChatConversation) onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return Drawer(
      backgroundColor: colorScheme.surfaceContainerLow,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Row(
                children: [
                  BotvinnikIcon(size: 38),
                  SizedBox(width: 10),
                  Text(
                    'Botvinnik',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onNew,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New chat'),
                  style: mainButtonStyle(
                    context,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 17,
                          color: colorScheme.tertiary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Botvinnik can make mistakes. Check important information.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                'RECENT CHATS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: conversations.length,
                itemBuilder: (context, index) {
                  final conversation = conversations[index];
                  final selected = conversation.id == selectedId;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      selected: selected,
                      selectedTileColor: colorScheme.secondaryContainer,
                      // The fill marks the selection; the title takes the
                      // container's own ink (cyan `primary` on the dark
                      // container read 3.8:1).
                      selectedColor: colorScheme.onSecondaryContainer,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 19,
                        color: selected
                            ? colorScheme.onSecondaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                      title: Text(
                        conversation.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      onTap: () => onSelect(conversation),
                      trailing: IconButton(
                        tooltip: 'Delete chat',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 19,
                        ),
                        onPressed: () => onDelete(conversation),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where Botvinnik was opened from, as a fixed word: the opening screen's
/// own id when it is a plain snake_case word, else `launcher`.
String botvinnikTelemetrySource(String? screen) {
  final value = screen?.trim().toLowerCase();
  if (value == null || value.isEmpty) return 'launcher';
  if (value.length > 40 || !RegExp(r'^[a-z0-9_]+$').hasMatch(value)) {
    return 'other';
  }
  return value;
}
