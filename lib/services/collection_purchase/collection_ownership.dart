import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reads the signed-in reader's bought collection ids from the
/// `user_collection_ownership` view (RLS: own rows only). Tests hand in
/// their own.
typedef CollectionOwnershipRead = Future<Set<String>> Function(String userId);

Future<Set<String>> _readOwnership(String userId) async {
  final SupabaseClient client;
  try {
    client = Supabase.instance.client;
  } catch (_) {
    return const {};
  }
  final rows = await client
      .from('user_collection_ownership')
      .select('collection_id')
      .eq('user_id', userId)
      .timeout(const Duration(seconds: 8));
  return {
    for (final row in rows)
      if (row['collection_id'] case final String id when id.isNotEmpty) id,
  };
}

final collectionOwnershipReadProvider = Provider<CollectionOwnershipRead>(
  (ref) => _readOwnership,
);

/// The collection ids the reader owns, for the catalog's "Owned" labels.
/// The list routes stay the same for every reader (CONTRACT §4), so the
/// app asks its own Supabase for these. Empty for a guest, and when the read
/// fails (a server from before paid collections has no such view): a card
/// then shows the price, and the server still opens what the reader owns.
final ownedCollectionIdsProvider = FutureProvider<Set<String>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.isAnonymous) return const {};
  try {
    return await ref.watch(collectionOwnershipReadProvider)(user.id);
  } catch (error) {
    debugPrint('[Collections] ownership read failed: $error');
    return const {};
  }
});
