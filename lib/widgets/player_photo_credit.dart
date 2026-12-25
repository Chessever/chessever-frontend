import 'dart:convert';

import 'package:chessever2/utils/app_typography.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Attribute a reviewed photo by its storage identity or memorial path.
/// Keep the catalog in sync with the other app when importing or removing files.
class PlayerPhotoCredit extends StatelessWidget {
  const PlayerPhotoCredit({
    super.key,
    required this.fideId,
    required this.photoUrl,
    required this.color,
    required this.linkColor,
    required this.onOpen,
  });

  final int? fideId;
  final String? photoUrl;
  final Color color;
  final Color linkColor;
  final ValueChanged<Uri> onOpen;

  // The avatar is a 300px transform. Open the actual square JPEG on demand.
  static String fullSizeUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        !RegExp(
          r'^/storage/v1/render/image/public/player-photos/fide/[0-9]+\.jpg$',
        ).hasMatch(uri.path)) {
      return url;
    }
    return uri
        .replace(path: uri.path.replaceFirst('/render/image/', '/object/'))
        .removeFragment()
        .toString()
        .split('?')
        .first;
  }

  static final _catalog = rootBundle
      .loadString('assets/data/player-photo-credits.json')
      .then((text) => jsonDecode(text) as Map<String, dynamic>);

  static Future<bool> hasReviewedPortrait(int id) async =>
      (await _catalog).containsKey('$id');

  @override
  Widget build(BuildContext context) {
    final photo = Uri.tryParse(photoUrl ?? '');
    if (photo == null || photo.scheme != 'https') {
      return const SizedBox.shrink();
    }
    final String key;
    if (photo.host == 'chessever.com' &&
        photo.path.startsWith('/images/memorial/players/')) {
      key = photo.path;
    } else if (fideId != null &&
        photo.path.endsWith('/player-photos/fide/$fideId.jpg')) {
      key = '$fideId';
    } else {
      return const SizedBox.shrink();
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _catalog,
      builder: (context, snapshot) {
        final row = snapshot.data?[key];
        if (row is! Map<String, dynamic>) return const SizedBox.shrink();
        final credit = row['credit'] as String;
        final license = row['license'] as String;
        final licenseUrl = row['licenseUrl'] as String;
        final source = row['source'] as String;
        final text = credit.startsWith('Photo:') ? credit : 'Photo: $credit';
        final style = AppTypography.textXsRegular.copyWith(
          height: 1.45,
          color: color,
        );
        Widget link(String label, String href) {
          final uri = Uri.tryParse(href);
          if (uri == null ||
              uri.scheme != 'https' ||
              uri.host.isEmpty ||
              uri.userInfo.isNotEmpty) {
            return Text(label, style: style);
          }
          void open() => onOpen(uri);
          return Semantics(
            link: true,
            child: FocusableActionDetector(
              mouseCursor: SystemMouseCursors.click,
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) => open(),
                ),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: Text(
                  label,
                  style: style.copyWith(
                    color: linkColor,
                    decoration: TextDecoration.underline,
                    decorationColor: linkColor,
                  ),
                ),
              ),
            ),
          );
        }

        final index = licenseUrl.isEmpty ? -1 : text.indexOf(license);
        return Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text.rich(
            TextSpan(
              style: style,
              children: [
                if (index < 0)
                  TextSpan(text: text)
                else ...[
                  TextSpan(text: text.substring(0, index)),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: link(license, licenseUrl),
                  ),
                  TextSpan(text: text.substring(index + license.length)),
                ],
                if (index < 0 && !text.contains(license)) ...[
                  const TextSpan(text: ' · '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: link(license, licenseUrl),
                  ),
                ],
                if (row['cropped'] == true) const TextSpan(text: ' · Cropped'),
                const TextSpan(text: ' · '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: link('Source', source),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
