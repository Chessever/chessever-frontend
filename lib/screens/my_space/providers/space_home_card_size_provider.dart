import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/space_home_layout_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum SpaceHomeCardSize { small, fullRow }

const kSpaceHomeCardSizesKey = 'my_space_home_card_sizes_v2';

/// Sizes saved before 39.33.0. Read until the reader sizes a card again,
/// without My Games and Repertoire, so a size picked for them earlier never
/// keeps anyone off the new home. Older builds keep reading this key.
const kSpaceHomeCardSizesLegacyKey = 'my_space_home_card_sizes_v1';

Map<String, SpaceHomeCardSize> _decodeSpaceHomeCardSizes(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    return {
      for (final entry in decoded.entries)
        if (entry.key is String)
          for (final size in SpaceHomeCardSize.values)
            if (entry.value == size.name) entry.key as String: size,
    };
  } catch (_) {
    return const {};
  }
}

/// Size belongs to the card, independent of where a drag places it. Existing
/// arrangements retain their sizes until the reader explicitly changes one.
SpaceHomeCardSize spaceHomeCardSizeFor(
  String key,
  Map<String, SpaceHomeCardSize> sizes,
) =>
    sizes[key] ??
    (key == kSpaceHomeMyPrep || key == kSpaceHomeLibrary
        ? SpaceHomeCardSize.small
        : SpaceHomeCardSize.fullRow);

class SpaceHomeCardSizes extends Notifier<Map<String, SpaceHomeCardSize>> {
  @override
  Map<String, SpaceHomeCardSize> build() {
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    final raw = prefs?.getString(kSpaceHomeCardSizesKey);
    if (raw != null) return _decodeSpaceHomeCardSizes(raw);
    final legacy = prefs?.getString(kSpaceHomeCardSizesLegacyKey);
    if (legacy == null) return const {};
    return {
      for (final entry in _decodeSpaceHomeCardSizes(legacy).entries)
        if (!kSpaceHomePersonalRow.contains(entry.key)) entry.key: entry.value,
    };
  }

  void setSize(String key, SpaceHomeCardSize size) {
    // A visible default layout may display a different size from the
    // custom-layout fallback. Persist an explicit choice even if they match.
    if (state[key] == size) return;
    state = {...state, key: size};
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    if (prefs == null) return;
    unawaited(
      prefs.setString(
        kSpaceHomeCardSizesKey,
        jsonEncode({
          for (final entry in state.entries) entry.key: entry.value.name,
        }),
      ),
    );
  }

  void toggle(String key) => setSize(
    key,
    spaceHomeCardSizeFor(key, state) == SpaceHomeCardSize.small
        ? SpaceHomeCardSize.fullRow
        : SpaceHomeCardSize.small,
  );
}

final spaceHomeCardSizesProvider =
    NotifierProvider<SpaceHomeCardSizes, Map<String, SpaceHomeCardSize>>(
      SpaceHomeCardSizes.new,
    );
