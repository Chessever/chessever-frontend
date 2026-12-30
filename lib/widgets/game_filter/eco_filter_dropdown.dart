import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/eco_openings.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/search/search_clear_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Shared opening hierarchy used by the filter and collection catalog.
class EcoBrowseNode {
  EcoBrowseNode({
    required this.suggestion,
    required this.depth,
    required this.ancestorIds,
  });

  final OpeningSearchSuggestion suggestion;
  final int depth;
  final List<String> ancestorIds;
  final List<EcoBrowseNode> children = <EcoBrowseNode>[];
}

Map<String, List<EcoBrowseNode>> buildEcoBrowseTree(
  List<OpeningSearchSuggestion> suggestions,
) {
  final grouped = <String, List<OpeningSearchSuggestion>>{};
  for (final suggestion in suggestions) {
    final category = suggestion.filter.categoryLetter;
    if (category != null) {
      grouped.putIfAbsent(category, () => []).add(suggestion);
    }
  }

  final result = <String, List<EcoBrowseNode>>{};
  for (final entry in grouped.entries) {
    final nodesById = <String, EcoBrowseNode>{};
    final parentById = <String, OpeningSearchSuggestion?>{};
    final unique = <_BrowseFacts>[];
    final seenIds = <String>{};
    for (final suggestion in entry.value) {
      if (seenIds.add(suggestion.id)) unique.add(_BrowseFacts(suggestion));
    }
    // Only a family can be a parent; the order among them is kept, so ties
    // still go to the first one met.
    final families = [
      for (final facts in unique)
        if (facts.isFamily) facts,
    ];

    for (final child in unique) {
      final suggestion = child.suggestion;
      _BrowseFacts? nearestParent;
      for (final candidate in families) {
        if (candidate.suggestion.id == suggestion.id) continue;
        if (candidate.codeCount <= child.codeCount ||
            !child.codes.every(candidate.codeSet.contains)) {
          continue;
        }
        if (child.isFamily && !_moveCompatible(candidate, child)) continue;
        if (nearestParent == null ||
            _compareParentCandidates(candidate, nearestParent, child: child) <
                0) {
          nearestParent = candidate;
        }
      }
      parentById[suggestion.id] = nearestParent?.suggestion;
    }

    List<String> ancestorsFor(OpeningSearchSuggestion suggestion) {
      final ancestors = <String>[];
      var parent = parentById[suggestion.id];
      final visited = <String>{suggestion.id};
      while (parent != null && visited.add(parent.id)) {
        ancestors.insert(0, parent.id);
        parent = parentById[parent.id];
      }
      return ancestors;
    }

    final factsById = <String, _BrowseFacts>{
      for (final facts in unique) facts.suggestion.id: facts,
    };
    for (final facts in unique) {
      final ancestors = ancestorsFor(facts.suggestion);
      nodesById[facts.suggestion.id] = EcoBrowseNode(
        suggestion: facts.suggestion,
        depth: ancestors.length,
        ancestorIds: ancestors,
      );
    }

    final roots = <EcoBrowseNode>[];
    for (final facts in unique) {
      final node = nodesById[facts.suggestion.id]!;
      final parent = parentById[facts.suggestion.id];
      if (parent == null) {
        roots.add(node);
      } else {
        nodesById[parent.id]?.children.add(node);
      }
    }
    _sortBrowseNodes(roots, factsById);
    result[entry.key] = roots;
  }
  return result;
}

/// What the tree's rules read of one suggestion, looked up once: every
/// [GameEcoFilter] getter behind them scans the ECO families again, and the
/// parent search and the sort ask them thousands of times.
class _BrowseFacts {
  _BrowseFacts(this.suggestion)
    : isFamily = suggestion.isFamily,
      codes = suggestion.filter.exactEcoCodes,
      start = _rangeNumber(suggestion, start: true),
      end = _rangeNumber(suggestion, start: false),
      title = suggestion.fullTitle.toLowerCase() {
    codeSet = codes.toSet();
  }

  final OpeningSearchSuggestion suggestion;
  final bool isFamily;
  final List<String> codes;
  late final Set<String> codeSet;
  final int start;
  final int end;
  final String title;

  int get codeCount => codes.length;
  List<String> get movePath => suggestion.movePath;

  static int _rangeNumber(
    OpeningSearchSuggestion suggestion, {
    required bool start,
  }) {
    final family = EcoOpenings.getFamily(suggestion.filter.code);
    final code =
        (start ? family?.rangeStart : family?.rangeEnd) ??
        suggestion.filter.code!;
    return int.parse(code.substring(1));
  }
}

bool _moveCompatible(_BrowseFacts candidate, _BrowseFacts child) =>
    candidate.movePath.isEmpty ||
    child.movePath.isEmpty ||
    EcoOpenings.isMovePrefix(candidate.movePath, child.movePath);

int _compareParentCandidates(
  _BrowseFacts left,
  _BrowseFacts right, {
  required _BrowseFacts child,
}) {
  final leftCompatible = _moveCompatible(left, child);
  final rightCompatible = _moveCompatible(right, child);
  if (leftCompatible != rightCompatible) return leftCompatible ? -1 : 1;
  final scopeSize = left.codeCount.compareTo(right.codeCount);
  final moveDepth = right.movePath.length.compareTo(left.movePath.length);
  if (child.isFamily) {
    if (scopeSize != 0) return scopeSize;
    if (moveDepth != 0) return moveDepth;
  } else {
    if (moveDepth != 0) return moveDepth;
    if (scopeSize != 0) return scopeSize;
  }
  return _compareBrowseSuggestions(left, right);
}

void _sortBrowseNodes(
  List<EcoBrowseNode> nodes,
  Map<String, _BrowseFacts> factsById,
) {
  nodes.sort(
    (left, right) => _compareBrowseSuggestions(
      factsById[left.suggestion.id]!,
      factsById[right.suggestion.id]!,
    ),
  );
  for (final node in nodes) {
    _sortBrowseNodes(node.children, factsById);
  }
}

int _compareBrowseSuggestions(_BrowseFacts left, _BrowseFacts right) {
  final start = left.start.compareTo(right.start);
  if (start != 0) return start;
  if (left.isFamily != right.isFamily) return left.isFamily ? -1 : 1;
  if (left.isFamily && right.isFamily) {
    final widerFirst = right.codeCount.compareTo(left.codeCount);
    if (widerFirst != 0) return widerFirst;
  }
  final end = left.end.compareTo(right.end);
  if (end != 0) return end;
  final name = left.title.compareTo(right.title);
  if (name != 0) return name;
  return left.suggestion.id.compareTo(right.suggestion.id);
}

/// The Opening dropdown's browse tree, one per app session for each
/// variant ([exactCodesOnly] leaves the families out). The catalog it is
/// built from never changes, so no popup pays for it twice; the first
/// popup to need it either finds it warmed ([warmEcoFilterBrowseTree]) or
/// builds it there and then.
Map<String, List<EcoBrowseNode>> ecoFilterBrowseTree({
  bool exactCodesOnly = false,
}) => _ecoFilterTrees[exactCodesOnly] ??= _ecoFilterTree(exactCodesOnly);

/// [ecoFilterBrowseTree] when it is already built, without building it.
Map<String, List<EcoBrowseNode>>? ecoFilterBrowseTreeIfReady({
  bool exactCodesOnly = false,
}) => _ecoFilterTrees[exactCodesOnly];

final Map<bool, Map<String, List<EcoBrowseNode>>> _ecoFilterTrees = {};
final Map<bool, Future<void>> _ecoFilterTreeWarmups = {};

Map<String, List<EcoBrowseNode>> _ecoFilterTree(bool exactCodesOnly) {
  final suggestions = browseOpeningSuggestions();
  return buildEcoBrowseTree(
    exactCodesOnly
        ? suggestions.where((s) => !s.isFamily).toList(growable: false)
        : suggestions,
  );
}

/// Builds [ecoFilterBrowseTree] on a background isolate, once per session,
/// so expanding Opening never stalls a frame. A no-op once it is built or
/// building; on the web (no isolates) the tree is built when first opened.
Future<void> warmEcoFilterBrowseTree({bool exactCodesOnly = false}) {
  if (kIsWeb || _ecoFilterTrees.containsKey(exactCodesOnly)) {
    return Future.value();
  }
  return _ecoFilterTreeWarmups[exactCodesOnly] ??=
      compute(
        _ecoFilterTree,
        exactCodesOnly,
        debugLabel: 'ECO browse tree',
      ).then<void>(
        (tree) => _ecoFilterTrees.putIfAbsent(exactCodesOnly, () => tree),
        // A failed warm-up only means the first expand builds the tree itself.
        onError: (Object _) => _ecoFilterTreeWarmups.remove(exactCodesOnly),
      );
}

/// Searchable opening filter with parent families, exact ECO choices, and
/// named variations.
class EcoFilterDropdown extends StatefulWidget {
  const EcoFilterDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.exactCodesOnly = false,
  });

  /// Limit choices to exact codes for catalogs that do not accept ECO families.
  final bool exactCodesOnly;
  final GameEcoFilter value;
  final ValueChanged<GameEcoFilter> onChanged;

  @override
  State<EcoFilterDropdown> createState() => _EcoFilterDropdownState();
}

class _EcoFilterDropdownState extends State<EcoFilterDropdown>
    with SingleTickerProviderStateMixin {
  bool _isExpanded = false;
  String _searchQuery = '';
  late AnimationController _animationController;
  late Animation<double> _expandAnimation;
  late Animation<double> _rotationAnimation;
  final TextEditingController _searchController = TextEditingController();
  // Collapsed Opening search must not steal route focus (which opens the
  // keyboard) when the Library ChessEver Database filter dialog appears.
  final FocusNode _searchFocusNode = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
  );
  final ScrollController _scrollController = ScrollController();

  /// Read only once the list is open: the closed dropdown (how every popup
  /// opens) never pays for the tree.
  Map<String, List<EcoBrowseNode>> get _browseRoots =>
      ecoFilterBrowseTree(exactCodesOnly: widget.exactCodesOnly);

  /// Whether the options list is built: while open and while it closes. A
  /// closed list is zero high, so building it only cost the popup's first
  /// frame.
  bool get _listBuilt => _isExpanded || !_animationController.isDismissed;
  final Set<String> _expandedCategories = <String>{};
  final Set<String> _expandedBrowseNodes = <String>{};

  // Category colors
  static const Map<String, Color> _categoryColors = {
    'A': Color(0xFF6366F1), // Indigo
    'B': Color(0xFFF59E0B), // Amber
    'C': Color(0xFF10B981), // Emerald
    'D': Color(0xFF8B5CF6), // Violet
    'E': Color(0xFFEC4899), // Pink
  };

  @override
  void initState() {
    super.initState();
    // The browse disclosure is set when the list opens
    // ([_toggleExpanded]); until then nothing reads it.
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    )..addStatusListener(_onListStatus);
    // Build the browse tree off the UI isolate once the popup is on screen,
    // so the first expand finds it ready.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        warmEcoFilterBrowseTree(exactCodesOnly: widget.exactCodesOnly);
      }
    });
    _expandAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _rotationAnimation = Tween<double>(begin: 0, end: 0.5).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void didUpdateWidget(covariant EcoFilterDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A closed list resets its disclosure when it next opens.
    if (oldWidget.value != widget.value && !_isExpanded && _listBuilt) {
      _resetBrowseDisclosure(widget.value);
    }
  }

  void _onListStatus(AnimationStatus status) {
    // Closed all the way: drop the list.
    if (status == AnimationStatus.dismissed && mounted) setState(() {});
  }

  @override
  void dispose() {
    _animationController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
      if (_isExpanded) {
        _resetBrowseDisclosure(widget.value);
        _animationController.forward();
        // Keep the search field focusable so an explicit tap can type,
        // but do not request the keyboard just because Opening expanded.
        _searchFocusNode.canRequestFocus = true;
        _searchFocusNode.skipTraversal = false;
      } else {
        _animationController.reverse();
        _searchFocusNode.unfocus();
        _searchFocusNode.canRequestFocus = false;
        _searchFocusNode.skipTraversal = true;
        _searchController.clear();
        _searchQuery = '';
      }
    });
  }

  void _selectItem(GameEcoFilter item) {
    widget.onChanged(item);
    _resetBrowseDisclosure(item);
    _toggleExpanded();
  }

  void _resetBrowseDisclosure(GameEcoFilter filter) {
    _expandedCategories.clear();
    _expandedBrowseNodes.clear();
    if (filter.isAll || filter.isUnknownEco) return;

    final category = filter.categoryLetter;
    if (category == null) return;
    _expandedCategories.add(category);

    final selected = _findBrowseNode(
      _browseRoots[category] ?? const <EcoBrowseNode>[],
      filter,
    );
    if (selected != null) {
      _expandedBrowseNodes.addAll(selected.ancestorIds);
    }
  }

  EcoBrowseNode? _findBrowseNode(
    List<EcoBrowseNode> nodes,
    GameEcoFilter filter,
  ) {
    for (final node in nodes) {
      if (node.suggestion.filter == filter) return node;
      final match = _findBrowseNode(node.children, filter);
      if (match != null) return match;
    }
    return null;
  }

  void _resetScrollOffset() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  void _toggleCategory(String category) {
    var collapsing = false;
    setState(() {
      if (!_expandedCategories.add(category)) {
        _expandedCategories.remove(category);
        collapsing = true;
      }
    });
    if (collapsing) {
      _resetScrollOffset();
    }
  }

  void _toggleBrowseNode(String id) {
    setState(() {
      if (!_expandedBrowseNodes.add(id)) {
        _expandedBrowseNodes.remove(id);
      }
    });
  }

  Color _getCategoryColor(String? letter) {
    if (letter == null) return context.colors.textPrimary;
    return _categoryColors[letter.toUpperCase()] ?? context.colors.textPrimary;
  }

  /// The category hue as TEXT or ICON ink. Dark keeps the raw hue; on paper
  /// amber, emerald and pink sit at 1.6–2.6:1, so the hue is deepened until
  /// it clears AA. [tint] is the alpha of the hue's own plate under the ink
  /// (the letter tiles and code chips), composited over the list surface.
  Color _categoryInk(String? letter, {double? tint}) {
    final color = _getCategoryColor(letter);
    return context.accentInk(
      color,
      on:
          tint == null
              ? null
              : Color.alphaBlend(
                color.withValues(alpha: tint),
                context.colors.surface,
              ),
    );
  }

  /// Letter on the full-strength category badge of the open header. Dark
  /// keeps its white letter; paper picks whichever of white or ink reads
  /// better on the hue (amber and emerald want ink, indigo and violet white).
  Color _inkOnCategoryFill(Color fill) {
    if (!context.isLightTheme) return context.colors.textPrimary;
    const white = Color(0xFFFFFFFF);
    final ink = context.colors.textPrimary;
    return wcagContrast(white, fill) >= wcagContrast(ink, fill) ? white : ink;
  }

  List<OpeningSearchSuggestion> _supportedSuggestions(
    List<OpeningSearchSuggestion> suggestions,
  ) => widget.exactCodesOnly
      ? suggestions.where((s) => !s.isFamily).toList(growable: false)
      : suggestions;

  List<OpeningSearchSuggestion> _getOpeningSuggestions() {
    final query = _searchQuery.trim();
    if (query.isEmpty) return browseOpeningSuggestions();
    return _supportedSuggestions(searchOpeningSuggestions(query));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header (collapsed state)
        GestureDetector(
          key: const ValueKey('eco-dropdown-header'),
          onTap: _toggleExpanded,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color:
                  _isExpanded
                      ? context.colors.textPrimary
                      : context.colors.surface,
              borderRadius:
                  _isExpanded
                      ? BorderRadius.vertical(top: Radius.circular(12.br))
                      : BorderRadius.circular(12.br),
              border: Border.all(
                color:
                    _isExpanded
                        ? context.colors.textPrimary.withValues(alpha: 0.2)
                        : context.colors.divider,
              ),
            ),
            child: Row(
              children: [
                // Category badge if specific code selected. The unknown-ECO
                // sentinel belongs to no A–E category, so it gets no badge.
                if (!widget.value.isAll && !widget.value.isUnknownEco) ...[
                  _buildCategoryBadge(
                    widget.value.categoryLetter!,
                    isHeader: true,
                  ),
                  SizedBox(width: 12.w),
                ],
                // Selected value text
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.value.displayText,
                        style: AppTypography.textSmMedium.copyWith(
                          color:
                              _isExpanded
                                  ? context.colors.textInverse
                                  : context.colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!widget.value.isAll &&
                          !widget.value.isUnknownEco) ...[
                        SizedBox(height: 2.h),
                        Text(
                          widget.value.openingName ?? '',
                          style: AppTypography.textXsRegular.copyWith(
                            color:
                                _isExpanded
                                    ? context.colors.textInverse.withValues(
                                      alpha: 0.6,
                                    )
                                    : context.colors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                // Chevron
                RotationTransition(
                  turns: _rotationAnimation,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20.ic,
                    color:
                        _isExpanded
                            ? context.colors.textInverse.withValues(
                              alpha: 0.7,
                            )
                            : context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Expandable options list. ExcludeFocus while collapsed so the
        // offscreen TextField cannot become the dialog's first focus.
        ExcludeFocus(
          excluding: !_isExpanded,
          child: SizeTransition(
            sizeFactor: _expandAnimation,
            alignment: Alignment.topCenter,
            child: Container(
              constraints: BoxConstraints(maxHeight: 320.h),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(12.br),
                ),
                border: Border(
                  left: BorderSide(color: context.colors.divider),
                  right: BorderSide(color: context.colors.divider),
                  bottom: BorderSide(color: context.colors.divider),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildSearchField(),
                  if (_listBuilt) Flexible(child: _buildOptionsList()),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The field's clear, as X's: the words go, the list returns to its top,
  /// and the cursor stays, or comes back if the keyboard was down.
  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (!_searchFocusNode.hasFocus && _searchFocusNode.canRequestFocus) {
      _searchFocusNode.requestFocus();
    }
  }

  Widget _buildSearchField() {
    return Container(
      padding: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 8.h),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.colors.divider.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: TextField(
        inputFormatters: shortTextOnly,
        controller: _searchController,
        focusNode: _searchFocusNode,
        autofocus: false,
        onTapOutside: (_) => _searchFocusNode.unfocus(),
        onChanged: (value) {
          setState(() => _searchQuery = value);
          _resetScrollOffset();
        },
        style: AppTypography.textSmMedium.copyWith(
          color: context.colors.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: 'Search',
          hintStyle: AppTypography.textSmRegular.copyWith(
            color: context.colors.textSecondary.withValues(alpha: 0.6),
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 18.ic,
            color: context.colors.textSecondary,
          ),
          prefixIconConstraints: BoxConstraints(minWidth: 36.w),
          // X's clear: a bare circled x, there only while the field holds
          // text, its glyph as far in from the end as the magnifier's is
          // from the start. Its slot mirrors the magnifier's, so the field
          // keeps its height and its text room as the x comes and goes.
          suffixIcon: Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              // The magnifier's centre (half its 36.w slot), less where the
              // x's centre sits in its own box.
              padding: EdgeInsetsDirectional.only(
                end:
                    18.w -
                    (SearchClearButton.endInset + SearchClearButton.glyph / 2),
              ),
              child: SearchClearButton(
                controller: _searchController,
                focusNode: _searchFocusNode,
                tooltip: 'Clear opening search',
                onTap: _clearSearch,
              ),
            ),
          ),
          suffixIconConstraints: BoxConstraints(minWidth: 36.w),
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 8.h),
        ),
      ),
    );
  }

  Widget _buildOptionsList() {
    final isBrowsing = _searchQuery.trim().isEmpty;
    final suggestions =
        isBrowsing
            ? const <OpeningSearchSuggestion>[]
            : _getOpeningSuggestions();

    if (!isBrowsing && suggestions.isEmpty) {
      final typedCharacters =
          _searchQuery.replaceAll(RegExp(r'\s+'), '').length;
      final needsMoreCharacters =
          _searchQuery.trim().isNotEmpty &&
          typedCharacters < minimumOpeningSearchCharacters;
      return Padding(
        padding: EdgeInsets.all(20.sp),
        child: Text(
          needsMoreCharacters
              ? 'Type at least $minimumOpeningSearchCharacters letters'
              : 'No openings found',
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      );
    }

    final grouped = <String, List<OpeningSearchSuggestion>>{};
    for (final suggestion in suggestions) {
      final category = suggestion.filter.categoryLetter;
      if (category == null) continue;
      grouped.putIfAbsent(category, () => []).add(suggestion);
    }
    final availableCategories = isBrowsing ? _browseRoots.keys : grouped.keys;
    final categories = <String>[
      for (final category in const ['A', 'B', 'C', 'D', 'E'])
        if (availableCategories.contains(category)) category,
    ];

    final rows = <_EcoOptionRow>[
      if (isBrowsing) const _EcoAllOpeningsRow(),
      if (isBrowsing)
        // Families and exact-code summaries share one parent-first
        // sequence inside each ECO category.
        for (final category in categories) ...[
          _EcoCategoryHeaderRow(
            category: category,
            isExpanded: _expandedCategories.contains(category),
          ),
          if (_expandedCategories.contains(category))
            for (final node in _visibleBrowseNodes(category))
              _EcoBrowseNodeRow(node),
        ]
      else
        // Search order is global relevance plus ancestry. Regrouping it
        // alphabetically by A-E would bury a strong E-family hit below
        // incidental A-code aliases.
        for (final suggestion in suggestions) _EcoSuggestionRow(suggestion),
    ];

    final shrinkWrap = rows.length <= 6;
    return Scrollbar(
      controller: _scrollController,
      thumbVisibility: true,
      radius: Radius.circular(4.br),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(overscroll: false, scrollbars: false),
        child: ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.zero,
          shrinkWrap: shrinkWrap,
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return switch (row) {
              _EcoAllOpeningsRow() => _buildAllOpeningsOption(),
              _EcoCategoryHeaderRow(:final category, :final isExpanded) =>
                _buildCategoryHeader(category, isExpanded: isExpanded),
              _EcoBrowseNodeRow(:final node) => _buildSuggestionItem(
                node.suggestion,
                treeDepth: node.depth,
                hasChildren: node.children.isNotEmpty,
                isExpanded: _expandedBrowseNodes.contains(node.suggestion.id),
                onToggle:
                    node.children.isEmpty
                        ? null
                        : () => _toggleBrowseNode(node.suggestion.id),
              ),
              _EcoSuggestionRow(:final suggestion) =>
                _buildSuggestionItem(suggestion),
            };
          },
        ),
      ),
    );
  }

  List<EcoBrowseNode> _visibleBrowseNodes(String category) {
    final visible = <EcoBrowseNode>[];

    void append(List<EcoBrowseNode> nodes) {
      for (final node in nodes) {
        visible.add(node);
        if (_expandedBrowseNodes.contains(node.suggestion.id)) {
          append(node.children);
        }
      }
    }

    append(_browseRoots[category] ?? const <EcoBrowseNode>[]);
    return visible;
  }

  Widget _buildAllOpeningsOption() {
    final isSelected = widget.value.isAll;

    return GestureDetector(
      onTap: () => _selectItem(GameEcoFilter.all),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        decoration: BoxDecoration(
          color:
              isSelected
                  ? context.colors.textPrimary.withValues(alpha: 0.05)
                  : null,
          border: Border(
            bottom: BorderSide(
              color: context.colors.divider.withValues(alpha: 0.5),
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 28.w,
              height: 28.w,
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6.br),
              ),
              child: Icon(
                Icons.grid_view_rounded,
                size: 16.ic,
                color: context.colors.textPrimary.withValues(alpha: 0.8),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                'All Openings',
                style: AppTypography.textSmMedium.copyWith(
                  color: context.colors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_rounded,
                size: 18.ic,
                color: context.colors.textPrimary,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryHeader(String category, {required bool isExpanded}) {
    final color = _getCategoryColor(category);
    final categoryInfo = EcoOpenings.getCategory(category);

    return Semantics(
      button: true,
      expanded: isExpanded,
      label:
          '${isExpanded ? 'Collapse' : 'Expand'} ECO $category, '
          '${categoryInfo?.name ?? ''}',
      child: InkWell(
        key: ValueKey('eco-category-$category'),
        onTap: () => _toggleCategory(category),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.05),
            border: Border(
              bottom: BorderSide(color: color.withValues(alpha: 0.15)),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 24.w,
                height: 24.w,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4.br),
                ),
                alignment: Alignment.center,
                child: Text(
                  category,
                  style: AppTypography.textSmBold.copyWith(
                    color: _categoryInk(category, tint: 0.2),
                    fontSize: 12.f,
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  categoryInfo?.name ?? '',
                  style: AppTypography.textSmMedium.copyWith(
                    color: _categoryInk(category),
                  ),
                ),
              ),
              AnimatedRotation(
                turns: isExpanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20.ic,
                  color: _categoryInk(category),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuggestionItem(
    OpeningSearchSuggestion suggestion, {
    int? treeDepth,
    bool hasChildren = false,
    bool isExpanded = false,
    VoidCallback? onToggle,
  }) {
    final code = suggestion.filter.code!;
    final color = _getCategoryColor(suggestion.filter.categoryLetter);
    final isSelected = widget.value == suggestion.filter;
    final hierarchyParts = suggestion.fullTitle.split(' › ');
    final hierarchyDepth = hierarchyParts.length - 1;
    final depth = treeDepth ?? hierarchyDepth;
    final visibleDepth = depth > 3 ? 3 : depth;
    final displayTitle = hierarchyParts.last;
    final supportingText =
        hierarchyParts.length > 1
            ? hierarchyParts.take(hierarchyParts.length - 1).join(' › ')
            : '';

    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Select ${suggestion.fullTitle}, ECO ${suggestion.codeLabel}',
      child: GestureDetector(
        key: ValueKey(
          suggestion.isFamily
              ? 'eco-family-$code'
              : suggestion.isAggregate
              ? 'eco-code-$code'
              : 'eco-line-${suggestion.id}',
        ),
        onTap: () => _selectItem(suggestion.filter),
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: BoxConstraints(minHeight: 54.h),
          padding: EdgeInsets.fromLTRB(
            16.w + visibleDepth * 6.w,
            8.h,
            16.w,
            8.h,
          ),
          decoration: BoxDecoration(
            color: isSelected ? color.withValues(alpha: 0.08) : null,
            border: Border(
              bottom: BorderSide(
                color: context.colors.divider.withValues(alpha: 0.3),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 62.w,
                constraints: const BoxConstraints(minHeight: 26),
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color:
                      isSelected
                          ? color.withValues(alpha: 0.2)
                          : color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4.br),
                  border: Border.all(
                    color: color.withValues(alpha: isSelected ? 0.4 : 0.2),
                    width: 0.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  suggestion.codeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: AppTypography.textXsBold.copyWith(
                    color: _categoryInk(
                      suggestion.filter.categoryLetter,
                      tint: isSelected ? 0.28 : 0.2,
                    ),
                    fontSize: 10.f,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      style: AppTypography.textSmRegular.copyWith(
                        color: context.colors.textPrimary.withValues(
                          alpha: isSelected ? 1.0 : 0.9,
                        ),
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (supportingText.isNotEmpty) ...[
                      SizedBox(height: 2.h),
                      Text(
                        supportingText,
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.colors.textSecondary,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (isSelected) ...[
                SizedBox(width: 8.w),
                Icon(
                  Icons.check_rounded,
                  size: 16.ic,
                  color: _categoryInk(suggestion.filter.categoryLetter),
                ),
              ],
              if (hasChildren) ...[
                SizedBox(width: 4.w),
                IconButton(
                  key: ValueKey('eco-expand-${suggestion.id}'),
                  onPressed: onToggle,
                  tooltip:
                      '${isExpanded ? 'Collapse' : 'Expand'} '
                      '${suggestion.fullTitle}',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  padding: EdgeInsets.zero,
                  icon: AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20.ic,
                      color: _categoryInk(suggestion.filter.categoryLetter),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryBadge(String letter, {bool isHeader = false}) {
    final color = _getCategoryColor(letter);
    final isExpanded = isHeader && _isExpanded;

    return Container(
      width: 28.w,
      height: 28.w,
      decoration: BoxDecoration(
        color: isExpanded ? color : color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6.br),
        border: Border.all(
          color: color.withValues(alpha: isExpanded ? 0.3 : 0.4),
          width: 1,
        ),
      ),
      child: Center(
        child: Text(
          letter,
          style: AppTypography.textSmBold.copyWith(
            color:
                isExpanded
                    ? _inkOnCategoryFill(color)
                    : _categoryInk(letter, tint: 0.15),
            fontSize: 13.f,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

sealed class _EcoOptionRow {
  const _EcoOptionRow();
}

final class _EcoAllOpeningsRow extends _EcoOptionRow {
  const _EcoAllOpeningsRow();
}

final class _EcoCategoryHeaderRow extends _EcoOptionRow {
  const _EcoCategoryHeaderRow({
    required this.category,
    required this.isExpanded,
  });

  final String category;
  final bool isExpanded;
}

final class _EcoBrowseNodeRow extends _EcoOptionRow {
  const _EcoBrowseNodeRow(this.node);

  final EcoBrowseNode node;
}

final class _EcoSuggestionRow extends _EcoOptionRow {
  const _EcoSuggestionRow(this.suggestion);

  final OpeningSearchSuggestion suggestion;
}
