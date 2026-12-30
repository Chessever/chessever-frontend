import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/services/email_consent_prompt.dart';
import 'package:chessever2/services/review_prompt_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which emails the account gets: the Sunday recap, and ChessEver updates.
typedef EmailTopics = ({bool weekly, bool news});

/// Null for a guest or an address that is not confirmed: nothing to switch.
final emailTopicsProvider =
    AsyncNotifierProvider.autoDispose<EmailTopicsNotifier, EmailTopics?>(
      EmailTopicsNotifier.new,
    );

/// The changes under way for one account's switches. A sign-out or another
/// account starts anew, so a late save can touch neither.
class _TopicWrites {
  _TopicWrites(this.owner);

  final String? owner;
  bool shown = true;
  Future<void> tail = Future.value();
  int waiting = 0;

  /// What the account has, once a change is on its way.
  EmailTopics? saved;
}

class EmailTopicsNotifier extends AutoDisposeAsyncNotifier<EmailTopics?> {
  _TopicWrites _writes = _TopicWrites(null);

  @override
  Future<EmailTopics?> build() async {
    // A guest who makes an account keeps their id, so that alone would not
    // read it again.
    final (user, _) = ref.watch(
      currentUserProvider.select((user) => (user?.id, user?.isAnonymous)),
    );
    final writes = _writes = _TopicWrites(user);
    ref.onDispose(() => writes.shown = false);
    if (user == null) return null;
    return _topics(await Supabase.instance.client.rpc('my_email_topics'));
  }

  static EmailTopics? _topics(Object? row) => row is Map
      ? (weekly: row['weekly'] == true, news: row['news'] == true)
      : null;

  /// Shown at once and saved one after another, also when the page closes.
  Future<void> set({bool? weekly, bool? news}) {
    final writes = _writes;
    final owner = writes.owner;
    final before = state.valueOrNull;
    if (before == null || owner == null) return Future.value();
    // Whoever sets these has made up their mind: Home need not ask.
    final prompt = ref.read(emailConsentPromptProvider);
    unawaited(prompt.resolve(owner, EmailPromptResolution.settingsTouched));
    if (writes.waiting++ == 0) writes.saved = before;
    EmailTopics changed(EmailTopics topics) =>
        (weekly: weekly ?? topics.weekly, news: news ?? topics.news);
    state = AsyncData(changed(before));

    final write = writes.tail.then((_) async {
      try {
        final client = Supabase.instance.client;
        final saved = writes.saved;
        if (saved == null || client.auth.currentUser?.id != owner) return;
        final next = changed(saved);
        writes.saved = _topics(
          await client
              .rpc(
                'set_my_email_topics',
                params: {
                  'p_weekly': next.weekly,
                  'p_news': next.news,
                  'p_source': 'app settings',
                },
              )
              .timeout(const Duration(seconds: 20)),
        );
        // Older than this choice, whatever else still waits on the phone.
        await signUpEmailAnswers.forget(owner);
        await prompt.forget(owner);
      } finally {
        if (--writes.waiting == 0 && writes.shown) {
          state = AsyncData(writes.saved);
        }
      }
    });
    writes.tail = write.catchError((Object _) {});
    return write;
  }
}

/// Who is signed in. [isNew]: this sign-in is the one that made the account.
typedef EmailAnswerAccount = ({String id, bool guest, bool isNew});

/// The answer to onboarding's email step. Consent is only ever the person's
/// own: it is filed for the account that finishes the sign-up it was given in,
/// or for the one a guest makes of theirs ([guestUpgrades]). Any other sign-in
/// drops it.
final SignUpEmailAnswers signUpEmailAnswers = SignUpEmailAnswers(
  storage: () => AppDatabase.instance,
  account: () {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return null;
    final made = DateTime.tryParse(user.createdAt);
    final signedIn = DateTime.tryParse(user.lastSignInAt ?? '');
    return (
      id: user.id,
      guest: user.isAnonymous,
      // Both are the server's clock.
      isNew:
          made != null &&
          signedIn != null &&
          signedIn.difference(made) < const Duration(seconds: 5),
    );
  },
  rpc: (name, [params]) =>
      Supabase.instance.client.rpc<Object?>(name, params: params),
  onSettled: (user, reason) => emailConsentPrompt.resolve(user, reason),
);

final emailConsentPromptProvider = Provider((_) => emailConsentPrompt);

/// Home's one question about the emails, for accounts older than
/// onboarding's email step.
final EmailConsentPrompt emailConsentPrompt = EmailConsentPrompt(
  storage: () => AppDatabase.instance,
  account: () {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return null;
    return (
      id: user.id,
      guest: user.isAnonymous,
      email: user.email,
      confirmed: user.emailConfirmedAt != null,
    );
  },
  rpc: (name, [params]) =>
      Supabase.instance.client.rpc<Object?>(name, params: params),
  sessions: () => ReviewPromptService.instance.sessionCount(),
  seenOnboarding: (user) =>
      OnboardingRepository().hasSeenOnboarding(userId: user),
  signUpAnswerWaits: (user) => signUpEmailAnswers.waitsFor(user),
);

class SignUpEmailAnswers {
  SignUpEmailAnswers({
    required this.storage,
    required this.account,
    required this.rpc,
    this.onSettled,
  });

  final AppDatabase Function() storage;
  final EmailAnswerAccount? Function() account;

  /// This account has answered, here or before: nothing else need ask.
  final Future<void> Function(String user, EmailPromptResolution reason)?
  onSettled;
  final Future<Object?> Function(String name, [Map<String, dynamic>? params])
  rpc;

  static const _key = 'email_choice_pending';
  Future<void> _tail = Future.value();

  /// The guest who is signing in right now, whose id the account replaces.
  String? _upgrading;

  /// Before the sign-in itself: [retry] can run before it returns.
  void guestUpgrades(String guest) => _upgrading = guest;

  /// That sign-in was cancelled or failed.
  void guestStays() => _upgrading = null;

  /// Sign-up ended with [yes] for the account now signed in. A guest has no
  /// address, so theirs waits.
  Future<void> finish(bool yes) => _forAccount(
    (owner) => _inTurn(() async {
      await _keep(owner.id, yes);
      if (!owner.guest) await _file(owner.id, yes);
    }),
  );

  /// Files an answer that waits for the account now signed in.
  Future<void> retry() => _forAccount((owner) {
    final guest = owner.guest ? null : _upgrading;
    if (!owner.guest) _upgrading = null;
    return _inTurn(() async {
      final waiting = await _waiting();
      if (waiting == null) return;
      final (:user, :yes) = waiting;
      if (user != owner.id) {
        // A guest's no follows them to any account, a yes only to a new one.
        if (user != guest || yes && !owner.isNew) return _remove(user);
        await _keep(owner.id, yes);
      }
      if (owner.guest || account()?.id != owner.id) return;
      // Any choice the account already made stands.
      if (await rpc('my_email_choice') != null) {
        await onSettled?.call(owner.id, EmailPromptResolution.serverKnown);
        return _remove(owner.id);
      }
      await _file(owner.id, yes);
    });
  });

  /// Whether [user]'s answer is still on the phone, not sent yet.
  Future<bool> waitsFor(String user) async => (await _waiting())?.user == user;

  /// [owner] chose for themselves since.
  Future<void> forget(String owner) => _inTurn(() => _remove(owner));

  Future<void> _file(String owner, bool yes) async {
    // A reply that took too long must not bring back an older answer.
    if (await _waiting() != (user: owner, yes: yes)) return;
    if (account()?.id != owner) return;
    await onSettled?.call(owner, EmailPromptResolution.onboardingAnswered);
    if (account()?.id != owner) return;
    final saved = await rpc('set_my_email_choice', {
      'p_yes': yes,
      'p_source': 'app sign-up',
    });
    // Null: no confirmed address yet to file it under.
    if (saved != null) await _remove(owner);
  }

  Future<({String user, bool yes})?> _waiting() async {
    final json = await storage().getString(_key);
    if (json == null) return null;
    final waiting = jsonDecode(json) as Map<String, dynamic>;
    return (user: waiting['user'] as String, yes: waiting['yes'] as bool);
  }

  Future<void> _keep(String user, bool yes) =>
      storage().setString(_key, jsonEncode({'user': user, 'yes': yes}));

  /// Only while it is still [user]'s: work that took too long ends late.
  Future<void> _remove(String user) async {
    if ((await _waiting())?.user == user) await storage().remove(_key);
  }

  Future<void> _forAccount(
    Future<void> Function(EmailAnswerAccount owner) work,
  ) async {
    try {
      final owner = account();
      if (owner != null) await work(owner);
    } catch (error) {
      debugPrint('[EmailChoice] Not sent yet: $error');
    }
  }

  /// One at a time. Never throws and never holds the caller long: sign-up
  /// goes on.
  Future<void> _inTurn(Future<void> Function() work) {
    _tail = _tail
        .then((_) => work().timeout(const Duration(seconds: 20)))
        .catchError((Object error) {
          debugPrint('[EmailChoice] Not sent yet: $error');
        });
    return _tail.timeout(const Duration(seconds: 5), onTimeout: () {});
  }
}
