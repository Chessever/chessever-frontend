import 'dart:async';
import 'dart:math';
import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/models/shared_book_preview.dart';
import 'package:chessever2/repository/library/saved_game_order.dart';
import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Provider for library repository
final libraryRepositoryProvider = AutoDisposeProvider<LibraryRepository>(
  (ref) => LibraryRepository(),
);

/// A saved analysis that was just re-filed: its row id and the folder it now
/// sits in.
typedef SavedAnalysisMove = ({String analysisId, String folderId});

// One for the app, not one per repository: [libraryRepositoryProvider] is
// auto-dispose, and the Undo of a move runs on a repository captured by a
// sheet that has already closed.
final StreamController<SavedAnalysisMove> _analysisMoves =
    StreamController<SavedAnalysisMove>.broadcast();

class LibraryRepository extends BaseRepository {
  /// Every move of a saved analysis to another folder, announced once the
  /// server has it. The liked list follows it: a game moved out of My Likes is
  /// no longer a like, and one moved back by the move's Undo is a like again,
  /// whichever screen made the move.
  static Stream<SavedAnalysisMove> get analysisMoves => _analysisMoves.stream;

  /// Announces a move that has landed on [analysisMoves].
  @protected
  void announceAnalysisMove(String analysisId, String folderId) {
    _analysisMoves.add((analysisId: analysisId, folderId: folderId));
  }

  // ============ FOLDER METHODS ============

  /// Get all folders for the current user, ordered by order_index
  /// Only labels and stable source IDs for the publishing form, including owned descendants.
  Future<List<({String id, String title})>> getPublicationGameLabels(
    String folderId,
  ) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Sign in to edit game videos.');
    final folders = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 500) {
      final page = await supabase
          .from('user_folders')
          .select('id,parent_id')
          .eq('user_id', userId)
          .order('id')
          .range(offset, offset + 499);
      folders.addAll(page);
      if (page.length < 500) break;
    }
    final ids = <String>[folderId];
    final seen = <String>{folderId};
    for (var at = 0; at < ids.length; at++) {
      for (final row in folders) {
        final id = row['id'] as String;
        if (row['parent_id'] == ids[at] && seen.add(id)) ids.add(id);
      }
    }
    final games = <({String id, String title})>[];
    for (var at = 0; at < ids.length; at += 50) {
      final batch = ids.sublist(at, (at + 50).clamp(0, ids.length));
      for (var offset = 0; ; offset += 200) {
        final rows = await supabase
            .from('user_saved_analyses')
            .select('id,title')
            .eq('user_id', userId)
            .inFilter('folder_id', batch)
            .order('id')
            .range(offset, offset + 199);
        games.addAll([
          for (final row in rows)
            (
              id: row['id'] as String,
              title: row['title'] as String? ?? 'Untitled game',
            ),
        ]);
        if (games.length > 5000) {
          throw StateError('This collection has more than 5,000 games.');
        }
        if (rows.length < 200) break;
      }
    }
    return games;
  });

  Future<List<LibraryFolder>> getFolders() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response = await supabase
        .from('user_folders')
        .select()
        .eq('user_id', userId)
        .order('order_index', ascending: true);

    return (response as List)
        .map((json) => LibraryFolder.fromSupabase(json))
        .toList();
  });

  /// Get a single folder by ID
  Future<LibraryFolder?> getFolder(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_folders')
            .select()
            .eq('id', folderId)
            .eq('user_id', userId)
            .maybeSingle();

    return response != null ? LibraryFolder.fromSupabase(response) : null;
  });

  /// Create a new folder or database node.
  Future<LibraryFolder> createFolder({
    required String name,
    String? color,
    String? icon,
    int? orderIndex,
    String? parentId,
    String nodeType = LibraryFolder.nodeTypeFolder,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // If no order index provided, get the next available one
    final nextOrder = orderIndex ?? await _getNextFolderOrder();

    final folder = LibraryFolder(
      id: '', // Will be generated by database
      userId: userId,
      name: name,
      color: color ?? '#0FB4E5',
      icon: icon ?? 'folder',
      orderIndex: nextOrder,
      parentId: parentId,
      nodeType: nodeType,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final response =
        await supabase
            .from('user_folders')
            .insert(folder.toSupabaseInsert())
            .select()
            .single();

    return LibraryFolder.fromSupabase(response);
  });

  /// Ensure the user has a default organizational folder and database.
  /// Folders organize databases; only databases contain games.
  Future<void> ensureDefaultFolders() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return;

    // Always make sure the special Liked Games folder exists, independent of
    // whether the user already has user-created folders.
    await ensureLikedGamesFolder();

    // Check if user already has any non-special folders
    final existing = await supabase
        .from('user_folders')
        .select('id')
        .eq('user_id', userId)
        .eq('is_liked_games', false)
        .limit(1);

    if ((existing as List).isNotEmpty) return;

    final rootFolder = await createFolder(name: 'My Folder');
    await createFolder(
      name: LibraryFolder.starterDatabaseName,
      parentId: rootFolder.id,
      nodeType: LibraryFolder.nodeTypeDatabase,
    );
  }

  /// Returns the user's special "Liked Games" folder, creating it on first
  /// access. Identical to any other folder mechanically — same UI, same
  /// `user_saved_analyses` rows. The `is_liked_games` flag (partial unique
  /// index per user) marks it as the destination for board double-tap likes.
  Future<LibraryFolder> ensureLikedGamesFolder() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final existing = await _selectLikedGamesFolder(userId);
    if (existing != null) return existing;

    final nextOrder = await _getNextFolderOrder();
    try {
      final response =
          await supabase
              .from('user_folders')
              .insert({
                'user_id': userId,
                'name': 'My Likes',
                'color': '#F5453A',
                'icon': 'liked',
                'order_index': nextOrder,
                'is_liked_games': true,
              })
              .select()
              .single();
      return LibraryFolder.fromSupabase(response);
    } on PostgrestException catch (e) {
      // Unique violation: another caller (the Library's default folders, a
      // second lookup) created the folder between the select and this insert.
      // The folder exists, so read it rather than fail the lookup.
      if (e.code != '23505') rethrow;
      final raced = await _selectLikedGamesFolder(userId);
      if (raced == null) rethrow;
      return raced;
    }
  });

  /// The user's `is_liked_games` folder, or null when there is none yet.
  Future<LibraryFolder?> _selectLikedGamesFolder(String userId) async {
    final row =
        await supabase
            .from('user_folders')
            .select()
            .eq('user_id', userId)
            .eq('is_liked_games', true)
            .maybeSingle();
    return row == null ? null : LibraryFolder.fromSupabase(row);
  }

  /// Update a folder
  Future<LibraryFolder> updateFolder(LibraryFolder folder) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final response =
            await supabase
                .from('user_folders')
                .update({
                  'name': folder.name,
                  'color': folder.color,
                  'icon': folder.icon,
                  'order_index': folder.orderIndex,
                })
                .eq('id', folder.id)
                .eq('user_id', userId)
                .select()
                .single();

        return LibraryFolder.fromSupabase(response);
      });

  /// Delete a folder. FK is ON DELETE CASCADE — every analysis inside is
  /// hard-deleted with the folder. Confirm with the user before calling.
  Future<void> deleteFolder(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('user_folders')
        .delete()
        .eq('id', folderId)
        .eq('user_id', userId);
  });

  /// Get the next available order index for folders
  Future<int> _getNextFolderOrder() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return 0;

    final response =
        await supabase
            .from('user_folders')
            .select('order_index')
            .eq('user_id', userId)
            .order('order_index', ascending: false)
            .limit(1)
            .maybeSingle();

    if (response == null) return 0;
    return (response['order_index'] as int) + 1;
  }

  // ============ SHARING METHODS ============

  static final _random = Random.secure();
  static const _tokenChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  static String _generateToken([int length = 10]) {
    return List.generate(
      length,
      (_) => _tokenChars[_random.nextInt(_tokenChars.length)],
    ).join();
  }

  /// Generate a share token for a folder and store the owner's display name.
  /// Returns the updated folder with the new share_token.
  Future<LibraryFolder> generateShareToken(String folderId) => handleApiCall(
    () async {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final displayName =
          user.userMetadata?['full_name'] as String? ??
          user.userMetadata?['name'] as String? ??
          user.email?.split('@').first ??
          'Unknown';

      final token = _generateToken();

      final response =
          await supabase
              .from('user_folders')
              .update({'share_token': token, 'owner_display_name': displayName})
              .eq('id', folderId)
              .eq('user_id', user.id)
              .select()
              .single();

      return LibraryFolder.fromSupabase(response);
    },
  );

  /// Revoke sharing for a folder by clearing its share_token.
  Future<void> revokeShareToken(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('user_folders')
        .update({'share_token': null})
        .eq('id', folderId)
        .eq('user_id', userId);
  });

  /// Fetch a shared book preview by token (works with anon key for web).
  Future<SharedBookPreview?> getBookByShareToken(String token) =>
      handleApiCall(() async {
        final response = await supabase.rpc(
          'get_shared_book',
          params: {'p_token': token},
        );

        if (response == null) return null;
        return SharedBookPreview.fromJson(response as Map<String, dynamic>);
      });

  /// Subscribe the current user to a shared folder.
  Future<void> subscribeToBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase.from('book_subscriptions').insert({
      'folder_id': folderId,
      'subscriber_id': userId,
    });
  });

  /// Unsubscribe the current user from a shared folder.
  Future<void> unsubscribeFromBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('book_subscriptions')
        .delete()
        .eq('folder_id', folderId)
        .eq('subscriber_id', userId);
  });

  /// Get all folders the current user is subscribed to.
  Future<List<LibraryFolder>> getSubscribedBooks() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // Fetch subscription folder IDs
    final subs = await supabase
        .from('book_subscriptions')
        .select('folder_id')
        .eq('subscriber_id', userId);

    final folderIds =
        (subs as List).map((s) => s['folder_id'] as String).toList();
    if (folderIds.isEmpty) return [];

    // Fetch the actual folders (RLS grants access via subscription)
    final folders = await supabase
        .from('user_folders')
        .select()
        .inFilter('id', folderIds)
        .order('name', ascending: true);

    return (folders as List)
        .map(
          (json) =>
              LibraryFolder.fromSupabase(json).copyWith(isSubscribed: true),
        )
        .toList();
  });

  /// Check if the current user is subscribed to a folder.
  Future<bool> isSubscribedToBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return false;

    final response =
        await supabase
            .from('book_subscriptions')
            .select()
            .eq('folder_id', folderId)
            .eq('subscriber_id', userId)
            .maybeSingle();

    return response != null;
  });

  /// Stream analyses in a subscribed (shared) folder.
  /// Uses a polling-based approach since Supabase realtime streams
  /// filter by the authenticated user's rows (won't work for shared folders).
  Stream<List<SavedAnalysis>> subscribeSharedFolderAnalyses(
    String folderId,
  ) async* {
    // Fetch immediately, then poll every 10 seconds.
    while (true) {
      final response = await supabase
          .from('user_saved_analyses')
          .select()
          .eq('folder_id', folderId)
          .order('created_at', ascending: false);

      yield (response as List)
          .map((json) => SavedAnalysis.fromSupabase(json))
          .toList();

      await Future.delayed(const Duration(seconds: 10));
    }
  }

  // ============ SAVED ANALYSIS METHODS ============

  /// Get all saved analyses for a folder (or all if folderId is null)
  Future<List<SavedAnalysis>> getSavedAnalyses({
    String? folderId,
    bool? isFavorite,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    const pageSize = 1000;
    final analyses = <SavedAnalysis>[];
    for (var start = 0; ; start += pageSize) {
      var query = supabase
          .from('user_saved_analyses')
          .select()
          .eq('user_id', userId);
      if (folderId != null) query = query.eq('folder_id', folderId);
      if (isFavorite != null) query = query.eq('is_favorite', isFavorite);

      final rows = await query
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(start, start + pageSize - 1);
      analyses.addAll(rows.map(SavedAnalysis.fromSupabase));
      if (rows.length < pageSize) return analyses;
    }
  });

  /// Get a single saved analysis by ID
  Future<SavedAnalysis?> getSavedAnalysis(String analysisId) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final response =
            await supabase
                .from('user_saved_analyses')
                .select()
                .eq('id', analysisId)
                .eq('user_id', userId)
                .maybeSingle();

        return response != null ? SavedAnalysis.fromSupabase(response) : null;
      });

  /// Get the most recently updated saved analysis for a source game.
  ///
  /// This is used when opening a game from database/gamebase lists so the app
  /// can resume and overwrite the existing user analysis instead of creating a
  /// disconnected copy each time.
  Future<SavedAnalysis?> getLatestSavedAnalysisBySourceGame({
    required String sourceGameId,
    String? sourceTournamentId,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return null;

    Future<List<dynamic>> fetch({String? tournamentId}) async {
      var query = supabase
          .from('user_saved_analyses')
          .select()
          .eq('user_id', userId)
          .eq('source_game_id', sourceGameId);

      if (tournamentId != null && tournamentId.isNotEmpty) {
        query = query.eq('source_tournament_id', tournamentId);
      }

      return await query
          .order('updated_at', ascending: false)
          .order('created_at', ascending: false)
          .limit(1);
    }

    var response = await fetch(tournamentId: sourceTournamentId);

    // Tournament IDs can differ between data sources for the same game.
    // Fall back to source_game_id-only lookup when strict match finds nothing.
    if (response.isEmpty &&
        sourceTournamentId != null &&
        sourceTournamentId.isNotEmpty) {
      response = await fetch();
    }

    if (response.isEmpty) {
      return null;
    }

    return SavedAnalysis.fromSupabase(response.first);
  });

  /// Get all saved copies of a source game, across every database.
  ///
  /// The save sheet uses this to render database cards as independent
  /// checkboxes: each folder can contain its own `user_saved_analyses` row for
  /// the same source game, and add/remove actions must target that row's id.
  Future<List<SavedAnalysis>> getSavedAnalysesBySourceGame({
    required String sourceGameId,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response = await supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId)
        .eq('source_game_id', sourceGameId)
        .order('updated_at', ascending: false)
        .order('created_at', ascending: false);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// Create a new saved analysis
  ///
  /// [savedAt] puts a removed game back in its old place; without it the
  /// server's clock files the game as the newest.
  Future<SavedAnalysis> createSavedAnalysis(
    SavedAnalysis analysis, {
    DateTime? savedAt,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_saved_analyses')
            .insert({
              ...analysis.toSupabaseInsert(),
              if (savedAt != null)
                'created_at': savedAt.toUtc().toIso8601String(),
            })
            .select()
            .single();

    return SavedAnalysis.fromSupabase(response);
  });

  /// Creates a like or returns the existing saved analysis for this source.
  Future<SavedAnalysis> createGameLike(SavedAnalysis analysis) =>
      handleApiCall(() async {
        if (supabase.auth.currentUser?.id != analysis.userId) {
          throw StateError('My Likes account changed');
        }
        try {
          final result = await supabase.rpc(
            'write_game_like',
            params: {
              'p_source_game_id': analysis.sourceGameId,
              'p_folder_id': analysis.folderId,
              'p_like': analysis.toSupabaseInsert(),
            },
          );
          return SavedAnalysis.fromSupabase(result as Map<String, dynamic>);
        } on PostgrestException catch (error) {
          if (error.code != 'PGRST202') rethrow;
          // The previous schema remains usable during a staggered rollout.
          final existing = await supabase
              .from('user_saved_analyses')
              .select()
              .eq('user_id', analysis.userId)
              .eq('folder_id', analysis.folderId!)
              .eq('source_game_id', analysis.sourceGameId!)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          if (existing != null) return SavedAnalysis.fromSupabase(existing);
          return createSavedAnalysis(analysis);
        }
      });

  /// Unlikes the source game without touching any copies saved in databases.
  Future<void> deleteGameLike(SavedAnalysis analysis) =>
      handleApiCall(() async {
        if (supabase.auth.currentUser?.id != analysis.userId) {
          throw StateError('My Likes account changed');
        }
        try {
          await supabase.rpc(
            'write_game_like',
            params: {
              'p_source_game_id': analysis.sourceGameId,
              'p_folder_id': analysis.folderId,
            },
          );
        } on PostgrestException catch (error) {
          if (error.code != 'PGRST202') rethrow;
          await supabase
              .from('user_saved_analyses')
              .delete()
              .eq('user_id', analysis.userId)
              .eq('folder_id', analysis.folderId!)
              .eq('source_game_id', analysis.sourceGameId!);
        }
      });

  /// Starts the order of games filed together; see [SavedGameFileOrder].
  Future<SavedGameFileOrder> startFileOrder() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final newest =
        await supabase
            .from('user_saved_analyses')
            .select('created_at')
            .eq('user_id', userId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
    final session = supabase.auth.currentSession;
    final expiresAt = session?.expiresAt;
    final lifetime = session?.expiresIn;
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    return SavedGameFileOrder(
      savedGameFileStart(
        deviceNow: DateTime.now(),
        sessionIssuedAt:
            expiresAt == null || lifetime == null
                ? null
                : at(expiresAt - lifetime),
        sessionExpiresAt: expiresAt == null ? null : at(expiresAt),
        newestSaved: DateTime.tryParse(newest?['created_at'] as String? ?? ''),
      ),
    );
  });

  /// Insert many saved analyses in a single request for better performance.
  ///
  /// Each keeps its own `createdAt` from [startFileOrder]. It is sent as the
  /// change time too, because installed desktop versions list by that one.
  Future<void> createSavedAnalysesBulk(List<SavedAnalysis> analyses) =>
      handleApiCall(() async {
        if (analyses.isEmpty) return;
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        // Supabase handles a list payload as a single bulk insert.
        final rows = [
          for (final analysis in analyses)
            {
              ...analysis.toSupabaseInsert(),
              'created_at': analysis.createdAt.toUtc().toIso8601String(),
              'updated_at': analysis.createdAt.toUtc().toIso8601String(),
            },
        ];
        await supabase.from('user_saved_analyses').insert(rows);
      });

  /// Inserts rows already shaped like [SavedAnalysis.toSupabaseInsert] for
  /// [folderId], stamped with the signed-in user. For large copies whose
  /// games were serialized off the UI isolate (a My Prep player saved to
  /// the cloud), where building [SavedAnalysis] objects would only be
  /// converted straight back.
  Future<void> insertSavedAnalysisRows(
    String folderId,
    List<Map<String, dynamic>> rows,
  ) => handleApiCall(() async {
    if (rows.isEmpty) return;
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');
    await supabase.from('user_saved_analyses').insert([
      for (final row in rows) {...row, 'user_id': userId, 'folder_id': folderId},
    ]);
  });

  /// Resolve a saved game's canonical event from Supabase source tables.
  ///
  /// Gamebase imports can carry PGN Event headers like
  /// "Round 7: White - Black". Library cards should show the parent event
  /// instead, so callers use this before inserting/updating saved analyses.
  Future<ResolvedLibraryGameEvent?> resolveCanonicalGameEvent({
    String? sourceGameId,
    String? sourceTournamentId,
  }) => handleApiCall(() async {
    final tourId = normalizeSourceTournamentId(sourceTournamentId);

    if (tourId != null) {
      final tourRow =
          await supabase
              .from('tours')
              .select(
                'id,name,slug,group_broadcasts!tours_group_broadcast_id_fkey(name)',
              )
              .eq('id', tourId)
              .maybeSingle();

      if (tourRow != null) {
        return _resolvedEventFromTourRow(tourRow);
      }
    }

    final gameId = sourceGameId?.trim() ?? '';
    if (gameId.isEmpty) {
      return tourId == null
          ? null
          : ResolvedLibraryGameEvent(sourceTournamentId: tourId);
    }

    final gameRow =
        await supabase
            .from('games')
            .select(
              'tour_id,tour_slug,tours!games_tour_id_fkey(id,name,slug,group_broadcasts!tours_group_broadcast_id_fkey(name))',
            )
            .eq('id', gameId)
            .maybeSingle();

    if (gameRow == null) {
      return tourId == null
          ? null
          : ResolvedLibraryGameEvent(sourceTournamentId: tourId);
    }

    return _resolvedEventFromGameRow(gameRow);
  });

  ResolvedLibraryGameEvent _resolvedEventFromGameRow(Map<String, dynamic> row) {
    final tour = _asMap(row['tours']);
    if (tour != null) {
      return _resolvedEventFromTourRow(tour);
    }

    final tourId = row['tour_id']?.toString().trim();
    final tourSlug = row['tour_slug']?.toString().trim();
    return ResolvedLibraryGameEvent(
      sourceTournamentId: tourId?.isNotEmpty == true ? tourId : null,
      tourSlug: tourSlug?.isNotEmpty == true ? tourSlug : null,
    );
  }

  ResolvedLibraryGameEvent _resolvedEventFromTourRow(Map<String, dynamic> row) {
    final group = _asMap(row['group_broadcasts']);
    final groupName = group?['name']?.toString().trim();
    final tourName = row['name']?.toString().trim();
    final tourSlug = row['slug']?.toString().trim();
    final tourId = row['id']?.toString().trim();

    return ResolvedLibraryGameEvent(
      eventName: _firstNonEmpty([groupName, tourName]),
      sourceTournamentId: tourId?.isNotEmpty == true ? tourId : null,
      tourSlug: tourSlug?.isNotEmpty == true ? tourSlug : null,
    );
  }

  Map<String, dynamic>? _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty) return _asMap(value.first);
    return null;
  }

  String? _firstNonEmpty(Iterable<String?> values) {
    for (final value in values) {
      final trimmed = value?.trim() ?? '';
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  /// Returns the subset of [sourceGameIds] already present in a folder.
  Future<Set<String>> getExistingSourceGameIdsInFolder({
    required String folderId,
    required List<String> sourceGameIds,
  }) => handleApiCall(() async {
    if (sourceGameIds.isEmpty) return <String>{};
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // Keep chunk size moderate to avoid very large `IN (...)` payloads.
    const chunkSize = 250;
    final existing = <String>{};

    for (var i = 0; i < sourceGameIds.length; i += chunkSize) {
      final end = (i + chunkSize).clamp(0, sourceGameIds.length);
      final chunk = sourceGameIds.sublist(i, end);
      final response = await supabase
          .from('user_saved_analyses')
          .select('source_game_id')
          .eq('user_id', userId)
          .eq('folder_id', folderId)
          .inFilter('source_game_id', chunk);

      for (final row in (response as List)) {
        final id = row['source_game_id']?.toString();
        if (id != null && id.isNotEmpty) existing.add(id);
      }
    }

    return existing;
  });

  /// Update a saved analysis
  Future<SavedAnalysis> updateSavedAnalysis(SavedAnalysis analysis) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final response =
            await supabase
                .from('user_saved_analyses')
                .update({
                  'title': analysis.title,
                  'folder_id': analysis.folderId,
                  'chess_game': analysis.chessGame.toJson(),
                  'analysis_state': analysis.analysisState,
                  'variation_comments': analysis.variationComments,
                  'move_nags': analysis.moveNags,
                  'last_viewed_position': analysis.lastViewedPosition,
                  'tags': analysis.tags,
                  'notes': analysis.notes,
                  'is_favorite': analysis.isFavorite,
                  'updated_at': DateTime.now().toUtc().toIso8601String(),
                })
                .eq('id', analysis.id)
                .eq('user_id', userId)
                .select()
                .single();

        return SavedAnalysis.fromSupabase(response);
      });

  /// Writes [columns] of a saved game and leaves the rest of its row alone.
  ///
  /// A board left open holds an old copy of the row. Writing that back whole
  /// undid what had changed meanwhile, here or on another device: a move to
  /// another database, tags, a note, someone else's comments.
  ///
  /// With [version], only while the row's `updated_at` still is that; the
  /// server sets it on every write. Returns the new one.
  ///
  /// Throws the server's own error, which tells a refused value from a lost
  /// connection ([UnsavedColumns.save]), [UnsavedRowChanged] when another
  /// device wrote the row meanwhile, or [UnsavedRowGone].
  Future<String?> updateSavedAnalysisColumns(
    String analysisId,
    Map<String, Object?> columns, {
    String? version,
  }) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');
    final update = supabase
        .from('user_saved_analyses')
        .update({
          ...columns,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', analysisId)
        .eq('user_id', userId);
    final written =
        await (version == null ? update : update.eq('updated_at', version))
            .select('updated_at');
    if (written.isEmpty) {
      // Changed or deleted: the next try, which reads the row, tells which.
      throw version == null ? const UnsavedRowGone() : const UnsavedRowChanged();
    }
    return written.first['updated_at'] as String?;
  }

  /// Update only the user-facing classification tags for a saved analysis.
  ///
  /// Immediate tag changes should not write a stale chess tree, comments, or
  /// folder selection back over the row, so this intentionally patches the
  /// smallest server surface needed for the liked-games tag picker.
  Future<SavedAnalysis> updateSavedAnalysisTags({
    required String analysisId,
    required List<String> tags,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_saved_analyses')
            .update({
              'tags': tags,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', analysisId)
            .eq('user_id', userId)
            .select()
            .single();

    return SavedAnalysis.fromSupabase(response);
  });

  /// Update last opened timestamp
  Future<void> updateLastOpened(String analysisId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('user_saved_analyses')
        .update({
          'last_opened_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', analysisId)
        .eq('user_id', userId);
  });

  /// Delete a saved analysis. With [folderId], only while the row still sits
  /// in that folder: an unlike passes the liked folder, so it can never delete
  /// a game that has since been moved into one of the user's databases.
  Future<void> deleteSavedAnalysis(String analysisId, {String? folderId}) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        var query = supabase
            .from('user_saved_analyses')
            .delete()
            .eq('id', analysisId)
            .eq('user_id', userId);
        if (folderId != null) query = query.eq('folder_id', folderId);
        await query;
      });

  /// Move analysis to a different folder. `folderId` is required — the DB
  /// rejects NULL on user_saved_analyses.folder_id. Previously this accepted
  /// nullable folderId; callers used `null` to "remove from folder" which
  /// silently orphaned rows and made them count toward the free save cap
  /// while being invisible in the UI.
  Future<void> moveAnalysisToFolder(String analysisId, String folderId) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        await supabase
            .from('user_saved_analyses')
            .update({'folder_id': folderId})
            .eq('id', analysisId)
            .eq('user_id', userId);
        announceAnalysisMove(analysisId, folderId);
      });

  /// Toggle favorite status
  Future<void> toggleFavorite(String analysisId, bool isFavorite) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        await supabase
            .from('user_saved_analyses')
            .update({'is_favorite': isFavorite})
            .eq('id', analysisId)
            .eq('user_id', userId);
      });

  /// Total number of analyses the current user owns across every folder.
  /// Fresh, server-side count — do not derive this from the realtime stream
  /// provider, which can return a stale cached value right after a save and
  /// let the user squeak past the free-tier cap (we hit exactly that bug:
  /// users were adding an 11th game without the paywall firing because the
  /// stream had not yet emitted the freshly-inserted row).
  Future<int> getTotalAnalysisCountForCurrentUser() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    return supabase
        .from('user_saved_analyses')
        .count(CountOption.exact)
        .eq('user_id', userId);
  });

  /// Count of analyses saved **directly** in [folderId], not counting
  /// sub-folders. Used by the tree PGN export so every folder level gets
  /// its own file and the progress total matches the streamed game count.
  Future<int> getDirectAnalysisCountInFolder(String folderId) =>
      handleApiCall(() async {
        final count = await supabase
            .from('user_saved_analyses')
            .count(CountOption.exact)
            .eq('folder_id', folderId);
        return count;
      });

  /// Get count of analyses in a folder (including sub-folders)
  Future<int> getAnalysisCountInFolder(
    String folderId,
  ) => handleApiCall(() async {
    // Fetch subfolder IDs - removed user_id filter to allow subscribers to count
    final subfoldersResponse = await supabase
        .from('user_folders')
        .select('id')
        .eq('parent_id', folderId);

    final folderIds = [folderId];
    for (final row in subfoldersResponse) {
      final id = row['id'] as String?;
      if (id != null) folderIds.add(id);
    }

    // Count analyses in these folders - removed user_id filter to allow subscribers to count
    final count = await supabase
        .from('user_saved_analyses')
        .count(CountOption.exact)
        .inFilter('folder_id', folderIds);

    return count;
  });

  // ============ PAGINATED QUERIES ============
  //
  // Filter/sort/search run SERVER-SIDE on the denormalized typed columns
  // (white_elo/black_elo/avg_elo/result/game_date/eco/time_control/
  // white_name/black_name/event), which a DB trigger keeps in sync from
  // chess_game->'md'. This replaces the old client-side filtering that only
  // saw the loaded page — sort/filter now cover the FULL folder. The logic
  // mirrors GameFilterHelper.applyFilter so results match the previous UX.

  static String? _bookResultCode(GameResultFilter r) {
    switch (r) {
      case GameResultFilter.all:
        return null;
      case GameResultFilter.whiteWins:
        return 'W';
      case GameResultFilter.blackWins:
        return 'B';
      case GameResultFilter.draw:
        return 'D';
    }
  }

  static String? _bookTcCategory(GameTimeControlFilter tc) {
    switch (tc) {
      case GameTimeControlFilter.all:
        return null;
      case GameTimeControlFilter.rapid:
        return 'rapid';
      case GameTimeControlFilter.blitz:
        return 'blitz';
      case GameTimeControlFilter.classical:
        return 'classical';
    }
  }

  static String _bookSortColumn(GamebaseSortField f) {
    switch (f) {
      case GamebaseSortField.date:
        return 'game_date';
      case GamebaseSortField.whiteElo:
        return 'white_elo';
      case GamebaseSortField.blackElo:
        return 'black_elo';
      case GamebaseSortField.avgElo:
        return 'avg_elo';
    }
  }

  /// Strip characters reserved in the PostgREST `.or()` grammar so a raw
  /// search term can't break the filter expression.
  static String _sanitizeOrTerm(String s) =>
      s.replaceAll(RegExp(r'[(),]'), ' ').trim();

  /// Applies the book filter + free-text search to any query/count builder.
  /// Generic over the builder payload so it serves both the data query
  /// (`PostgrestList`) and the exact-count query (`int`).
  PostgrestFilterBuilder<T> _applyBookFilters<T>(
    PostgrestFilterBuilder<T> query,
    GameFilter filter,
    String search, {
    List<String> tags = const <String>[],
  }) {
    final normalizedTags =
        <String>{
          for (final t in tags)
            if (t.trim().isNotEmpty) t.trim(),
        }.toList();
    if (normalizedTags.isNotEmpty) {
      // Supabase Dart maps `.overlaps` to PostgREST `tags=ov.{...}` /
      // SQL `tags && ARRAY[...]`. Multi-tag chip selection is OR semantics:
      // a game matches if it carries ANY of the selected tags.
      query = query.overlaps('tags', normalizedTags);
    }

    final term = _sanitizeOrTerm(search);
    if (term.isNotEmpty) {
      query = query.or(
        'title.ilike.%$term%,white_name.ilike.%$term%,'
        'black_name.ilike.%$term%,event.ilike.%$term%',
      );
    }

    final resultCode = _bookResultCode(filter.result);
    if (resultCode != null) {
      query = query.eq('result', resultCode);
    }

    final tc = _bookTcCategory(filter.timeControl);
    if (tc != null) {
      // Mirror client _inferTimeControl: games whose TC can't be classified
      // (null category) are never excluded.
      query = query.or('time_control.is.null,time_control.eq.$tc');
    }

    if (!filter.eco.isAll) {
      final prefixes = filter.eco.ecoPrefixes;
      if (prefixes.length == 1) {
        query = query.ilike('eco', '${prefixes.single}%');
      } else {
        query = query.or(
          prefixes.map((prefix) => 'eco.ilike.$prefix%').join(','),
        );
      }
    }

    // "Level" tier = max(white,black) >= minRating (client cardElo).
    if (filter.minRating > GameFilter.absoluteMinRating) {
      query = query.or(
        'white_elo.gte.${filter.minRating},black_elo.gte.${filter.minRating}',
      );
    }

    final hasYearFilter =
        filter.minYear > GameFilter.absoluteMinYear ||
        filter.maxYear < DateTime.now().year;
    if (hasYearFilter) {
      final lo = '${filter.minYear.toString().padLeft(4, '0')}-01-01';
      final hi = '${filter.maxYear.toString().padLeft(4, '0')}-12-31';
      // Unknown-date games (null game_date) pass, matching the client year
      // check which only excludes games whose year is known and out of range.
      query = query.or(
        'game_date.is.null,and(game_date.gte.$lo,game_date.lte.$hi)',
      );
    }

    return query;
  }

  PostgrestTransformBuilder<PostgrestList> _orderBook(
    PostgrestFilterBuilder<PostgrestList> query,
    GameFilter filter,
  ) {
    // Apply each sort criterion in order — index 0 is the primary key, later
    // entries break ties. PostgREST honours chained .order() calls in sequence.
    PostgrestTransformBuilder<PostgrestList> ordered = query;
    for (final sort in filter.sorts) {
      ordered = ordered.order(
        _bookSortColumn(sort.field),
        ascending: sort.direction == GamebaseSortDirection.asc,
        nullsFirst: false,
      );
    }
    // Stable tie-break (and the default order when no sort is chosen).
    // No `id` after it: a file's games never tie (SavedGameFileOrder), and the
    // index ends at created_at, so the database would sort a whole folder for
    // every page.
    return ordered.order('created_at', ascending: false);
  }

  /// My Likes query for the read screen.
  ///
  /// Tag/search/filter/sort all run in Supabase/PostgREST against the full
  /// liked-games folder. This keeps tag filtering correct if the UI later
  /// pages the list instead of loading every liked row locally.
  Future<List<SavedAnalysis>> getLikedAnalysesForView({
    required String folderId,
    required GameFilter filter,
    String search = '',
    List<String> tags = const <String>[],
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    var query = supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId)
        .eq('folder_id', folderId);
    query = _applyBookFilters(query, filter, search, tags: tags);

    final response = await _orderBook(query, filter);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// Exact count of all liked games in the current user's liked-games folder.
  Future<int> getOwnedAnalysisCountInFolder(String folderId) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        return supabase
            .from('user_saved_analyses')
            .count(CountOption.exact)
            .eq('user_id', userId)
            .eq('folder_id', folderId);
      });

  /// Counts persisted tags in a folder, fetching only the `tags` column instead
  /// of full PGN/analysis payloads.
  Future<Map<String, int>> getTagCountsInFolder({
    required String folderId,
    bool isSubscribed = false,
  }) => handleApiCall(() async {
    var query = supabase
        .from('user_saved_analyses')
        .select('tags')
        .eq('folder_id', folderId);
    if (!isSubscribed) {
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) throw Exception('User not authenticated');
      query = query.eq('user_id', userId);
    }
    final response = await query;

    final counts = <String, int>{};
    for (final row in (response as List)) {
      final tags = row['tags'];
      if (tags is! List) continue;
      for (final tag in tags) {
        final label = tag?.toString().trim();
        if (label == null || label.isEmpty) continue;
        counts[label] = (counts[label] ?? 0) + 1;
      }
    }
    return counts;
  });

  /// Paginated query for folder contents (owned folders).
  /// Filter/sort applied server-side over the whole folder.
  Future<List<SavedAnalysis>> getSavedAnalysesPaginated({
    required String folderId,
    required GameFilter filter,
    String search = '',
    List<String> tags = const <String>[],
    int limit = 30,
    int offset = 0,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    var query = supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId)
        .eq('folder_id', folderId);
    query = _applyBookFilters(query, filter, search, tags: tags);

    final response = await _orderBook(
      query,
      filter,
    ).range(offset, offset + limit - 1);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// Paginated query for shared folder contents (RLS handles access control).
  Future<List<SavedAnalysis>> getSharedFolderAnalysesPaginated({
    required String folderId,
    required GameFilter filter,
    String search = '',
    List<String> tags = const <String>[],
    int limit = 30,
    int offset = 0,
  }) => handleApiCall(() async {
    var query = supabase
        .from('user_saved_analyses')
        .select()
        .eq('folder_id', folderId);
    query = _applyBookFilters(query, filter, search, tags: tags);

    final response = await _orderBook(
      query,
      filter,
    ).range(offset, offset + limit - 1);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// The current user's saved games, in every database and in Likes, that
  /// name each word of [search] in a player, the event or the title; newest
  /// first. Word by word, so "Magnus Carlsen" finds "Carlsen, Magnus".
  Future<List<SavedAnalysis>> searchSavedAnalyses({
    required String search,
    int limit = 30,
    int offset = 0,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final words = _savedGameSearchWords(search);
    if (words.isEmpty) return const <SavedAnalysis>[];

    var query = supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId);
    for (final word in words) {
      query = query.or(
        'title.ilike.%$word%,white_name.ilike.%$word%,'
        'black_name.ilike.%$word%,event.ilike.%$word%',
      );
    }

    final response = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .range(offset, offset + limit - 1);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// The words [searchSavedAnalyses] looks for, without the characters that
  /// mean something to the filter they are written into.
  static List<String> _savedGameSearchWords(String search) => search
      .replaceAll(RegExp(r'[(),%*"\\]'), ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .take(6)
      .toList(growable: false);

  /// Exact count of rows matching the active filter/search in an owned folder.
  Future<int> getFilteredAnalysisCountInFolder({
    required String folderId,
    required GameFilter filter,
    String search = '',
    List<String> tags = const <String>[],
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    var query = supabase
        .from('user_saved_analyses')
        .count(CountOption.exact)
        .eq('user_id', userId)
        .eq('folder_id', folderId);
    query = _applyBookFilters(query, filter, search, tags: tags);
    return await query;
  });

  /// Exact count of rows matching the active filter/search in a shared folder.
  Future<int> getFilteredSharedFolderAnalysisCount({
    required String folderId,
    required GameFilter filter,
    String search = '',
    List<String> tags = const <String>[],
  }) => handleApiCall(() async {
    var query = supabase
        .from('user_saved_analyses')
        .count(CountOption.exact)
        .eq('folder_id', folderId);
    query = _applyBookFilters(query, filter, search, tags: tags);
    return await query;
  });

  /// Count analyses in a shared folder (including sub-folders).
  Future<int> getSharedFolderAnalysisCount(String folderId) =>
      handleApiCall(() async {
        // Fetch subfolder IDs
        final subfoldersResponse = await supabase
            .from('user_folders')
            .select('id')
            .eq('parent_id', folderId);

        final folderIds = [folderId];
        for (final row in subfoldersResponse) {
          final id = row['id'] as String?;
          if (id != null) folderIds.add(id);
        }

        final response =
            await supabase
                .from('user_saved_analyses')
                .select('id')
                .inFilter('folder_id', folderIds)
                .count();

        return response.count;
      });

  // ============ STREAM SUBSCRIPTIONS ============

  /// Stream folder changes for real-time updates
  Stream<List<LibraryFolder>> subscribeFolders() {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.error(Exception('User not authenticated'));
    }

    return supabase
        .from('user_folders')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .order('order_index')
        .map(
          (data) =>
              data.map((json) => LibraryFolder.fromSupabase(json)).toList(),
        );
  }

  /// Stream analyses in a folder for real-time updates
  Stream<List<SavedAnalysis>> subscribeAnalyses({String? folderId}) {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.error(Exception('User not authenticated'));
    }

    final streamBuilder = supabase
        .from('user_saved_analyses')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId);

    // Filter in memory since stream doesn't support conditional eq()
    return streamBuilder.order('created_at', ascending: false).map((data) {
      final analyses =
          data.map((json) => SavedAnalysis.fromSupabase(json)).toList();

      if (folderId != null) {
        return analyses.where((a) => a.folderId == folderId).toList();
      }
      return analyses;
    });
  }
}
