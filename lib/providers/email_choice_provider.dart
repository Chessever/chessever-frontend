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
  @override
  Future<EmailTopics?> build() async {
    final user = ref.watch(currentUserProvider.select((user) => user?.id));
    if (user == null) return null;
    return _topics(await Supabase.instance.client.rpc('my_email_topics'));
  }

  static EmailTopics? _topics(Object? row) => row is Map
      ? (weekly: row['weekly'] == true, news: row['news'] == true)
      : null;

  Future<void> set({bool? weekly, bool? news}) async {
    final before = state.valueOrNull;
    if (before == null) return;
    final next = (weekly: weekly ?? before.weekly, news: news ?? before.news);
    state = AsyncData(next);
    try {
      final saved = await Supabase.instance.client.rpc(
        'set_my_email_topics',
        params: {
          'p_weekly': next.weekly,
          'p_news': next.news,
          'p_source': 'app settings',
        },
      );
      // Older than this choice, whatever sign-up left on the phone.
      await AppDatabase.instance.remove(_pendingAnswerKey);
      // A later tap already shows its own answer.
      if (state.valueOrNull == next) state = AsyncData(_topics(saved));
    } catch (_) {
      if (state.valueOrNull == next) state = AsyncData(before);
      rethrow;
    }
  }
}

const _pendingAnswerKey = 'email_choice_pending';

/// The answer to "Can we email you?" while sign-up is still under way. Only in
/// memory: someone who leaves before the end is asked again.
bool? _signUpAnswer;

void keepEmailChoice(bool? yes) => _signUpAnswer = yes;

/// What becomes of an answer that could not be filed when it was given.
enum WaitingEmailAnswer { file, drop, keep }

/// Consent is only ever the person's own: a waiting yes counts for the very
/// account it was given with, and only while that account has neither answered
/// since ([known]) nor stopped our emails ([getsNews]). A guest's no is safe
/// for whoever signs in after them, a signed-in person's is not ours to move.
WaitingEmailAnswer waitingEmailAnswer({
  required bool yes,
  required bool sameAccount,
  required bool fromGuest,
  required String? known,
  required bool getsNews,
}) {
  if (!sameAccount && !fromGuest) return WaitingEmailAnswer.keep;
  if (known != null) return WaitingEmailAnswer.drop;
  final own = yes ? sameAccount && getsNews : true;
  return own ? WaitingEmailAnswer.file : WaitingEmailAnswer.drop;
}

/// Files the sign-up answer under the signed-in account, or one that waits
/// from before. A guest has no address, so theirs waits, tied to them. Never
/// throws and never waits long: sign-up goes on.
Future<void> sendPendingEmailChoice() async {
  try {
    await _sendPendingEmailChoice().timeout(const Duration(seconds: 5));
  } catch (error) {
    debugPrint('[EmailChoice] Not sent yet: $error');
  }
}

Future<void> _sendPendingEmailChoice() async {
  final client = Supabase.instance.client;
  final user = client.auth.currentUser;
  if (user == null) return;
  final db = AppDatabase.instance;

  final answer = _signUpAnswer;
  _signUpAnswer = null;
  if (answer != null) {
    await db.setString(
      _pendingAnswerKey,
      jsonEncode({'yes': answer, 'user': user.id, 'guest': user.isAnonymous}),
    );
  }
  if (user.isAnonymous) return;

  var yes = answer;
  if (yes == null) {
    final json = await db.getString(_pendingAnswerKey);
    if (json == null) return;
    final waiting = jsonDecode(json) as Map<String, dynamic>;
    yes = waiting['yes'] as bool;
    final topics = await client.rpc('my_email_topics');
    // No confirmed address yet to file it under.
    if (topics is! Map) return;
    final next = waitingEmailAnswer(
      yes: yes,
      sameAccount: waiting['user'] == user.id,
      fromGuest: waiting['guest'] == true,
      known: await client.rpc('my_email_choice') as String?,
      getsNews: topics['news'] == true,
    );
    if (next == WaitingEmailAnswer.keep) return;
    if (next == WaitingEmailAnswer.drop) return db.remove(_pendingAnswerKey);
  }
  if (client.auth.currentUser?.id != user.id) return;
  final saved = await client.rpc(
    'set_my_email_choice',
    params: {'p_yes': yes, 'p_source': 'app sign-up'},
  );
  // Null: no confirmed address yet.
  if (saved != null) await db.remove(_pendingAnswerKey);
}
