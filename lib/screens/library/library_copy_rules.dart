/// "How readers get it" and "Copy and save" on the Library publishing
/// screen (CONTRACT §8, §10 and §11.2): who reads the collection and what it
/// costs, who may copy or save its games, how much of a game a copy holds,
/// and each game's own copy level. Saved through the console route for this
/// one collection, never by the Library publication (§2.5). Ported from the
/// desktop app's `collection_offer_fields.dart` and the console's per-game
/// Copy control.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever2/repository/gamebase/collections/collection_copy_settings.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';

/// Words for the modes, as the author reads them.
String collectionOfferModeLabel(CollectionMode mode) => switch (mode) {
  CollectionMode.free => 'Free for everyone',
  CollectionMode.premium => 'Premium members',
  CollectionMode.premiumOrPaid => 'Free with Premium, or buy it',
  CollectionMode.paid => 'Sold to everyone',
  CollectionMode.paidDiscount => 'Sold, Premium pays less',
};

/// The line under each mode: who reads and who pays.
String collectionOfferModeDetail(CollectionMode mode) => switch (mode) {
  CollectionMode.free => 'Every reader opens it, with no popup.',
  CollectionMode.premium =>
    'Premium members read it. Others can watch an ad or subscribe.',
  CollectionMode.premiumOrPaid =>
    'Premium members read it free. Others buy it at your price or subscribe.',
  CollectionMode.paid =>
    'Everyone buys it at your price, Premium members included.',
  CollectionMode.paidDiscount =>
    'Everyone buys it. Premium members pay an exclusive lower price.',
};

/// The console's names for the copy levels.
String collectionCopyLevelLabel(CollectionCopyLevel level) => switch (level) {
  CollectionCopyLevel.full => 'Moves and analysis',
  CollectionCopyLevel.moves => 'Moves only',
  CollectionCopyLevel.none => 'Not copyable',
};

/// The PGN access choices (CONTRACT §12), as the author reads them.
String collectionPgnAccessLabel(CollectionPgnAccess access) => switch (access) {
  CollectionPgnAccess.restricted => 'Restricted',
  CollectionPgnAccess.open => 'Open',
};

/// The line under each PGN access choice.
String collectionPgnAccessDetail(CollectionPgnAccess access) =>
    switch (access) {
      CollectionPgnAccess.restricted =>
        'Nobody can copy, share or save the PGN. Only you and ChessEver.',
      CollectionPgnAccess.open =>
        'Readers you choose can copy or save the PGN.',
    };

/// Who decides for an open collection's games (CONTRACT §12).
String collectionCopyScopeLabel(CollectionCopyScope scope) => switch (scope) {
  CollectionCopyScope.collection => 'Whole collection',
  CollectionCopyScope.perGame => 'Each game',
};

/// The line under each scope choice.
String collectionCopyScopeDetail(CollectionCopyScope scope) => switch (scope) {
  CollectionCopyScope.collection =>
    'The same copy and save rules apply to every game.',
  CollectionCopyScope.perGame => 'Choose who may copy each game.',
};

/// Who may copy one game, as the author reads it (CONTRACT §12).
String collectionGameAccessLabel(CollectionGameAccess access) =>
    switch (access) {
      CollectionGameAccess.restricted => 'Restricted',
      CollectionGameAccess.buyers => 'Buyers',
      CollectionGameAccess.everyone => 'Everyone',
    };

/// One game's Copy choice: the book default, or a level of its own.
enum LibraryGameCopyChoice {
  bookDefault,
  full,
  moves,
  none;

  /// The level written for this choice; null removes the game's entry.
  CollectionCopyLevel? get level => switch (this) {
    LibraryGameCopyChoice.bookDefault => null,
    LibraryGameCopyChoice.full => CollectionCopyLevel.full,
    LibraryGameCopyChoice.moves => CollectionCopyLevel.moves,
    LibraryGameCopyChoice.none => CollectionCopyLevel.none,
  };

  static LibraryGameCopyChoice of(CollectionCopyLevel? override) =>
      switch (override) {
        null => LibraryGameCopyChoice.bookDefault,
        CollectionCopyLevel.full => LibraryGameCopyChoice.full,
        CollectionCopyLevel.moves => LibraryGameCopyChoice.moves,
        CollectionCopyLevel.none => LibraryGameCopyChoice.none,
      };

  /// "Book default (Moves only)" names what the default is now.
  String label(CollectionCopyLevel bookLevel) => switch (level) {
    null => 'Book default (${collectionCopyLevelLabel(bookLevel)})',
    final level => collectionCopyLevelLabel(level),
  };
}

class LibraryCopyRules extends ConsumerStatefulWidget {
  const LibraryCopyRules({
    super.key,
    required this.bookId,
    this.enabled = true,
    this.published,
  });

  /// The collection the folder became.
  final String bookId;
  final bool enabled;

  /// Whether the book is live in Collections, as the hosting screen knows
  /// it now; null reads the console's status.
  final bool? published;

  @override
  ConsumerState<LibraryCopyRules> createState() => _LibraryCopyRulesState();
}

class _LibraryCopyRulesState extends ConsumerState<LibraryCopyRules> {
  CollectionOfferSettings? _saved;
  CollectionOfferSettings? _draft;
  bool _loading = false;
  bool _saving = false;
  String? _loadError;
  bool _blocked = false;

  List<CollectionCopyGame>? _games;
  bool _gamesLoading = false;
  String? _gamesError;
  final Set<String> _selected = {};
  final Set<String> _gameBusy = {};
  LibraryGameCopyChoice _bulk = LibraryGameCopyChoice.bookDefault;
  bool _bulkBusy = false;
  CollectionGameAccess _bulkAccess = CollectionGameAccess.restricted;
  bool _bulkAccessBusy = false;
  int _shown = 30;

  CollectionCopySettingsClient get _client =>
      ref.read(collectionCopySettingsClientProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(LibraryCopyRules oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookId != widget.bookId) {
      _games = null;
      _gamesError = null;
      _shown = 30;
      _selected.clear();
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _blocked = false;
    });
    try {
      final settings = await _client.load(widget.bookId);
      if (!mounted) return;
      setState(() {
        _saved = settings;
        _draft = settings;
      });
    } on CollectionCopySettingsException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _blocked = e.notAllowed || e.unavailable;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _loadError = "Couldn't load these settings. Retry when connected.",
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _update(
    CollectionOfferSettings Function(CollectionOfferSettings draft) change,
  ) {
    final draft = _draft;
    if (draft == null || _saving || !widget.enabled) return;
    setState(() => _draft = change(draft));
  }

  void _setRules({
    CollectionGroupRule? copy,
    CollectionGroupRule? save,
    CollectionCopyLevel? analysis,
    CollectionPgnAccess? access,
    CollectionCopyScope? scope,
  }) => _update((draft) {
    // copyWith keeps every stored value the caller did not touch: closing
    // PGN access keeps the groups, the scope and the analysis as they were.
    return draft.copyWith(
      copyRules: draft.copyRules.copyWith(
        copy: copy,
        save: save,
        analysis: analysis,
        access: access,
        scope: scope,
      ),
    );
  });

  void _pickAccess(CollectionPgnAccess? access) {
    if (access == null) return;
    _setRules(access: access);
  }

  void _pickScope(CollectionCopyScope? scope) {
    if (scope == null) return;
    _setRules(scope: scope);
  }

  void _pickMode(CollectionMode? mode) {
    if (mode == null) return;
    _update((draft) {
      if (draft.mode == mode) return draft;
      final price = draft.priceTier;
      var member = draft.premiumPriceTier;
      if (mode.hasPremiumPrice &&
          price != null &&
          member != null &&
          member >= price) {
        member = null;
      }
      return draft.copyWith(
        mode: mode,
        priceTier: () => price,
        premiumPriceTier: () => member,
      );
    });
  }

  Future<void> _save() async {
    final before = _saved;
    final after = _draft;
    if (before == null || after == null || _saving) return;
    final offerChanged = !after.sameOfferAs(before);
    final copyChanged = after.copyRules != before.copyRules;
    if (!offerChanged && !copyChanged) return;
    // An offer that is not ready never holds back the copy rules: they are
    // saved on their own and the offer stays in the draft (§11.2).
    final problem = offerChanged ? after.problem : null;
    if (problem != null && !copyChanged) {
      showAppSnack(context, problem, tone: AppSnackTone.danger);
      return;
    }
    final sendOffer = offerChanged && problem == null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final wasPublished = _published(before);
    setState(() => _saving = true);
    var copySaved = false;
    var offerSaved = false;
    try {
      // Copy first, alone: it keeps a published book published (§10.2),
      // and still applies when the offer is refused.
      if (copyChanged) {
        await _client.saveCopyRules(widget.bookId, after.copyRules);
        copySaved = true;
      }
      if (sendOffer) {
        await _client.saveOffer(widget.bookId, after);
        offerSaved = true;
      }
      final fresh = await _client.load(widget.bookId);
      if (!mounted) return;
      setState(() {
        _saved = fresh;
        _draft = problem == null ? fresh : _withOffer(fresh, after);
        _followBook(fresh.copyRules.analysis);
      });
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          problem != null
              ? 'Copy rules saved. $problem'
              : offerChanged && wasPublished
              ? 'Saved. ChessEver reviews the new offer before readers see it again.'
              : offerChanged
              ? 'Saved. ChessEver reviews it with the collection.'
              : 'Saved. The copy rules apply now.',
          tone: problem != null ? AppSnackTone.danger : AppSnackTone.success,
        );
      }
    } on CollectionCopySettingsException catch (e) {
      if (mounted && (copySaved || offerSaved)) {
        // What went through stays saved; what did not stays in the draft.
        setState(() {
          var saved = before;
          if (copySaved) saved = saved.copyWith(copyRules: after.copyRules);
          if (offerSaved) saved = _withOffer(saved, after);
          _saved = saved;
          _followBook(saved.copyRules.analysis);
        });
      }
      if (messenger != null) {
        showAppSnackOn(messenger, e.message, tone: AppSnackTone.danger);
      }
    } catch (_) {
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          "Couldn't save. Your choices are still here. Retry when connected.",
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// [base] with [offer]'s mode and prices.
  static CollectionOfferSettings _withOffer(
    CollectionOfferSettings base,
    CollectionOfferSettings offer,
  ) => base.copyWith(
    mode: offer.mode,
    priceTier: () => offer.priceTier,
    premiumPriceTier: () => offer.premiumPriceTier,
  );

  /// Live in Collections: the screen's answer once it has one (it changes
  /// when the author publishes or unpublishes here), else the console's.
  bool _published(CollectionOfferSettings saved) =>
      widget.published ?? saved.isPublished;

  /// Games with no level of their own follow the book's new level.
  void _followBook(CollectionCopyLevel bookLevel) {
    final games = _games;
    if (games == null) return;
    _games = [
      for (final game in games)
        game.override == null ? game.withOverride(null, bookLevel) : game,
    ];
  }

  Future<void> _loadGames() async {
    setState(() {
      _gamesLoading = true;
      _gamesError = null;
    });
    try {
      final games = await _client.loadGames(widget.bookId);
      if (!mounted) return;
      setState(() {
        _games = games;
        _selected.removeWhere((id) => !games.any((g) => g.id == id));
      });
    } on CollectionCopySettingsException catch (e) {
      if (mounted) setState(() => _gamesError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _gamesError = "Couldn't load the games. Retry when connected.",
        );
      }
    } finally {
      if (mounted) setState(() => _gamesLoading = false);
    }
  }

  Future<void> _setGames(
    Set<String> ids,
    LibraryGameCopyChoice choice, {
    bool bulk = false,
  }) async {
    final saved = _saved;
    if (saved == null || ids.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _gameBusy.addAll(ids);
      if (bulk) _bulkBusy = true;
    });
    try {
      await _client.setGameCopy(widget.bookId, ids, choice.level);
      if (!mounted) return;
      setState(() {
        _games = [
          for (final game in _games ?? const <CollectionCopyGame>[])
            ids.contains(game.id)
                ? game.withOverride(choice.level, saved.copyRules.analysis)
                : game,
        ];
      });
      if (messenger != null && ids.length > 1) {
        showAppSnackOn(
          messenger,
          '${ids.length} games: ${choice.label(saved.copyRules.analysis)}.',
          tone: AppSnackTone.success,
        );
      }
    } on CollectionCopySettingsException catch (e) {
      if (messenger != null) {
        showAppSnackOn(messenger, e.message, tone: AppSnackTone.danger);
      }
      // A chunk may have gone through before one failed: read it back.
      if (ids.length > kGameCopyMaxEntries && mounted) {
        unawaited(_loadGames());
      }
    } catch (_) {
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          "Couldn't save the game's copy setting. Retry when connected.",
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _gameBusy.removeAll(ids);
          _bulkBusy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('library_copy_rules'),
      padding: EdgeInsets.only(bottom: 20.sp),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _content(context),
      ),
    );
  }

  TextStyle _hint(BuildContext context) =>
      AppTypography.textXsRegular.copyWith(color: context.textInk(0.55));

  Widget _heading(BuildContext context, String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: AppTypography.textSmMedium.copyWith(
        color: context.colors.textPrimary,
        fontSize: 15.f,
        height: 20 / 15,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: AppTypography.textSmMedium.copyWith(
      color: context.colors.textPrimary,
    ),
  );

  List<Widget> _content(BuildContext context) {
    final draft = _draft;
    final saved = _saved;
    if (draft == null || saved == null) {
      return [
        _heading(context, 'Copy and save'),
        SizedBox(height: 6.sp),
        if (_loading)
          const LinearProgressIndicator()
        else ...[
          Text(_loadError ?? '', style: _hint(context)),
          if (!_blocked)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => unawaited(_load()),
                child: const Text('Retry'),
              ),
            ),
        ],
      ];
    }
    final enabled = widget.enabled && !_saving;
    final offerChanged = !draft.sameOfferAs(saved);
    final changed = offerChanged || draft.copyRules != saved.copyRules;
    final modes = [
      for (final mode in kCollectionOfferModes)
        if (!mode.isPaid || draft.paidEnabled || saved.mode == mode) mode,
    ];
    return [
      _heading(context, 'How readers get it'),
      SizedBox(height: 4.sp),
      Text(
        'Who reads it and what it costs. ChessEver approves every collection '
        'before readers see it.',
        style: _hint(context),
      ),
      SizedBox(height: 8.sp),
      RadioGroup<CollectionMode>(
        groupValue: draft.mode,
        onChanged: _pickMode,
        child: Column(
          children: [
            for (final mode in modes)
              RadioListTile<CollectionMode>(
                key: ValueKey('book_offer_mode_${mode.apiValue}'),
                value: mode,
                enabled: enabled && (!mode.isPaid || draft.paidEnabled),
                contentPadding: EdgeInsets.zero,
                title: Text(collectionOfferModeLabel(mode)),
                subtitle: Text(collectionOfferModeDetail(mode)),
              ),
          ],
        ),
      ),
      if (!draft.paidEnabled)
        Text(
          'Selling collections is not open yet. Free and Premium are '
          'available now.',
          style: _hint(context),
        ),
      if (draft.mode.isPaid) ...[
        SizedBox(height: 8.sp),
        _priceField(
          context,
          key: 'book_offer_price',
          label: 'Price',
          value: draft.priceTier,
          tiers: [for (var t = 1; t <= kCollectionLadderTiers; t++) t],
          enabled: enabled,
          onChanged: (tier) => _update((draft) {
            final member = draft.premiumPriceTier;
            return draft.copyWith(
              priceTier: () => tier,
              premiumPriceTier: () =>
                  member != null && member < tier ? member : null,
            );
          }),
        ),
        if (draft.mode.hasPremiumPrice) ...[
          SizedBox(height: 8.sp),
          _priceField(
            context,
            key: 'book_offer_premium_price',
            label: 'Premium price',
            value: draft.premiumPriceTier,
            tiers: [for (var t = 1; t < (draft.priceTier ?? 1); t++) t],
            enabled: enabled && (draft.priceTier ?? 0) > 1,
            onChanged: (tier) => _update(
              (draft) => draft.copyWith(premiumPriceTier: () => tier),
            ),
          ),
        ],
        SizedBox(height: 6.sp),
        Text(
          'Prices in US dollars. Buyers keep it for good; a new price applies '
          'to new sales only.',
          style: _hint(context),
        ),
      ],
      SizedBox(height: 20.sp),
      _heading(context, 'Copy and save'),
      SizedBox(height: 4.sp),
      Text(
        'Choose who may copy or export the PGN, and who may save the games '
        'to their Library.',
        style: _hint(context),
      ),
      SizedBox(height: 10.sp),
      _label(context, 'PGN access'),
      SizedBox(height: 4.sp),
      RadioGroup<CollectionPgnAccess>(
        groupValue: draft.copyRules.access,
        onChanged: _pickAccess,
        child: Column(
          children: [
            for (final access in CollectionPgnAccess.values)
              RadioListTile<CollectionPgnAccess>(
                key: ValueKey(
                  'book_pgn_access_${access == CollectionPgnAccess.open ? 'open' : 'restricted'}',
                ),
                value: access,
                enabled: enabled,
                contentPadding: EdgeInsets.zero,
                title: Text(collectionPgnAccessLabel(access)),
                subtitle: Text(collectionPgnAccessDetail(access)),
              ),
          ],
        ),
      ),
      if (!draft.copyRules.isOpen) ...[
        Text(
          'Your copy, save and per-game choices are kept. They apply again '
          'when you open PGN access.',
          style: _hint(context),
        ),
      ] else ...[
        SizedBox(height: 10.sp),
        _label(context, 'Who decides'),
        SizedBox(height: 4.sp),
        RadioGroup<CollectionCopyScope>(
          groupValue: draft.copyRules.scope,
          onChanged: _pickScope,
          child: Column(
            children: [
              for (final scope in CollectionCopyScope.values)
                RadioListTile<CollectionCopyScope>(
                  key: ValueKey(
                    'book_copy_scope_${scope == CollectionCopyScope.perGame ? 'per_game' : 'collection'}',
                  ),
                  value: scope,
                  enabled: enabled,
                  contentPadding: EdgeInsets.zero,
                  title: Text(collectionCopyScopeLabel(scope)),
                  subtitle: Text(collectionCopyScopeDetail(scope)),
                ),
            ],
          ),
        ),
        if (draft.copyRules.isPerGame) ...[
          Text(
            'Each game has its own rule below. Save first, then set each '
            'game. The groups and levels you chose before are kept.',
            style: _hint(context),
          ),
        ] else ...[
          SizedBox(height: 10.sp),
          _groups(
            context,
            title: 'Copy games',
            keyPrefix: 'book_copy_games',
            rule: draft.copyRules.copy,
            enabled: enabled,
            onChanged: (rule) => _setRules(copy: rule),
          ),
          SizedBox(height: 10.sp),
          _groups(
            context,
            title: 'Save to Library',
            keyPrefix: 'book_save_games',
            rule: draft.copyRules.save,
            enabled: enabled,
            onChanged: (rule) => _setRules(save: rule),
          ),
          SizedBox(height: 12.sp),
          _label(context, 'A copy includes'),
          SizedBox(height: 8.sp),
          // The switcher has no disabled state of its own: an archived book
          // or a save in flight must not show a choice that is not taken.
          IgnorePointer(
            ignoring: !enabled,
            child: Opacity(
              opacity: enabled ? 1 : 0.5,
              child: SegmentedSwitcher(
                key: const ValueKey('book_copy_analysis'),
                options: [
                  collectionCopyLevelLabel(CollectionCopyLevel.full),
                  collectionCopyLevelLabel(CollectionCopyLevel.moves),
                ],
                currentSelection:
                    draft.copyRules.analysis == CollectionCopyLevel.moves
                    ? 1
                    : 0,
                onSelectionChanged: (i) => _setRules(
                  analysis: i == 1
                      ? CollectionCopyLevel.moves
                      : CollectionCopyLevel.full,
                ),
              ),
            ),
          ),
          SizedBox(height: 6.sp),
          Text(
            draft.copyRules.analysis == CollectionCopyLevel.moves
                ? 'Headers and the main line. No comments, variations or marks.'
                : 'Comments, variations and marks, as published.',
            style: _hint(context),
          ),
        ],
      ],
      if (offerChanged && _published(saved)) ...[
        SizedBox(height: 12.sp),
        Text(
          'This collection is live. Changing who reads it or its price takes '
          'it out of Collections until ChessEver approves it again. Buyers '
          'keep their copy. Copy and save changes apply at once.',
          key: const ValueKey('book_offer_review_note'),
          style: AppTypography.textXsRegular.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
      ],
      SizedBox(height: 12.sp),
      Row(
        children: [
          if (changed)
            TextButton(
              onPressed: _saving ? null : () => setState(() => _draft = saved),
              child: const Text('Undo changes'),
            ),
          const Spacer(),
          FilledButton(
            key: const ValueKey('book_copy_rules_save'),
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.textPrimary,
              foregroundColor: context.colors.background,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12.br),
              ),
              textStyle: AppTypography.textSmMedium,
            ),
            onPressed: changed && enabled ? () => unawaited(_save()) : null,
            child: Text(
              _saving
                  ? 'Saving…'
                  : offerChanged && _published(saved)
                  ? 'Save and send for review'
                  : 'Save',
            ),
          ),
        ],
      ),
      SizedBox(height: 16.sp),
      ..._perGame(context, saved),
    ];
  }

  Widget _priceField(
    BuildContext context, {
    required String key,
    required String label,
    required int? value,
    required List<int> tiers,
    required bool enabled,
    required ValueChanged<int> onChanged,
  }) => DropdownButtonFormField<int>(
    // Keyed by the value, so an undo or a cleared price shows at once.
    key: ValueKey('$key-$value-${tiers.length}'),
    initialValue: tiers.contains(value) ? value : null,
    decoration: InputDecoration(labelText: label),
    hint: const Text('Choose a price'),
    items: [
      for (final tier in tiers)
        DropdownMenuItem(value: tier, child: Text(collectionTierLabel(tier))),
    ],
    onChanged: enabled
        ? (tier) {
            if (tier != null) onChanged(tier);
          }
        : null,
  );

  /// "Copy games" or "Save to Library": one checkbox per reader group.
  /// Buyers is never disabled, whatever the mode (buyers may be off even for
  /// sold books, and on for a book that is not sold yet).
  Widget _groups(
    BuildContext context, {
    required String title,
    required String keyPrefix,
    required CollectionGroupRule rule,
    required bool enabled,
    required ValueChanged<CollectionGroupRule> onChanged,
  }) {
    Widget box(
      String key,
      String label,
      String? hint,
      bool value,
      CollectionGroupRule next,
    ) => CheckboxListTile(
      key: ValueKey('${keyPrefix}_$key'),
      value: value,
      enabled: enabled,
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(label),
      subtitle: hint == null ? null : Text(hint),
      onChanged: (_) => onChanged(next),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, title),
        box(
          'free',
          'Free readers',
          null,
          rule.free,
          CollectionGroupRule(
            free: !rule.free,
            premium: rule.premium,
            buyers: rule.buyers,
          ),
        ),
        box(
          'premium',
          'Premium members',
          null,
          rule.premium,
          CollectionGroupRule(
            free: rule.free,
            premium: !rule.premium,
            buyers: rule.buyers,
          ),
        ),
        box(
          'buyers',
          'Buyers',
          'Only for sold collections',
          rule.buyers,
          CollectionGroupRule(
            free: rule.free,
            premium: rule.premium,
            buyers: !rule.buyers,
          ),
        ),
      ],
    );
  }

  Future<void> _setGameAccess(
    Set<String> ids,
    CollectionGameAccess access, {
    bool bulk = false,
  }) async {
    if (ids.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _gameBusy.addAll(ids);
      if (bulk) _bulkAccessBusy = true;
    });
    try {
      await _client.setGameAccess(widget.bookId, ids, access);
      if (!mounted) return;
      setState(() {
        _games = [
          for (final game in _games ?? const <CollectionCopyGame>[])
            ids.contains(game.id) ? game.withAccessOverride(access) : game,
        ];
      });
      if (messenger != null && ids.length > 1) {
        showAppSnackOn(
          messenger,
          '${ids.length} games: ${collectionGameAccessLabel(access)}.',
          tone: AppSnackTone.success,
        );
      }
    } on CollectionCopySettingsException catch (e) {
      if (messenger != null) {
        showAppSnackOn(messenger, e.message, tone: AppSnackTone.danger);
      }
      // A chunk may have gone through before one failed: read it back.
      if (ids.length > kGameAccessMaxEntries && mounted) {
        unawaited(_loadGames());
      }
    } catch (_) {
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          "Couldn't save the game's access setting. Retry when connected.",
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _gameBusy.removeAll(ids);
          _bulkAccessBusy = false;
        });
      }
    }
  }

  /// The per-game section, by the saved scope (§12): restricted books have
  /// no per-game controls, a whole-collection book keeps each game's copy
  /// level, and an each-game book sets who may copy each game. The section
  /// follows the saved rules because its writes go to the server at once.
  List<Widget> _perGame(BuildContext context, CollectionOfferSettings saved) {
    if (!saved.copyRules.isOpen) {
      return [
        _label(context, 'Copy, game by game'),
        SizedBox(height: 4.sp),
        Text(
          'PGN access is restricted, so no game can be copied, shared or '
          'saved. Open PGN access above, save, then set each game here.',
          style: _hint(context),
        ),
      ];
    }
    if (saved.copyRules.isPerGame) return _perGameAccess(context, saved);
    return _perGameCopy(context, saved);
  }

  List<Widget> _perGameAccess(
    BuildContext context,
    CollectionOfferSettings saved,
  ) {
    final games = _games;
    if (games == null) {
      return [
        _label(context, 'Who may copy each game'),
        SizedBox(height: 4.sp),
        Text(
          'Restricted games cannot be copied, shared or saved. Buyers '
          'games can be copied by readers who bought this collection. '
          'Everyone games can be copied by every reader who can read it.',
          style: _hint(context),
        ),
        if (_gamesLoading)
          Padding(
            padding: EdgeInsets.only(top: 8.sp),
            child: const LinearProgressIndicator(),
          )
        else ...[
          if (_gamesError != null)
            Padding(
              padding: EdgeInsets.only(top: 6.sp),
              child: Text(_gamesError!, style: _hint(context)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('book_copy_games_open'),
              onPressed: widget.enabled ? () => unawaited(_loadGames()) : null,
              child: Text(_gamesError == null ? 'Choose per game' : 'Retry'),
            ),
          ),
        ],
      ];
    }
    final enabled = widget.enabled && !_bulkAccessBusy;
    final allSelected = games.isNotEmpty && _selected.length == games.length;
    return [
      _label(context, 'Who may copy each game'),
      SizedBox(height: 4.sp),
      if (games.isEmpty)
        Text('This collection has no games yet.', style: _hint(context))
      else ...[
        Row(
          children: [
            TextButton(
              onPressed: enabled
                  ? () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected.addAll(games.map((g) => g.id));
                      }
                    })
                  : null,
              child: Text(allSelected ? 'Clear selection' : 'Select all'),
            ),
            const Spacer(),
            Text('${_selected.length} selected', style: _hint(context)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _accessChoiceField(
                key: const ValueKey('book_game_access_bulk_choice'),
                value: _bulkAccess,
                enabled: enabled,
                onChanged: (access) => setState(() => _bulkAccess = access),
              ),
            ),
            SizedBox(width: 8.sp),
            TextButton(
              key: const ValueKey('book_game_access_bulk_apply'),
              onPressed: enabled && _selected.isNotEmpty
                  ? () => unawaited(
                      _setGameAccess({..._selected}, _bulkAccess, bulk: true),
                    )
                  : null,
              child: Text(_bulkAccessBusy ? 'Applying…' : 'Apply to selected'),
            ),
          ],
        ),
        SizedBox(height: 8.sp),
        for (final game in games.take(_shown))
          _gameAccessRow(context, game, enabled),
        if (games.length > _shown)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _shown += 30),
              child: const Text('Show more games'),
            ),
          ),
      ],
    ];
  }

  Widget _gameAccessRow(
    BuildContext context,
    CollectionCopyGame game,
    bool enabled,
  ) {
    final busy = _gameBusy.contains(game.id);
    return Padding(
      key: ValueKey('book_game_access_${game.id}'),
      padding: EdgeInsets.only(bottom: 8.sp),
      child: Row(
        children: [
          Checkbox(
            value: _selected.contains(game.id),
            onChanged: enabled
                ? (on) => setState(() {
                    if (on == true) {
                      _selected.add(game.id);
                    } else {
                      _selected.remove(game.id);
                    }
                  })
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  game.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
                _accessChoiceField(
                  key: ValueKey('book_game_access_choice_${game.id}'),
                  value: game.access,
                  enabled: enabled && !busy,
                  onChanged: (access) {
                    if (access != game.access) {
                      unawaited(_setGameAccess({game.id}, access));
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accessChoiceField({
    required Key key,
    required CollectionGameAccess value,
    required bool enabled,
    required ValueChanged<CollectionGameAccess> onChanged,
  }) => DropdownButton<CollectionGameAccess>(
    key: key,
    value: value,
    isExpanded: true,
    underline: const SizedBox.shrink(),
    items: [
      for (final access in CollectionGameAccess.values)
        DropdownMenuItem(
          value: access,
          child: Text(
            collectionGameAccessLabel(access),
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: enabled
        ? (access) {
            if (access != null) onChanged(access);
          }
        : null,
  );

  List<Widget> _perGameCopy(
    BuildContext context,
    CollectionOfferSettings saved,
  ) {
    final games = _games;
    final bookLevel = saved.copyRules.analysis;
    if (games == null) {
      return [
        _label(context, 'Copy, game by game'),
        SizedBox(height: 4.sp),
        Text(
          'A game can keep its own level: more, less, or not copyable at all.',
          style: _hint(context),
        ),
        if (_gamesLoading)
          Padding(
            padding: EdgeInsets.only(top: 8.sp),
            child: const LinearProgressIndicator(),
          )
        else ...[
          if (_gamesError != null)
            Padding(
              padding: EdgeInsets.only(top: 6.sp),
              child: Text(_gamesError!, style: _hint(context)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('book_copy_games_open'),
              onPressed: widget.enabled ? () => unawaited(_loadGames()) : null,
              child: Text(_gamesError == null ? 'Choose per game' : 'Retry'),
            ),
          ),
        ],
      ];
    }
    final enabled = widget.enabled && !_bulkBusy;
    final allSelected = games.isNotEmpty && _selected.length == games.length;
    return [
      _label(context, 'Copy, game by game'),
      SizedBox(height: 4.sp),
      if (games.isEmpty)
        Text('This collection has no games yet.', style: _hint(context))
      else ...[
        Row(
          children: [
            TextButton(
              onPressed: enabled
                  ? () => setState(() {
                      if (allSelected) {
                        _selected.clear();
                      } else {
                        _selected.addAll(games.map((g) => g.id));
                      }
                    })
                  : null,
              child: Text(allSelected ? 'Clear selection' : 'Select all'),
            ),
            const Spacer(),
            Text('${_selected.length} selected', style: _hint(context)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _choiceField(
                key: const ValueKey('book_copy_bulk_choice'),
                value: _bulk,
                bookLevel: bookLevel,
                enabled: enabled,
                onChanged: (choice) => setState(() => _bulk = choice),
              ),
            ),
            SizedBox(width: 8.sp),
            TextButton(
              key: const ValueKey('book_copy_bulk_apply'),
              onPressed: enabled && _selected.isNotEmpty
                  ? () =>
                        unawaited(_setGames({..._selected}, _bulk, bulk: true))
                  : null,
              child: Text(_bulkBusy ? 'Applying…' : 'Apply to selected'),
            ),
          ],
        ),
        SizedBox(height: 8.sp),
        for (final game in games.take(_shown))
          _gameRow(context, game, bookLevel, enabled),
        if (games.length > _shown)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _shown += 30),
              child: const Text('Show more games'),
            ),
          ),
      ],
    ];
  }

  Widget _gameRow(
    BuildContext context,
    CollectionCopyGame game,
    CollectionCopyLevel bookLevel,
    bool enabled,
  ) {
    final busy = _gameBusy.contains(game.id);
    return Padding(
      key: ValueKey('book_copy_game_${game.id}'),
      padding: EdgeInsets.only(bottom: 8.sp),
      child: Row(
        children: [
          Checkbox(
            value: _selected.contains(game.id),
            onChanged: enabled
                ? (on) => setState(() {
                    if (on == true) {
                      _selected.add(game.id);
                    } else {
                      _selected.remove(game.id);
                    }
                  })
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  game.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
                _choiceField(
                  key: ValueKey('book_copy_game_choice_${game.id}'),
                  value: LibraryGameCopyChoice.of(game.override),
                  bookLevel: bookLevel,
                  enabled: enabled && !busy,
                  onChanged: (choice) {
                    if (choice != LibraryGameCopyChoice.of(game.override)) {
                      unawaited(_setGames({game.id}, choice));
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceField({
    required Key key,
    required LibraryGameCopyChoice value,
    required CollectionCopyLevel bookLevel,
    required bool enabled,
    required ValueChanged<LibraryGameCopyChoice> onChanged,
  }) => DropdownButton<LibraryGameCopyChoice>(
    key: key,
    value: value,
    isExpanded: true,
    underline: const SizedBox.shrink(),
    items: [
      for (final choice in LibraryGameCopyChoice.values)
        DropdownMenuItem(
          value: choice,
          child: Text(choice.label(bookLevel), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: enabled
        ? (choice) {
            if (choice != null) onChanged(choice);
          }
        : null,
  );
}
