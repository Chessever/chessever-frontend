import 'package:chessever2/screens/favorites/favorite_players_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What a Favorites tab shows in its list's place while there is no followed
/// player to list: the first load's spinner, the load's failure with Retry,
/// or [title] and [message] with the way to the Players tab.
class NoFavoritePlayers extends ConsumerWidget {
  const NoFavoritePlayers({
    super.key,
    required this.title,
    required this.message,
    this.onBrowsePlayers,
  });

  final String title;
  final String message;

  /// Goes to the Players tab. Null leaves the button out.
  final VoidCallback? onBrowsePlayers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoritePlayersNotifierProvider);
    // Spin only until the first answer: a reload (every add or remove
    // elsewhere invalidates the provider) keeps the page on screen.
    if (favorites.isLoading && !favorites.hasValue) {
      return Center(
        child: CircularProgressIndicator(color: context.colors.textPrimary),
      );
    }

    final failed = favorites.hasError;
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final onPressed = failed
        ? () => ref.invalidate(favoritePlayersNotifierProvider)
        : onBrowsePlayers;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.favorite_border, size: 44, color: colors.textSecondary),
            const SizedBox(height: 16),
            Text(
              failed ? 'Couldn’t load favorite players' : title,
              style: text.titleMedium,
              textAlign: TextAlign.center,
            ),
            if (!failed) ...[
              const SizedBox(height: 8),
              Text(
                message,
                style: text.bodyMedium?.copyWith(color: colors.textSecondary),
                textAlign: TextAlign.center,
              ),
            ],
            if (onPressed != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                style: mainButtonStyle(context),
                onPressed: onPressed,
                child: Text(failed ? 'Retry' : 'Browse players'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
