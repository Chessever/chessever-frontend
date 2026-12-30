import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/screens/library/utils/library_telemetry.dart';
import 'package:chessever2/widgets/paywall/pgn_import_access.dart';
import 'dart:async';
import 'dart:io';
import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/screens/library/library_book_screen.dart';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/chessboard/models/like_tag.dart';
import 'package:chessever2/screens/gamebase/gamebase_explorer_screen.dart';
import 'package:chessever2/screens/library/pgn_import_preview_screen.dart';
import 'package:chessever2/screens/library/providers/book_games_paginated_provider.dart';
import 'package:chessever2/screens/library/providers/folder_filter_provider.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/library/utils/folder_pgn_exporter.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/screens/library/widgets/add_to_library_sheet.dart';
import 'package:chessever2/screens/library/widgets/book_saved_game_card.dart';
import 'package:chessever2/screens/library/widgets/create_folder_dialog.dart';
import 'package:chessever2/screens/library/widgets/folder_card.dart';
// import 'package:chessever2/screens/library/game_tree/library_game_tree_targets.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
// import 'package:chessever2/widgets/game_tree/build_tree_button.dart';
import 'package:chessever2/screens/library/widgets/swipe_action_card.dart';
import 'package:chessever2/services/pgn_file_intake_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/pgn_multi_parser.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/save_to_library_guard.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/board_navigation_icon.dart';
import 'package:chessever2/widgets/game_filter/game_filter.dart';
import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack, SearchInkFab;
import 'package:chessever2/widgets/page_back_row.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:chessever2/widgets/screen_wrapper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/widgets/popup_glass.dart';

class FolderContentsScreen extends ConsumerStatefulWidget {
  final LibraryFolder folder;

  const FolderContentsScreen({super.key, required this.folder});

  @override
  ConsumerState<FolderContentsScreen> createState() =>
      _FolderContentsScreenState();
}

class _FolderContentsScreenState extends ConsumerState<FolderContentsScreen>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scrollController;
  final Set<String> _removingIds = {};

  /// The header and the search button scroll away with the list and come
  /// back as it scrolls up, as on every other list.
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// The full-page search (Trello #1420): the floating button's glass
  /// becomes the field in the header's place, over the same list, which the
  /// query narrows server-side. The host ([SearchModeHost]) runs the morph,
  /// back, focus and the query.
  final SearchModeController _search = SearchModeController();
  // Overrides widget.folder.name after an in-place rename so the header
  // reflects the new name without needing to pop/reopen.
  String? _overrideFolderName;
  Map<String, int> _lastTagCounts = const <String, int>{};

  /// Whether the folder holds anything for the floating search, as the
  /// last page that landed says. Unknown, and so no button, until the first
  /// page lands: an empty folder never shows it for the length of its first
  /// read. A re-read (a filter, a tag) keeps the answer it had, so the
  /// button never blinks out while the new page is out.
  bool? _searchable;

  bool get _isSubscribed => widget.folder.isSubscribed;
  bool get _isFolder => widget.folder.isFolder;
  bool get _isDatabase => widget.folder.isDatabase;

  String get _currentFolderName => _overrideFolderName ?? widget.folder.name;

  String get _folderFilterKey => widget.folder.id;

  FolderTagCountsKey get _tagCountsKey => FolderTagCountsKey(
    folderId: widget.folder.id,
    isSubscribed: _isSubscribed,
  );

  /// Pagination key derived from the live filter/sort/search state. The stored
  /// filter is always the one queried: applying a filter or sort is gated at
  /// Apply in [_showFilterDialog], never here. Search is free. A changed key
  /// reloads page 0 server-side, so sort/filter/search cover the whole folder.
  BookPaginationKey get _currentPaginationKey {
    final filterState = ref.read(folderFilterProvider(_folderFilterKey));
    return BookPaginationKey(
      folderId: widget.folder.id,
      isSubscribed: _isSubscribed,
      filter: filterState.filter,
      search: filterState.searchQuery.trim(),
      tags: filterState.selectedTags,
    );
  }

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
    // No explicit reset needed: the provider is keyed by folder+filter+search
    // and auto-disposes on pop, so opening the folder loads a fresh page 0.
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _search.dispose();
    _chrome.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.offset;
    // Trigger load more when within 200px of the bottom.
    if (currentScroll >= maxScroll - 200) {
      final key = _currentPaginationKey;
      final bookState = ref.read(bookGamesPaginatedProvider(key)).valueOrNull;
      if (bookState == null || !bookState.hasMore || bookState.isLoadingMore) {
        return;
      }
      ref.read(bookGamesPaginatedProvider(key).notifier).loadMore();
    }
  }

  FolderFilterNotifier get _folderFilter =>
      ref.read(folderFilterProvider(_folderFilterKey).notifier);

  void _openBoard() {
    HapticFeedbackService.medium();
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => GamebaseExplorerScreen.scoped()));
  }

  void _toggleTagFilter(String tag) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    HapticFeedbackService.light();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    ref
        .read(folderFilterProvider(_folderFilterKey).notifier)
        .toggleTag(trimmed);
  }

  Future<void> _refreshCurrentBook({bool includeTagCounts = true}) async {
    await ref
        .read(bookGamesPaginatedProvider(_currentPaginationKey).notifier)
        .refresh();
    if (includeTagCounts) {
      ref.invalidate(folderTagCountsProvider(_tagCountsKey));
    }
  }

  Future<void> _showFilterDialog() async {
    HapticFeedbackService.buttonPress();
    final current = ref.read(folderFilterProvider(_folderFilterKey)).filter;
    final result = await showGameFilterDialog(
      context: context,
      currentFilter: current,
      // Format (OTB/Online) is TWIC-only and doesn't apply to saved
      // analyses; Status (Live/Completed) doesn't either since stored games
      // are always finished. Sort takes the Status slot.
      showFormatFilter: false,
      showLiveFilter: false,
      showSortSection: true,
      // Color filter removed for databases; multi-key sort with per-key
      // direction stays enabled.
      showColorFilter: false,
      showSortDirection: true,
    );
    if (result == null || !mounted) return;

    // Premium gate fires only when a non-default filter or sort is applied;
    // Reset (pops a default filter) and Cancel never pop paywall.
    final isPremiumChange = result.hasActiveFilters || result.hasActiveSorts;
    if (isPremiumChange) {
      final unlocked = await requirePremiumGuard(context, ref);
      if (!unlocked || !mounted) return;
    }
    ref
        .read(folderFilterProvider(_folderFilterKey).notifier)
        .applyFilter(result);
  }

  Future<void> _removeAnalysis(SavedAnalysis analysis) async {
    if (_removingIds.contains(analysis.id)) return;

    HapticFeedbackService.medium();
    _removingIds.add(analysis.id);

    final repository = ref.read(libraryRepositoryProvider);
    try {
      // Hard delete the row so the free-tier save counter (which sums
      // all user_saved_analyses rows, folder or not) reflects reality.
      // Previously we set folder_id = NULL which kept the row alive and
      // accumulated phantom orphans that still counted toward the cap.
      await repository.deleteSavedAnalysis(analysis.id);

      if (!mounted) return;
      // Refresh the paginated list after removal.
      unawaited(_refreshCurrentBook());
      // Library home cards cache per-folder game counts; without this
      // invalidation they keep showing the pre-delete number until app restart.
      ref.invalidate(folderAnalysisCountProvider);
      ref.invalidate(libraryFoldersStreamProvider);

      // Snapshot the deleted analysis so Undo can re-insert it. The new
      // row gets a fresh id; chess_game / analysis_state / variation
      // comments / move nags are preserved so the user's work survives.
      final snapshot = analysis;
      final targetFolderId = widget.folder.id;
      final messenger = ScaffoldMessenger.of(context);

      Future<void> undo() async {
        try {
          final now = DateTime.now();
          final restored = SavedAnalysis(
            id: '',
            userId: snapshot.userId,
            folderId: targetFolderId,
            title: snapshot.title,
            sourceGameId: snapshot.sourceGameId,
            sourceTournamentId: snapshot.sourceTournamentId,
            chessGame: snapshot.chessGame,
            analysisState: snapshot.analysisState,
            variationComments: snapshot.variationComments,
            moveNags: snapshot.moveNags,
            lastViewedPosition: snapshot.lastViewedPosition,
            tags: snapshot.tags,
            notes: snapshot.notes,
            isFavorite: snapshot.isFavorite,
            createdAt: snapshot.createdAt,
            updatedAt: now,
          );
          await repository.createSavedAnalysis(
            restored,
            savedAt: snapshot.createdAt,
          );
          if (!mounted) return;
          unawaited(_refreshCurrentBook());
          ref.invalidate(folderAnalysisCountProvider);
          ref.invalidate(libraryFoldersStreamProvider);
        } catch (e, st) {
          // The game is off the server by now: this snack is the only way
          // back to it.
          talker.handle(e, st);
          if (!messenger.mounted) return;
          showAppSnackOn(
            messenger,
            userFacingError(e, fallback: 'Could not bring the game back.'),
            tone: AppSnackTone.danger,
            actionLabel: 'Try again',
            onAction: undo,
            duration: const Duration(seconds: 10),
          );
        }
      }

      showAppSnackOn(
        messenger,
        'Removed from "${widget.folder.name}"',
        actionLabel: 'Undo',
        onAction: undo,
      );
    } catch (e, st) {
      talker.handle(e, st);
      if (!mounted) return;
      showAppSnack(
        context,
        userFacingError(
          e,
          fallback: 'Could not remove this item. Please try again.',
        ),
        tone: AppSnackTone.danger,
      );
    } finally {
      _removingIds.remove(analysis.id);
    }
  }

  Future<void> _handlePlusButton() async {
    HapticFeedbackService.light();
    final choice = await showAddToLibrarySheet(
      context,
      title: 'Add to "$_currentFolderName"',
      showCreateDatabase: _isFolder,
      createDatabaseTitle: 'Create Folder or Database',
      createDatabaseSubtitle: 'Add a subfolder or a database here',
      showImports: _isDatabase,
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case AddToLibraryChoice.createDatabase:
        await _handleCreateChildNode();
      case AddToLibraryChoice.importPgn:
        await _handleImportPgnFromClipboard();
      case AddToLibraryChoice.pickPgnFile:
        await _handlePickPgnFile();
    }
  }

  Future<void> _handlePickPgnFile() async {
    if (!await ensurePgnImportAccess(context) || !context.mounted) return;
    FilePickerResult? result;
    try {
      result = await RestartSafety.instance.during(
        () => FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pgn'],
          withData: false,
        ),
      );
    } catch (_) {
      try {
        result = await RestartSafety.instance.during(
          () => FilePicker.platform.pickFiles(type: FileType.any),
        );
      } catch (e, st) {
        talker.handle(e, st);
        if (!mounted) return;
        showAppSnack(
          context,
          userFacingError(
            e,
            fallback: 'Could not open the file picker. Please try again.',
          ),
          tone: AppSnackTone.danger,
        );
        return;
      }
    }

    final path = result?.files.singleOrNull?.path;
    if (path == null || path.isEmpty) return;
    if (!mounted) return;
    await PgnFileIntakeService.instance.ingestPgnFileFromContext(
      context: context,
      path: path,
      sourceLabel: 'device file',
      initialFolderId: widget.folder.id,
    );
    if (!mounted) return;
    unawaited(_refreshCurrentBook());
    ref.invalidate(folderAnalysisCountProvider);
    ref.invalidate(libraryFoldersStreamProvider);
  }

  Future<void> _handleImportPgnFromClipboard() async {
    if (!await ensurePgnImportAccess(context) || !context.mounted) return;
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text?.trim();
    if (text == null || text.isEmpty) {
      if (!mounted) return;
      showAppSnack(context, 'Clipboard is empty. Copy a PGN first.');
      return;
    }

    final parsed = parsePgnsToChessGames(text);
    if (parsed.isEmpty) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Clipboard does not contain a valid PGN',
        tone: AppSnackTone.danger,
      );
      return;
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PgnImportPreviewScreen(
          games: parsed.map((e) => e.chessGame).toList(),
          initialFolderId: widget.folder.id,
          sourceLabel: 'clipboard',
        ),
      ),
    );
    if (!mounted) return;
    // Refresh in case games were saved into this folder from the sheet.
    unawaited(_refreshCurrentBook());
    ref.invalidate(folderAnalysisCountProvider);
    ref.invalidate(libraryFoldersStreamProvider);
  }

  Future<void> _handleCreateChildNode() async {
    final data = await showCreateFolderDialog(
      context,
      initialParentId: widget.folder.id,
      lockToParent: true,
      defaultToDatabase: true,
    );
    if (data == null || data.name.trim().isEmpty) return;
    if (data.nodeType == LibraryFolder.nodeTypeDatabase) {
      if (!mounted || !await canCreateMoreDatabases(context)) return;
    }

    try {
      await ref
          .read(libraryRepositoryProvider)
          .createFolder(
            name: data.name,
            parentId: data.parentId,
            nodeType: data.nodeType,
          );
      logLibraryFolderCreated(
        nodeType: data.nodeType,
        source: 'folder',
        hasParent: data.parentId != null,
      );
      ref.invalidate(libraryFoldersStreamProvider);

      if (!mounted) return;
      showAppSnack(
        context,
        '${data.nodeType == LibraryFolder.nodeTypeFolder ? 'Folder' : 'Database'} "${data.name}" created',
      );
    } catch (e, st) {
      talker.handle(e, st);
      if (!mounted) return;
      showAppSnack(
        context,
        userFacingError(
          e,
          fallback: 'Could not create this item. Please try again.',
        ),
        tone: AppSnackTone.danger,
      );
    }
  }

  Future<void> _handleRename() async {
    HapticFeedbackService.light();
    final nextName = await showRenameFolderDialog(
      context,
      currentName: _currentFolderName,
    );
    final name = nextName?.trim();
    if (name == null || name.isEmpty || name == _currentFolderName) return;

    try {
      final repo = ref.read(libraryRepositoryProvider);
      await repo.updateFolder(
        widget.folder.copyWith(name: name, updatedAt: DateTime.now()),
      );
      ref.invalidate(libraryFoldersStreamProvider);
      if (!mounted) return;
      HapticFeedbackService.success();
      setState(() {
        _overrideFolderName = name;
      });
      showAppSnack(context, 'Renamed to "$name"');
    } catch (e, st) {
      talker.handle(e, st);
      if (!mounted) return;
      HapticFeedbackService.error();
      showAppSnack(
        context,
        userFacingError(
          e,
          fallback: 'Could not rename this item. Please try again.',
        ),
        tone: AppSnackTone.danger,
      );
    }
  }

  Future<void> _handleExportPgn() async {
    HapticFeedbackService.medium();

    final repo = ref.read(libraryRepositoryProvider);
    // Children are child nodes directly under this folder. Empty for
    // leaf / sub-level folders, which cleanly degrades to a single-file
    // export via the tree helper.
    final childFolders = ref.read(
      childLibraryFoldersProvider(widget.folder.id),
    );
    final dialogController = _ExportProgressController();

    // Show the progress dialog (non-dismissible) while export runs.
    final dialogFuture = showAlertModal<void>(
      context: context,
      barrierDismissible: false,
      child: _ExportProgressDialog(controller: dialogController),
    );

    List<FolderPgnFile>? files;
    Object? error;
    try {
      files = await exportFolderTreeAsPgnFiles(
        repo: repo,
        rootFolder: widget.folder,
        childFolders: childFolders,
        rootShareToken: widget.folder.shareToken,
        onProgress: (processed, total) {
          dialogController.update(processed: processed, total: total);
        },
      );
    } catch (e, st) {
      talker.handle(e, st);
      error = e;
    }

    // Dismiss the progress dialog.
    dialogController.close();
    await dialogFuture;

    if (!mounted) return;

    if (error != null || files == null || files.isEmpty) {
      showAppSnack(
        context,
        error != null
            ? userFacingError(
                error,
                fallback: 'Export failed. Please try again.',
              )
            : 'Nothing to export here',
        tone: AppSnackTone.danger,
      );
      return;
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final xFiles = <XFile>[];
      for (final entry in files) {
        final file = File('${tempDir.path}/${entry.filename}');
        await file.writeAsString(entry.pgn);
        xFiles.add(XFile(file.path, mimeType: 'application/x-chess-pgn'));
      }

      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final origin = box != null
          ? box.localToGlobal(Offset.zero) & box.size
          : const Rect.fromLTWH(0, 0, 1, 1);

      final subject = xFiles.length > 1
          ? '${widget.folder.name} - Chessever PGN (${xFiles.length} files)'
          : '${widget.folder.name} - Chessever PGN';

      final shared = await Share.shareXFiles(
        xFiles,
        subject: subject,
        sharePositionOrigin: origin,
      );
      Telemetry.log(TelemetryEvents.pgnExported, {
        'object': 'folder',
        'method': 'share',
        'files_count': xFiles.length,
        'result': shared.status == ShareResultStatus.success
            ? 'completed'
            : shared.status == ShareResultStatus.dismissed
            ? 'dismissed'
            : 'unknown',
      });
      HapticFeedbackService.success();
    } catch (e, st) {
      talker.handle(e, st);
      if (!mounted) return;
      showAppSnack(
        context,
        userFacingError(e, fallback: 'Could not share this. Please try again.'),
        tone: AppSnackTone.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch the inputs that feed the pagination key so a filter/sort/search
    // change rebuilds and swaps to the matching server query.
    final filterState = ref.watch(folderFilterProvider(_folderFilterKey));
    final bookAsync = ref.watch(
      bookGamesPaginatedProvider(_currentPaginationKey),
    );
    // Search is applied server-side; this is only for child-folder filtering
    // and empty-state messaging.
    final query = filterState.searchQuery.trim().toLowerCase();
    final searchLabel = _isDatabase ? 'Search games' : 'Search folders';
    final bookState = bookAsync.valueOrNull;
    final childFolders = ref.watch(
      childLibraryFoldersProvider(widget.folder.id),
    );
    final liveTagCounts = _isDatabase
        ? ref.watch(folderTagCountsProvider(_tagCountsKey)).valueOrNull
        : null;
    if (liveTagCounts != null) {
      _lastTagCounts = liveTagCounts;
    }
    final folderTagCounts = liveTagCounts ?? _lastTagCounts;
    if (bookState != null) {
      _searchable = !_isEmptyFolder(bookState, childFolders, filterState);
    }
    final searchable = _searchable ?? false;

    return SearchModeHost(
      controller: _search,
      chrome: _chrome,
      debounce: const Duration(milliseconds: 250),
      // The query runs server-side over the whole folder, an emptied field
      // at once; closing the search drops it, and the filters and tags stay.
      onQuery: (query) => _folderFilter.searchGames(query),
      onClose: () => _folderFilter.clearSearch(),
      child: Scaffold(
        key: e2eKey(E2eIds.folderContentsRoot),
        backgroundColor: context.colors.background,
        // The search floats in the thumb's reach, as on every list, once
        // the folder's first page says there is something to search
        // ([_searchable]): an empty folder shows its empty state with
        // nothing floating over it, before or after that page lands. It
        // stays mounted while searching: the host hides it, and the glass
        // flies back into it as the search closes.
        floatingActionButton: SlidingFabs(
          controller: _chrome,
          child: ListenableBuilder(
            listenable: _search,
            builder: (context, _) => !searchable && !_search.isSearching
                ? const SizedBox.shrink()
                : InkFabStack(
                    children: [
                      SearchInkFab(
                        key: const ValueKey('folder_search_fab'),
                        label: searchLabel,
                      ),
                    ],
                  ),
          ),
        ),
        body: ScreenWrapper(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ResponsiveHelper.isTablet
                    ? ResponsiveHelper.contentMaxWidth
                    : double.infinity,
              ),
              child: Column(
                children: [
                  CollapsingChrome(
                    controller: _chrome,
                    statusInset: MediaQuery.viewPaddingOf(context).top + 4.h,
                    child: SearchModeHeaderSlot(
                      header: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildHeader(context, bookAsync, filterState),
                          SizedBox(height: SearchHeaderMetrics.bottomGap),
                        ],
                      ),
                      // The chevron and Filters stay where the header has
                      // them; the title and the other actions give way to
                      // the field.
                      search: SearchModeHeader(
                        hintText: searchLabel,
                        textFieldKey: const ValueKey('folder_search_field'),
                        closeKey: const ValueKey('folder_search_close'),
                        trailing: [
                          if (_isDatabase) _buildFiltersButton(filterState),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ScrollChromeRegion(
                      controller: _chrome,
                      child: _buildSavedGames(
                        bookAsync,
                        query,
                        filterState: filterState,
                        childFolders: childFolders,
                        folderTagCounts: folderTagCounts,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The database's Filters, counted (filters and sorts together): ending
  /// the header, and the search header at the same spot, where it holds
  /// still as the search opens and closes.
  Widget _buildFiltersButton(FolderFilterState filterState) {
    final filter = filterState.filter;
    return SearchModeShared(
      id: SearchModeFilterButton,
      child: SearchModeFilterButton(
        label: 'Filter games',
        count: filter.activeFilterCount + filter.activeSortCount,
        onTap: _showFilterDialog,
      ),
    );
  }

  /// The chevron where the search header puts its own, the folder's name
  /// centred in the pushed page's title voice ([PageTitle]), and its
  /// actions ending on the gutter: the board, Add, the rarer actions in one
  /// menu, and on a database its Filters, which the search header keeps at
  /// the same spot.
  Widget _buildHeader(
    BuildContext context,
    AsyncValue<PaginatedBookState> bookAsync,
    FolderFilterState filterState,
  ) {
    final bool showExport =
        _isDatabase && (bookAsync.valueOrNull?.totalCount ?? 0) > 0;
    final bool showRename = !_isSubscribed;
    final bool showAdd = !_isSubscribed;
    final bool showPublish = libraryFolderCanPublish(widget.folder);
    // Board, Add and the tree stay in the bar; the rarer actions share one
    // menu so the title keeps its room beside them on a phone.
    final moreActions = <LibraryMenuAction>[
      if (showExport)
        LibraryMenuAction(
          icon: Icons.ios_share_rounded,
          label: 'Export as PGN',
          onSelected: _handleExportPgn,
        ),
      if (showRename)
        LibraryMenuAction(
          icon: Icons.edit_rounded,
          label: 'Rename',
          onSelected: _handleRename,
        ),
      if (showPublish)
        LibraryMenuAction(
          icon: Icons.publish_rounded,
          label: 'Publish / edit collection',
          onSelected: () => openLibraryBookEditor(context, widget.folder),
        ),
    ];
    const target = BoxConstraints.tightFor(width: 44, height: 44);

    return PageBackRow(
      title: PageTitle(_currentFolderName),
      actions: [
        if (_isDatabase)
          IconButton(
            key: e2eKey(E2eIds.databaseBoardButton),
            onPressed: _openBoard,
            tooltip: 'Open Board',
            padding: EdgeInsets.zero,
            constraints: target,
            icon: BoardNavigationIcon(
              size: 20.sp,
              semanticsLabel: 'Open Board',
            ),
          ),
        if (showAdd)
          IconButton(
            onPressed: _handlePlusButton,
            tooltip: 'Add games',
            padding: EdgeInsets.zero,
            constraints: target,
            icon: Icon(
              Icons.add_rounded,
              color: context.colors.textPrimary,
              size: 24.ic,
            ),
          ),
        if (moreActions.isNotEmpty)
          CardMoreButton(
            key: const ValueKey('folder_more_actions'),
            tooltip: 'More actions',
            vertical: true,
            color: context.colors.textPrimary,
            size: 22.ic,
            actions: (_) => moreActions,
          ),
        // Build Tree is off here: opening trees belong to My Prep, where
        // they track one player's preparation. It would join these actions
        // as a `BuildTreeButton(compact: true, target:
        // LibraryFolderTreeTarget(...))` while the database holds games.
        if (_isDatabase) _buildFiltersButton(filterState),
      ],
    );
  }

  /// The top of the list: on a database, how many games it holds (or how
  /// many match the search and filters), and its tag filters, which stay
  /// with the list while it is searched.
  Widget _buildListHead(
    AsyncValue<PaginatedBookState> bookAsync, {
    required FolderFilterState filterState,
    required Map<String, int> folderTagCounts,
  }) {
    if (!_isDatabase) return SizedBox(height: 8.h);
    final totalCount = bookAsync.valueOrNull?.totalCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (totalCount != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              SearchHeaderMetrics.gutter,
              4.h,
              SearchHeaderMetrics.gutter,
              4.h,
            ),
            child: Text(
              totalCount == 1 ? '1 game' : '$totalCount games',
              style: AppTypography.textXsRegular.copyWith(
                color: context.colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        _buildTagQuickFilters(
          selectedTags: filterState.selectedTags,
          counts: folderTagCounts,
        ),
      ],
    );
  }

  Widget _buildTagQuickFilters({
    required Set<String> selectedTags,
    required Map<String, int> counts,
  }) {
    if (counts.isEmpty && selectedTags.isEmpty) {
      return const SizedBox.shrink();
    }

    // No "All" chip — empty selection IS "all". PM explicitly removed it.
    final chips = <Widget>[];

    final canonicalLabels = <String>{};
    for (final tag in kLikeTags) {
      canonicalLabels.add(tag.label);
      final count = counts[tag.label] ?? 0;
      final isSelected = selectedTags.contains(tag.label);
      if (count == 0 && !isSelected) continue;
      chips.add(
        _DatabaseTagFilterChip(
          label: tag.label,
          count: count,
          selected: isSelected,
          color: tag.color,
          onTap: () => _toggleTagFilter(tag.label),
        ),
      );
    }

    final legacyTags =
        counts.entries
            .where((entry) => !canonicalLabels.contains(entry.key))
            .toList()
          ..sort((a, b) {
            final byCount = b.value.compareTo(a.value);
            return byCount != 0 ? byCount : a.key.compareTo(b.key);
          });
    for (final entry in legacyTags) {
      final isSelected = selectedTags.contains(entry.key);
      if (entry.value == 0 && !isSelected) continue;
      chips.add(
        _DatabaseTagFilterChip(
          label: entry.key,
          count: entry.value,
          selected: isSelected,
          color: context.colors.textSecondary,
          onTap: () => _toggleTagFilter(entry.key),
        ),
      );
    }

    // Edge-to-edge horizontal scroll. 48h holds the chip's selected-state
    // scale-up without vertical clipping; listview padding (not parent
    // padding) keeps the first/last chip 16w in but lets content scroll
    // straight off-screen.
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: SizedBox(
        height: 48.h,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: 16.w),
          physics: const BouncingScrollPhysics(),
          itemCount: chips.length,
          separatorBuilder: (_, __) => SizedBox(width: 8.w),
          itemBuilder: (_, i) => Center(child: chips[i]),
        ),
      ),
    );
  }

  /// Nothing in the folder (no games, no folders, nothing more to page in)
  /// and nothing narrowing it: the page shows its empty state, and there is
  /// nothing for the floating search to search.
  bool _isEmptyFolder(
    PaginatedBookState bookState,
    List<LibraryFolder> childFolders,
    FolderFilterState filterState,
  ) =>
      (!_isDatabase || bookState.games.isEmpty) &&
      childFolders.isEmpty &&
      !bookState.hasMore &&
      filterState.searchQuery.trim().isEmpty &&
      !filterState.filter.hasActiveFilters &&
      filterState.selectedTags.isEmpty;

  Widget _buildSavedGames(
    AsyncValue<PaginatedBookState> bookAsync,
    String query, {
    required FolderFilterState filterState,
    required List<LibraryFolder> childFolders,
    required Map<String, int> folderTagCounts,
  }) {
    return RefreshIndicator(
      onRefresh: () async {
        HapticFeedbackService.medium();
        await _refreshCurrentBook();
      },
      color: context.colors.textPrimary,
      backgroundColor: context.colors.surface,
      child: bookAsync.when(
        data: (bookState) {
          // Search, structured filter, and sort all run SERVER-SIDE
          // (library_repository.getSavedAnalysesPaginated over the denormalized
          // columns), so this page is already the final, ordered slice for the
          // WHOLE folder - no client-side filtering/sorting here.
          final filteredAnalyses = _isDatabase
              ? bookState.games
              : const <SavedAnalysis>[];
          final hasActiveFilters = filterState.filter.hasActiveFilters;
          final hasActiveTag = filterState.selectedTags.isNotEmpty;

          // Child folders aren't part of the games query, so filter them by the
          // search term here for display.
          final filteredFolders = childFolders.where((f) {
            if (query.isEmpty) return true;
            return f.name.toLowerCase().contains(query);
          }).toList();

          if (_isEmptyFolder(bookState, childFolders, filterState)) {
            return _buildEmptySavedState();
          }
          if (filteredAnalyses.isEmpty &&
              filteredFolders.isEmpty &&
              (query.isNotEmpty || hasActiveFilters || hasActiveTag)) {
            return _buildEmptySearchState(
              bookAsync,
              filterState,
              folderTagCounts: folderTagCounts,
            );
          }

          // Filtering/sorting is server-side now, so the loading tail works
          // even with an active filter/search (the server paginates matches).
          final showLoadingTail = bookState.hasMore;
          final gutter = 16.w;
          // The head (count and tags), then the rows, then the room the
          // floating search needs at the end.
          final itemCount =
              1 +
              filteredFolders.length +
              filteredAnalyses.length +
              (showLoadingTail ? 1 : 0) +
              1;

          return ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.zero,
            itemCount: itemCount,
            itemBuilder: (context, rawIndex) {
              // 0. The count and the tag filters, edge to edge.
              if (rawIndex == 0) {
                return Padding(
                  padding: EdgeInsets.only(bottom: 8.h),
                  child: _buildListHead(
                    bookAsync,
                    filterState: filterState,
                    folderTagCounts: folderTagCounts,
                  ),
                );
              }
              // Last. Clear of the floating search button; the room gives
              // way on the search's own timeline while it is open.
              if (rawIndex == itemCount - 1) {
                return SearchModeListEnd(
                  base: 12.h,
                  buttons: InkFabStack.reach(context),
                );
              }
              final index = rawIndex - 1;
              // 1. Show child nodes first
              if (index < filteredFolders.length) {
                final folder = filteredFolders[index];
                return Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8.h),
                  child: FolderCard(folder: folder, isExpanded: true),
                );
              }

              // 2. Show Games
              final analysisIndex = index - filteredFolders.length;
              if (analysisIndex < filteredAnalyses.length) {
                final analysis = filteredAnalyses[analysisIndex];

                // Subscribed: read-only cards (no swipe-to-remove)
                if (_isSubscribed) {
                  return Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12.h),
                    child: BookSavedGameCard(
                      analysis: analysis,
                      tagCounts: folderTagCounts,
                      readOnly: true,
                      onTap: () async {
                        await loadSavedAnalysisWithSwiping(
                          context,
                          filteredAnalyses,
                          analysisIndex,
                          readOnly: true,
                        );
                      },
                    ),
                  );
                }

                // Owned: swipe-to-remove enabled
                return Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12.h),
                  child: SwipeActionCard(
                    dismissKey: ValueKey(analysis.id),
                    backgroundColor: context.isLightTheme
                        ? context.colors.danger
                        : kRedColor,
                    icon: Icons.delete_outline_rounded,
                    onAction: () async => _removeAnalysis(analysis),
                    behavior: SwipeActionBehavior.dismiss,
                    child: BookSavedGameCard(
                      analysis: analysis,
                      tagCounts: folderTagCounts,
                      onDelete: () => _removeAnalysis(analysis),
                      onChanged: () {
                        if (mounted) unawaited(_refreshCurrentBook());
                      },
                      onTap: () async {
                        await loadSavedAnalysisWithSwiping(
                          context,
                          filteredAnalyses,
                          analysisIndex,
                        );
                        if (!mounted) return;
                        await _refreshCurrentBook();
                      },
                    ),
                  ),
                );
              }

              // 3. Loading indicator at the bottom
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 16.h),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              );
            },
          );
        },
        loading: () => Center(
          child: CircularProgressIndicator(color: context.colors.textPrimary),
        ),
        error: (e, _) => Center(
          child: Text(
            userFacingError(e),
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.danger,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptySavedState() {
    if (_isDatabase) {
      return _EmptyDatabase(
        // A followed database is filled by its owner.
        onImport: _isSubscribed ? null : _handlePlusButton,
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open_rounded,
            size: 64.sp,
            color: context.colors.textPrimary.withValues(alpha: 0.1),
          ),
          SizedBox(height: 16.h),
          Text(
            'This folder is empty',
            style: AppTypography.textMdMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          if (!_isSubscribed) ...[
            SizedBox(height: 8.h),
            Text(
              'Create a folder or database here.',
              style: AppTypography.textSmRegular.copyWith(
                color: context.textInk(0.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The search, the filters or the tags leave nothing: the one no-matches
  /// line every searched list shows, where the first row would be, under
  /// the count and the tags (still there to turn off), with the way back.
  Widget _buildEmptySearchState(
    AsyncValue<PaginatedBookState> bookAsync,
    FolderFilterState filterState, {
    required Map<String, int> folderTagCounts,
  }) {
    final filtered =
        filterState.filter.hasActiveFilters ||
        filterState.selectedTags.isNotEmpty;
    return ListView(
      padding: EdgeInsets.zero,
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        _buildListHead(
          bookAsync,
          filterState: filterState,
          folderTagCounts: folderTagCounts,
        ),
        SearchNoMatches(
          query: filterState.searchQuery,
          subject: _isDatabase ? 'games' : 'folders',
          filtered: filtered,
          // Filters and tags go together; otherwise the words go and the
          // search stays open to type again. The action plays its haptic.
          onClear: filtered
              ? () {
                  _folderFilter
                    ..clearFilter()
                    ..clearTags();
                }
              : _search.text.clear,
        ),
      ],
    );
  }
}

/// A database with no games yet: where they come from, in the board's own
/// save mark, and [onImport] for those kept elsewhere.
class _EmptyDatabase extends StatelessWidget {
  const _EmptyDatabase({required this.onImport});

  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    final onImport = this.onImport;
    final hint = AppTypography.textSmRegular.copyWith(
      color: context.colors.textSecondary,
    );
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 24.h),
        child: Column(
          children: [
            ChessDatabaseGlyph(color: context.colors.textTertiary, size: 56.sp),
            SizedBox(height: 16.h),
            Text(
              'No games yet',
              style: AppTypography.textLgMedium.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
            if (onImport != null) ...[
              SizedBox(height: 6.h),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 270.w),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Open a game and tap '),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          Icons.save_outlined,
                          size: 18.sp,
                          color: context.colors.textPrimary,
                          semanticLabel: 'Save',
                        ),
                      ),
                      const TextSpan(text: ' on the board to save it here.'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  style: hint,
                ),
              ),
              SizedBox(height: 20.h),
              AppButton.secondary(
                key: const ValueKey('empty_database_import'),
                text: 'Import PGN',
                width: 180.w,
                height: 44.h,
                onPressed: onImport,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DatabaseTagFilterChip extends StatelessWidget {
  const _DatabaseTagFilterChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // No dot anymore — chip carries its tag identity via a low-key tinted
    // fill + colored border. Selected pops with a brighter fill and stronger
    // border.
    final background = selected
        ? color.withValues(alpha: 0.22)
        : color.withValues(alpha: 0.08);
    final borderColor = selected
        ? (context.isLightTheme
              ? legibleHueInk(
                  context,
                  color,
                  minContrast: 3,
                  on: Color.alphaBlend(background, colors.background),
                )
              : color.withValues(alpha: 0.85))
        : color.withValues(alpha: 0.32);

    return AnimatedScale(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      scale: selected ? 1.03 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20.br),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 38.h,
            padding: EdgeInsets.symmetric(horizontal: 12.w),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(20.br),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 170.w),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textXsMedium.copyWith(
                      color: selected
                          ? colors.textPrimary
                          : colors.textPrimary.withValues(alpha: 0.72),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (count != null) ...[
                  SizedBox(width: 7.w),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: EdgeInsets.symmetric(
                      horizontal: 6.w,
                      vertical: 2.h,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? color.withValues(alpha: 0.18)
                          : colors.textPrimary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(999.br),
                    ),
                    child: Text(
                      count.toString(),
                      style: AppTypography.textXsMedium.copyWith(
                        color: selected
                            ? colors.textPrimary
                            : context.textInk(0.55),
                        fontSize: 10.sp,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared state for the export progress dialog. The dialog listens to a
/// `ValueListenable<_ExportProgress>` so progress updates from the export
/// pipeline don't rebuild the whole screen.
class _ExportProgress {
  final int processed;
  final int total;
  final bool done;
  const _ExportProgress({
    required this.processed,
    required this.total,
    this.done = false,
  });

  double get fraction {
    if (total <= 0) return 0;
    return (processed / total).clamp(0.0, 1.0);
  }
}

class _ExportProgressController extends ValueNotifier<_ExportProgress> {
  _ExportProgressController()
    : super(const _ExportProgress(processed: 0, total: 0));

  void update({required int processed, required int total}) {
    value = _ExportProgress(processed: processed, total: total);
  }

  void close() {
    value = _ExportProgress(
      processed: value.processed,
      total: value.total,
      done: true,
    );
  }
}

class _ExportProgressDialog extends StatefulWidget {
  const _ExportProgressDialog({required this.controller});

  final _ExportProgressController controller;

  @override
  State<_ExportProgressDialog> createState() => _ExportProgressDialogState();
}

class _ExportProgressDialogState extends State<_ExportProgressDialog> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    final progress = widget.controller.value;
    if (progress.done) {
      Navigator.of(context, rootNavigator: true).maybePop();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.controller.value;
    final label = progress.total > 0
        ? 'Exporting ${progress.processed} / ${progress.total} games...'
        : 'Preparing export...';

    return PopupGlass(
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
      borderRadius: BorderRadius.circular(16.br),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 16.sp,
                height: 16.sp,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.colors.accentText,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.textSmMedium.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 14.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(4.br),
            child: LinearProgressIndicator(
              value: progress.total > 0 ? progress.fraction : null,
              backgroundColor: context.colors.textPrimary.withValues(
                alpha: 0.08,
              ),
              valueColor: AlwaysStoppedAnimation<Color>(
                context.colors.accentText,
              ),
              minHeight: 6.h,
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            progress.total > 0
                ? '${(progress.fraction * 100).toStringAsFixed(0)}%'
                : '',
            style: AppTypography.textXsRegular.copyWith(
              color: context.textInk(0.55),
            ),
          ),
        ],
      ),
    );
  }
}
