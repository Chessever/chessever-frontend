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
      // A later tap already shows its own answer.
      if (state.valueOrNull == next) state = AsyncData(_topics(saved));
    } catch (_) {
      if (state.valueOrNull == next) state = AsyncData(before);
      rethrow;
    }
  }
}

const _pendingAnswerKey = 'email_choice_pending';

/// Sign-up asks "Can we email you?" before there is an account. The answer
/// waits on this phone until [sendPendingEmailChoice] can file it.
Future<void> keepEmailChoice(bool yes) async {
  try {
    await AppDatabase.instance.setBool(_pendingAnswerKey, yes);
  } catch (error) {
    debugPrint('[EmailChoice] Not kept: $error');
  }
}

/// Files the waiting answer under the signed-in account. A guest has no
/// address, so the answer keeps waiting. Never throws and never waits long:
/// sign-up goes on.
Future<void> sendPendingEmailChoice() async {
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null || user.isAnonymous) return;
    final yes = await AppDatabase.instance.getBool(_pendingAnswerKey);
    if (yes == null) return;
    final saved = await Supabase.instance.client
        .rpc(
          'set_my_email_choice',
          params: {'p_yes': yes, 'p_source': 'app sign-up'},
        )
        .timeout(const Duration(seconds: 5));
    // Null: no confirmed address yet to file it under.
    if (saved == null) return;
    await AppDatabase.instance.remove(_pendingAnswerKey);
  } catch (error) {
    debugPrint('[EmailChoice] Not sent yet: $error');
  }
}
