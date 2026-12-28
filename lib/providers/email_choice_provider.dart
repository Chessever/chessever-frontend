import 'dart:convert';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which emails the account gets: "Your favorites' week", and news and offers.
typedef EmailTopics = ({bool weekly, bool news});

/// Null for a guest or an address that is not confirmed: nothing to switch.
final emailTopicsProvider =
    AsyncNotifierProvider.autoDispose<EmailTopicsNotifier, EmailTopics?>(
      EmailTopicsNotifier.new,
    );

class EmailTopicsNotifier extends AutoDisposeAsyncNotifier<EmailTopics?> {
  bool _alive = true;
  String? _owner;
  Future<void> _tail = Future.value();
  int _waiting = 0;

  /// What the account has, once a change is on its way.
  EmailTopics? _saved;

  @override
  Future<EmailTopics?> build() async {
    _alive = true;
    ref.onDispose(() => _alive = false);
    final user = ref.watch(currentUserProvider.select((user) => user?.id));
    _owner = user;
    if (user == null) return null;
    return _topics(await Supabase.instance.client.rpc('my_email_topics'));
  }

  static EmailTopics? _topics(Object? row) => row is Map
      ? (weekly: row['weekly'] == true, news: row['news'] == true)
      : null;

  /// Shown at once and saved one after another, also when the page closes.
  Future<void> set({bool? weekly, bool? news}) {
    final before = state.valueOrNull;
    final owner = _owner;
    if (before == null || owner == null) return Future.value();
    if (_waiting++ == 0) _saved = before;
    EmailTopics changed(EmailTopics topics) =>
        (weekly: weekly ?? topics.weekly, news: news ?? topics.news);
    state = AsyncData(changed(before));
    bool mine() => Supabase.instance.client.auth.currentUser?.id == owner;

    final write = _tail.then((_) async {
      try {
        final saved = _saved;
        if (saved == null || !mine()) return;
        final next = changed(saved);
        _saved = _topics(
          await Supabase.instance.client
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
        // Older than this choice, whatever sign-up left on the phone.
        await signUpEmailAnswers.forget();
      } finally {
        if (--_waiting == 0 && _alive && mine()) state = AsyncData(_saved);
      }
    });
    _tail = write.catchError((Object _) {});
    return write;
  }
}

/// The answer to "Can we email you?". Consent is only ever the person's own:
/// it is filed for the account that finishes the sign-up it was given in, or
/// for that same guest once they make an account. It never moves to another
/// account, a no as little as a yes.
final signUpEmailAnswers = SignUpEmailAnswers(
  storage: () => AppDatabase.instance,
  account: () {
    final user = Supabase.instance.client.auth.currentUser;
    return user == null ? null : (id: user.id, guest: user.isAnonymous);
  },
  rpc: (name, [params]) =>
      Supabase.instance.client.rpc<Object?>(name, params: params),
);

class SignUpEmailAnswers {
  SignUpEmailAnswers({
    required this.storage,
    required this.account,
    required this.rpc,
  });

  final AppDatabase Function() storage;
  final ({String id, bool guest})? Function() account;
  final Future<Object?> Function(String name, [Map<String, dynamic>? params])
  rpc;

  static const _key = 'email_choice_pending';
  Future<void> _tail = Future.value();

  /// Sign-up ended with [yes] for the account now signed in. A guest has no
  /// address, so theirs waits.
  Future<void> finish(bool yes) => _inTurn((owner) async {
    await storage().setString(_key, jsonEncode({'yes': yes, 'user': owner.id}));
    if (!owner.guest) await _file(owner.id, yes);
  });

  /// Files an answer that waits for the account now signed in, and drops one
  /// that belongs to any other.
  Future<void> retry() => _inTurn((owner) async {
    final json = await storage().getString(_key);
    if (json == null) return;
    final waiting = jsonDecode(json) as Map<String, dynamic>;
    if (waiting['user'] != owner.id) return storage().remove(_key);
    if (owner.guest) return;
    // Answered since, in Settings or from an email: that one stands.
    if (await rpc('my_email_choice') != null) return storage().remove(_key);
    await _file(owner.id, waiting['yes'] as bool);
  });

  Future<void> forget() => _inTurn((_) => storage().remove(_key));

  Future<void> _file(String owner, bool yes) async {
    if (account()?.id != owner) return;
    final saved = await rpc('set_my_email_choice', {
      'p_yes': yes,
      'p_source': 'app sign-up',
    });
    // Null: no confirmed address yet to file it under.
    if (saved != null) await storage().remove(_key);
  }

  /// One at a time, for the account signed in when asked. Never throws and
  /// never holds the caller long: sign-up goes on.
  Future<void> _inTurn(
    Future<void> Function(({String id, bool guest}) owner) work,
  ) async {
    try {
      final owner = account();
      if (owner == null) return;
      final turn = _tail.then(
        (_) => work(owner).timeout(const Duration(seconds: 20)),
      );
      _tail = turn.catchError((Object error) {
        debugPrint('[EmailChoice] Not sent yet: $error');
      });
      await _tail.timeout(const Duration(seconds: 5), onTimeout: () {});
    } catch (error) {
      debugPrint('[EmailChoice] Not sent yet: $error');
    }
  }
}
