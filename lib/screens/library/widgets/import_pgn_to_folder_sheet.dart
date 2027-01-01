import 'package:chessever2/utils/count_label.dart';
import 'package:chessever2/widgets/paywall/pgn_import_access.dart';
import 'package:chessever2/screens/library/utils/library_telemetry.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'dart:math' as math;

import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/saved_game_order.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/library/widgets/create_folder_dialog.dart';
import 'package:chessever2/screens/library/widgets/library_folder_load_error.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/save_to_library_guard.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

/// Shows a folder-selection sheet for saving a list of already-parsed
/// `ChessGame` entries (e.g. from a multi-PGN paste).
///
/// Unlike `BulkAddToFolderSheet`, no network resolution is needed: the
/// caller has the full game tree in hand.
///
/// [initialFolderId] pre-selects the given folder (useful when the user
/// entered this flow from a specific database's screen).
///
/// Resolves to `true` if at least one game was saved, `false` otherwise.
Future<bool> showImportPgnToFolderSheet({
  required BuildContext context,
  required List<ChessGame> games,
  String? initialFolderId,
  String? sourceLabel,
}) async {
  if (games.isEmpty) return false;
  if (!await ensurePgnImportAccess(context) || !context.mounted) return false;
  final allowed = await canSaveMoreGames(context, gamesToAdd: games.length);
  if (!allowed) return false;
  if (!context.mounted) return false;

  // `ChessSheetRoutes.commentEditor` is typed `MotionSheetRoute<void>`,
  // so we track the save outcome out-of-band via a shared flag rather than
  // the route's return value.
  final result = _ImportSheetResult();

  final route = ChessSheetRoutes.commentEditor(
    context: context,
    builder:
        (_) => _ImportPgnToFolderSheetShell(
          games: games,
          sourceLabel: sourceLabel,
          initialFolderId: initialFolderId,
          result: result,
        ),
  );
  await Navigator.of(context).push(route);
  return result.saved;
}

/// How far each list of games was imported.
final _unfinishedImports = Expando<_UnfinishedImport>();

class _UnfinishedImport {
  /// How many of the games each folder has got.
  final into = <String, int>{};

  /// Goes on in the next try: a new one would list the rest of the file above
  /// its beginning.
  SavedGameFileOrder? order;

  /// An import goes on when its sheet is closed. A second one, from a new
  /// sheet, would start at the same game and import the rest twice.
  bool isRunning = false;
}

/// Mutable flag shared between the sheet and its caller to signal whether
/// at least one game was successfully saved before the sheet was dismissed.
class _ImportSheetResult {
  bool saved = false;
}

class _ImportPgnToFolderSheetShell extends ConsumerWidget {
  const _ImportPgnToFolderSheetShell({
    required this.games,
    required this.sourceLabel,
    required this.initialFolderId,
    required this.result,
  });

  final List<ChessGame> games;
  final String? sourceLabel;
  final String? initialFolderId;
  final _ImportSheetResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigator = Navigator(
      onGenerateInitialRoutes:
          (_, __) => [
            SpringPagedSheetRoute(
              scrollConfiguration: const SheetScrollConfiguration(),
              dragConfiguration: ChessSheetConfigs.commentEditor,
              initialOffset: const SheetOffset.proportionalToViewport(0.65),
              snapGrid: SheetSnapGrid(
                snaps: const [
                  SheetOffset.proportionalToViewport(0.65),
                  SheetOffset.proportionalToViewport(0.9),
                ],
                minFlingSpeed: 600.0,
              ),
              builder:
                  (context) => _ImportPgnToFolderPage(
                    games: games,
                    sourceLabel: sourceLabel,
                    initialFolderId: initialFolderId,
                    result: result,
                  ),
            ),
          ],
    );

    return SheetKeyboardDismissible(
      dismissBehavior: const DragDownSheetKeyboardDismissBehavior(
        isContentScrollAware: true,
      ),
      child: PagedSheet(
        decoration: ChessSheetDecoration.dark(
          context,
          alpha: 0.97,
          borderRadius: 28.sp,
        ),
        shrinkChildToAvoidDynamicOverlap: true,
        navigator: navigator,
      ),
    );
  }
}

class _ImportPgnToFolderPage extends ConsumerStatefulWidget {
  const _ImportPgnToFolderPage({
    required this.games,
    required this.sourceLabel,
    required this.initialFolderId,
    required this.result,
  });

  final List<ChessGame> games;
  final String? sourceLabel;
  final String? initialFolderId;
  final _ImportSheetResult result;

  @override
  ConsumerState<_ImportPgnToFolderPage> createState() =>
      _ImportPgnToFolderPageState();
}

class _ImportPgnToFolderPageState
    extends ConsumerState<_ImportPgnToFolderPage> {
  late final Set<String> _selectedFolderIds;
  bool _isSaving = false;
  int _savedEntries = 0;

  /// How many of the games each folder already has. An import that was cut
  /// off keeps it for as long as its games are on screen, so the next try, in
  /// this sheet or a new one, imports the rest and nothing twice.
  late final _UnfinishedImport _unfinished =
      _unfinishedImports[widget.games] ??= _UnfinishedImport();
  Map<String, int> get _importedInto => _unfinished.into;

  @override
  void initState() {
    super.initState();
    _selectedFolderIds = <String>{
      if (widget.initialFolderId != null) widget.initialFolderId!,
    };
  }

  void _toggleFolder(LibraryFolder folder) {
    if (_isSaving) return;
    HapticFeedbackService.light();
    setState(() {
      if (_selectedFolderIds.contains(folder.id)) {
        _selectedFolderIds.remove(folder.id);
      } else {
        _selectedFolderIds.add(folder.id);
      }
    });
  }

  Future<void> _handleCreateNewBook() async {
    if (_isSaving) return;

    if (!await canCreateMoreDatabases(context) || !mounted) return;
    final data = await showCreateFolderDialog(context, defaultToDatabase: true);
    if (data == null || data.name.trim().isEmpty) return;

    try {
      final created = await ref
          .read(libraryRepositoryProvider)
          .createFolder(
            name: data.name,
            parentId: data.parentId,
            nodeType: data.nodeType,
          );
      logLibraryFolderCreated(
        nodeType: data.nodeType,
        source: 'import_pgn',
        hasParent: data.parentId != null,
      );
      ref.invalidate(libraryFoldersStreamProvider);

      if (!mounted) return;
      if (created.isDatabase) {
        setState(() => _selectedFolderIds.add(created.id));
      }
      showAppSnack(
        context,
        '${data.nodeType == LibraryFolder.nodeTypeFolder ? 'Folder' : 'Database'} "${data.name}" created',
      );
    } catch (e, st) {
      talker.handle(e, st);
      if (!mounted) return;
      showAppSnack(
        context,
        userFacingError(e, fallback: 'Could not create this item. Please try again.'),
        tone: AppSnackTone.danger,
      );
    }
  }

  String _titleForGame(ChessGame game) {
    final white = (game.metadata['White']?.toString().trim() ?? '');
    final black = (game.metadata['Black']?.toString().trim() ?? '');
    final w = white.isEmpty ? 'White' : white;
    final b = black.isEmpty ? 'Black' : black;
    return '$w vs $b';
  }

  Future<void> _handleAddToSelected(List<LibraryFolder> selected) async {
    if (_isSaving) return;
    if (selected.isEmpty) {
      showAppSnack(context, 'Select at least one folder');
      return;
    }

    if (!await ensurePgnImportAccess(context) || !mounted) return;

    // Pre-flight used games.length only; actual rows = games × folders.
    final alreadyIn = selected.fold(
      0,
      (sum, folder) => sum + (_importedInto[folder.id] ?? 0),
    );
    final allowed = await canSaveMoreGames(
      context,
      gamesToAdd: widget.games.length * selected.length - alreadyIn,
    );
    if (!allowed || !mounted) return;
    if (_unfinished.isRunning) {
      showAppSnack(context, 'These games are still being imported.');
      return;
    }

    _unfinished.isRunning = true;
    setState(() {
      _isSaving = true;
      _savedEntries = alreadyIn;
    });
    final clock = Stopwatch()..start();
    void logImport(String result) =>
        Telemetry.log(TelemetryEvents.gamesImported, {
          'import_source': 'pgn_to_folder',
          'result': result,
          'games_count_bucket': TelemetryValues.countBucket(
            widget.games.length,
          ),
          'folders_count': selected.length,
          'duration_ms': clock.elapsedMilliseconds,
        });

    // The import goes on when the reader closes the sheet, and `ref` does not
    // outlive it.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repository = container.read(libraryRepositoryProvider);
      final userId = repository.supabase.auth.currentUser?.id;
      if (userId == null) throw Exception('User not authenticated');

      final now = DateTime.now();
      final order = _unfinished.order ??= await repository.startFileOrder();
      const chunkSize = 250;

      for (final folder in selected) {
        while ((_importedInto[folder.id] ?? 0) < widget.games.length) {
          final start = _importedInto[folder.id] ?? 0;
          final end = math.min(start + chunkSize, widget.games.length);
          await repository.createSavedAnalysesBulk([
            for (final game in widget.games.getRange(start, end))
              SavedAnalysis(
                id: '',
                userId: userId,
                folderId: folder.id,
                title: _titleForGame(game),
                sourceGameId: null,
                sourceTournamentId: null,
                chessGame: game,
                analysisState: const {},
                variationComments: const {},
                lastViewedPosition: -1,
                tags: const [],
                notes: null,
                isFavorite: false,
                createdAt: order.next(),
                updatedAt: now,
              ),
          ]);
          _importedInto[folder.id] = end;
          _savedEntries += end - start;
          if (mounted) setState(() {});
        }
      }

      // Another folder may still wait for the rest from an earlier try.
      for (final folder in selected) {
        _importedInto.remove(folder.id);
      }
      if (_importedInto.isEmpty) _unfinished.order = null;
      container.invalidate(libraryFoldersStreamProvider);

      widget.result.saved = _savedEntries > 0;
      logImport(_savedEntries > 0 ? 'success' : 'empty');

      if (mounted) popOwnRoute(context);
      showAppSnackOn(
        messenger,
        _savedEntries > 0
        ? 'Imported ${countLabel(_savedEntries, 'entry', many: 'entries')} '
              'into your folders'
        : 'No games were imported',
      );
      HapticFeedbackService.success();
    } catch (e, st) {
      logImport('failed');
      talker.handle(e, st);
      final message = userFacingError(
        e,
        fallback: 'Could not import this PGN. Please try again.',
      );
      mounted
          ? showAppSnack(context, message, tone: AppSnackTone.danger)
          : showAppSnackOn(messenger, message, tone: AppSnackTone.danger);
    } finally {
      _unfinished.isRunning = false;
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  /// Sorts folders hierarchically (child follows parent).
  List<LibraryFolder> _sortFoldersHierarchically(List<LibraryFolder> folders) {
    final Map<String?, List<LibraryFolder>> byParent = {};
    for (final f in folders) {
      byParent.putIfAbsent(f.parentId, () => []).add(f);
    }

    final sorted = <LibraryFolder>[];
    void addFolders(String? parentId) {
      final children = byParent[parentId] ?? [];
      children.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
      for (final folder in children) {
        sorted.add(folder);
        addFolders(folder.id);
      }
    }

    addFolders(null);

    if (sorted.length < folders.length) {
      final sortedIds = sorted.map((f) => f.id).toSet();
      for (final folder in folders) {
        if (!sortedIds.contains(folder.id)) sorted.add(folder);
      }
    }
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final foldersAsync = ref.watch(libraryFoldersStreamProvider);
    final sourceLabel = widget.sourceLabel ?? 'clipboard';

    final selectedFolders =
        foldersAsync.whenOrNull(
          data:
              (folders) =>
                  folders
                      .where((f) => _selectedFolderIds.contains(f.id))
                      .where((f) => !f.isSubscribed && f.isDatabase)
                      .toList(),
        ) ??
        [];

    final totalRows = widget.games.length * math.max(selectedFolders.length, 1);

    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 20.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Import to My Library',
                    style: AppTypography.textLgBold.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  Text(
                    '${countLabel(widget.games.length, 'game')} from $sourceLabel',
                    style: AppTypography.textSmRegular.copyWith(
                      color: context.colors.textPrimary.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),
            Flexible(
              child: IgnorePointer(
                ignoring: _isSaving,
                child: foldersAsync.when(
                  data: (folders) {
                    // Only owned (not subscribed) folders can receive writes.
                    final writable =
                        folders
                            .where((f) => !f.isSubscribed && f.isDatabase)
                            .toList();
                    if (writable.isEmpty) {
                      return Padding(
                        padding: EdgeInsets.all(20.sp),
                        child: Text(
                          'No folders yet. Create one below.',
                          style: AppTypography.textSmRegular.copyWith(
                            color: context.textInk(0.5),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      );
                    }
                    final sortedFolders = _sortFoldersHierarchically(writable);
                    return ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.symmetric(horizontal: 16.w),
                      itemCount: sortedFolders.length,
                      separatorBuilder: (_, __) => SizedBox(height: 8.h),
                      itemBuilder: (context, index) {
                        final folder = sortedFolders[index];
                        return _ImportFolderTile(
                          folder: folder,
                          selected: _selectedFolderIds.contains(folder.id),
                          onTap: () => _toggleFolder(folder),
                        );
                      },
                    );
                  },
                  loading:
                      () => Center(
                        child: CircularProgressIndicator(
                          color: context.colors.textPrimary,
                        ),
                      ),
                  error:
                      (e, _) => LibraryFolderLoadError(
                        onRetry: () {
                          HapticFeedbackService.light();
                          ref.invalidate(libraryFoldersStreamProvider);
                        },
                      ),
                ),
              ),
            ),
            if (_isSaving)
              Padding(
                padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10.br),
                      child: LinearProgressIndicator(
                        minHeight: 8.h,
                        color: context.colors.accentText,
                        backgroundColor: context.colors.textPrimary.withValues(
                          alpha: 0.08,
                        ),
                        value:
                            totalRows == 0
                                ? null
                                : (_savedEntries / totalRows).clamp(0, 1),
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      'Saved $_savedEntries / $totalRows',
                      style: AppTypography.textXsRegular.copyWith(
                        color: context.colors.textPrimary.withValues(
                          alpha: 0.72,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(height: 16.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: _isSaving ? null : _handleCreateNewBook,
                      child: Opacity(
                        opacity: _isSaving ? 0.6 : 1,
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 14.h),
                          decoration: BoxDecoration(
                            color: context.colors.textPrimary.withValues(
                              alpha: 0.10,
                            ),
                            borderRadius: BorderRadius.circular(12.br),
                            border: Border.all(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.14,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.create_new_folder_outlined,
                                color: context.colors.textPrimary,
                                size: 20.sp,
                              ),
                              SizedBox(width: 8.w),
                              Flexible(
                                child: Text(
                                  'New Database',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.textSmMedium.copyWith(
                                    color: context.colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: GestureDetector(
                      onTap:
                          _isSaving
                              ? null
                              : () => _handleAddToSelected(selectedFolders),
                      child: Opacity(
                        opacity:
                            (_isSaving || selectedFolders.isEmpty) ? 0.6 : 1,
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 14.h),
                          decoration: BoxDecoration(
                            color: context.colors.brand,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_isSaving) ...[
                                SizedBox(
                                  height: 18.sp,
                                  width: 18.sp,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: context.colors.inkOnAccent,
                                  ),
                                ),
                                SizedBox(width: 8.w),
                              ] else ...[
                                Icon(
                                  Icons.library_add_rounded,
                                  color: context.colors.inkOnAccent,
                                  size: 20.sp,
                                ),
                                SizedBox(width: 8.w),
                              ],
                              Flexible(
                                child: Text(
                                  selectedFolders.isEmpty
                                      ? 'Import'
                                      : 'Import (${selectedFolders.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.textSmBold.copyWith(
                                    color: context.colors.inkOnAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: MediaQuery.of(context).viewPadding.bottom + 10.h),
          ],
        ),
      ),
    );
  }
}

class _ImportFolderTile extends StatelessWidget {
  const _ImportFolderTile({
    required this.folder,
    required this.selected,
    required this.onTap,
  });

  final LibraryFolder folder;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isChildNode = folder.parentId != null;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.only(
          left: 16.w + (isChildNode ? 24.w : 0),
          right: 16.w,
          top: 14.h,
          bottom: 14.h,
        ),
        decoration: BoxDecoration(
          color:
              selected
                  ? kPrimaryColor.withValues(alpha: 0.18)
                  : context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(12.br),
          border: Border.all(
            color:
                selected
                    ? kPrimaryColor.withValues(alpha: 0.55)
                    : context.colors.textPrimary.withValues(alpha: 0.05),
          ),
        ),
        child: Row(
          children: [
            if (isChildNode) ...[
              Icon(
                Icons.subdirectory_arrow_right_rounded,
                size: 16.sp,
                color: context.textInk(0.3),
              ),
              SizedBox(width: 8.w),
            ],
            Icon(
              Icons.folder_rounded,
              color: context.colors.textPrimary,
              size: 24.sp,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                folder.name,
                style: AppTypography.textSmMedium.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color:
                  selected
                      ? context.colors.accentText
                      : context.textInk(0.35),
              size: 20.sp,
            ),
          ],
        ),
      ),
    );
  }
}
