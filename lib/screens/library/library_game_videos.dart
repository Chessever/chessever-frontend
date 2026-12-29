import 'package:chessever2/utils/text_limits.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../../repository/library/library_repository.dart';
import '../../widgets/youtube_video_fields.dart';

/// One per-game list of a collection (its videos, or their languages) as the
/// server has it, and what the author changed since. Changes are kept as they
/// are made, never worked out by comparing two lists: a video someone else
/// attached meanwhile would read as one the author removed.
class LibraryGameEdits {
  LibraryGameEdits([Map<String, String?>? loaded])
    : _loaded = {
        for (final MapEntry(:key, :value) in {...?loaded}.entries) key: ?value,
      };

  final Map<String, String> _loaded;
  final _changes = <String, String?>{};

  /// Games a save named without a confirmed answer: the server may hold them.
  final _uncertain = <String>{};

  /// The list as the form shows it.
  Map<String, String> get current => {
    for (final MapEntry(:key, :value) in {..._loaded, ..._changes}.entries)
      key: ?value,
  };

  /// What a save sends: the new value of a game, or null for one removed.
  Map<String, String?> get changes => Map.unmodifiable(_changes);

  void set(String game, String? value) {
    final next = value == null || value.isEmpty ? null : value;
    if (next == _loaded[game] && !_uncertain.contains(game)) {
      _changes.remove(game);
    } else {
      _changes[game] = next;
    }
  }

  void sending() => _uncertain.addAll(_changes.keys);

  /// Whether the server may hold something else for [game] than was loaded.
  bool isUncertain(String game) => _uncertain.contains(game);
}

/// Edits publication metadata only; a private source game is never rewritten.
class LibraryGameVideos extends ConsumerStatefulWidget {
  const LibraryGameVideos({
    super.key,
    required this.folderId,
    required this.value,
    required this.onChanged,
    this.languages = const {},
    this.loaded,
    required this.onLanguageChanged,
    this.enabled = true,
  });
  final String folderId;
  final Map<String, String> value;
  final Map<String, String> languages;

  /// Which load of the collection [languages] is from. A new one refreshes the
  /// language fields: removing a video took its language along.
  final Object? loaded;

  /// One game's new language or address; empty when it was cleared.
  final void Function(String game, String language) onLanguageChanged;
  final void Function(String game, String url) onChanged;
  final bool enabled;
  @override
  ConsumerState<LibraryGameVideos> createState() => _LibraryGameVideosState();
}

class _LibraryGameVideosState extends ConsumerState<LibraryGameVideos> {
  Future<List<({String id, String title})>>? _games;
  String? _editing;
  final _opened = <String>{};
  int _limit = 20;
  // A block: setState asserts when its callback returns a Future.
  void _load() => setState(() {
    _games = ref
        .read(libraryRepositoryProvider)
        .getPublicationGameLabels(widget.folderId);
  });
  Widget _button(String label, VoidCallback onPress) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: widget.enabled ? onPress : null,
      child: Text(label),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _button('Game videos (optional)', _load),
      if (_games != null)
        FutureBuilder<List<({String id, String title})>>(
          future: _games,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Could not load the games. Your saved links are kept.',
                  ),
                  _button('Retry', _load),
                ],
              );
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final games = snapshot.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (games.isEmpty)
                  const Text('Add a game to this folder to attach a video.'),
                for (final game in games.take(_limit))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _button(
                          '${game.title}${widget.value.containsKey(game.id) ? ' · Video attached' : ''}',
                          () => setState(() {
                            _opened.add(game.id);
                            _editing = _editing == game.id ? null : game.id;
                          }),
                        ),
                        // Preserve fields while another game is edited, including invalid drafts.
                        if (_opened.contains(game.id))
                          Offstage(
                            offstage: _editing != game.id,
                            child: Column(
                              children: [
                                TextFormField(
                                  inputFormatters: shortTextOnly,
                                  key: ValueKey((
                                    'language',
                                    game.id,
                                    widget.loaded,
                                  )),
                                  initialValue: widget.languages[game.id] ?? '',
                                  enabled: widget.enabled,
                                  decoration: const InputDecoration(
                                    labelText: 'Spoken language (optional)',
                                  ),
                                  validator: (v) =>
                                      v == null ||
                                          v.isEmpty ||
                                          RegExp(
                                            r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$',
                                          ).hasMatch(v.trim())
                                      ? null
                                      : 'Use a language code such as en.',
                                  onChanged: (v) => widget.onLanguageChanged(
                                    game.id,
                                    v.trim(),
                                  ),
                                ),
                                YoutubeVideoFields(
                                  key: ValueKey(game.id),
                                  value: widget.value[game.id] ?? '',
                                  enabled: widget.enabled,
                                  onChanged: (url) =>
                                      widget.onChanged(game.id, url),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                if (games.length > _limit)
                  _button(
                    'Show more games',
                    () => setState(() => _limit += 20),
                  ),
              ],
            );
          },
        ),
      const SizedBox(height: 16),
    ],
  );
}
