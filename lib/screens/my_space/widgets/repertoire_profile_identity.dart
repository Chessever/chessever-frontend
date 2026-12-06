import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/screens/my_profile/my_profile_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final repertoireTitleProvider = Provider.autoDispose<String>((ref) {
  final identity = ref.watch(myProfileIdentityProvider);
  final name = identity.displayName;
  if (identity.isGuest || name == null) return 'Repertoire';
  return "${name.split(RegExp(r'\s+')).first}'s Repertoire";
});

/// The same account photo on the private event's card and first-open screen.
class RepertoireProfilePhoto extends ConsumerWidget {
  const RepertoireProfilePhoto({super.key, this.fallbackUrl});

  final String? fallbackUrl;

  static const double _size = 64;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(profileAvatarUrlProvider)?.trim();
    final fallback = fallbackUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return _photo(context, url, fallback: fallback != url ? fallback : null);
    }
    return fallback == null || fallback.isEmpty
        ? const _AddPhoto()
        : _photo(context, fallback);
  }

  Widget _photo(BuildContext context, String url, {String? fallback}) {
    return CachedNetworkImage(
      imageUrl: url,
      width: _size,
      height: _size,
      fit: BoxFit.cover,
      memCacheWidth: (_size * MediaQuery.devicePixelRatioOf(context)).round(),
      imageBuilder: (_, image) => Semantics(
        label: 'Your profile photo',
        image: true,
        child: ClipOval(
          child: Image(
            image: image,
            width: _size,
            height: _size,
            fit: BoxFit.cover,
          ),
        ),
      ),
      placeholder: (context, _) => SizedBox.square(
        dimension: _size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.colors.surfaceRecessed,
          ),
        ),
      ),
      errorWidget: (_, _, _) => fallback == null || fallback.isEmpty
          ? const _AddPhoto()
          : _photo(context, fallback),
    );
  }
}

class _AddPhoto extends StatelessWidget {
  const _AddPhoto();

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const MyProfileScreen(showPhotoAction: true),
      ),
    ),
    style: TextButton.styleFrom(
      foregroundColor: context.colors.textSecondary,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    ),
    child: const FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.add_a_photo_outlined, size: 21),
          SizedBox(height: 4),
          Text('Add photo', maxLines: 1, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
