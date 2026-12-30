import 'package:flutter/material.dart';

import 'message.dart';

DialogRoute<Uri?> inAppMessageDialogRoute({
  required BuildContext context,
  required InAppMessage message,
  required void Function(BuildContext context, Uri? destination) onAction,
}) => DialogRoute<Uri?>(
  context: context,
  barrierDismissible: message.showCloseButton,
  builder: (context) => _MessageDialog(
    message: message,
    complete: (destination) => onAction(context, destination),
  ),
);

class _MessageDialog extends StatelessWidget {
  const _MessageDialog({required this.message, required this.complete});

  final InAppMessage message;
  final ValueChanged<Uri?> complete;

  @override
  Widget build(BuildContext context) {
    final hex = message.content['backgroundColor'] as String?;
    final rgb = hex == null
        ? null
        : int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    final transparent = message.content['transparentBackground'] == true;
    final background = transparent
        ? Colors.transparent
        : rgb == null
        ? null
        : Color(0xff000000 | rgb);
    final foreground = transparent
        ? Colors.white
        : background == null
        ? null
        : background.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    return Dialog(
      backgroundColor: background,
      elevation: transparent ? 0 : null,
      surfaceTintColor: background == null ? null : Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      constraints: const BoxConstraints(maxWidth: 1000),
      child: SizedBox(
        width: message.modalWidth ?? 360,
        height: message.modalHeight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (message.showCloseButton)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IconButton(
                  tooltip: 'Close message',
                  color: foreground,
                  icon: const Icon(Icons.close),
                  onPressed: () => complete(null),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.fromSTEB(
                  20,
                  message.showCloseButton ? 0 : 20,
                  20,
                  20,
                ),
                child: _MessageMarkup(
                  nodes: message.content['markup'] as List,
                  complete: complete,
                  foreground: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageMarkup extends StatelessWidget {
  const _MessageMarkup({
    required this.nodes,
    required this.complete,
    required this.foreground,
  });

  static final _whitespaceRegex = RegExp(r'[ \t\r\n]+');

  final List<dynamic> nodes;
  final ValueChanged<Uri?> complete;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final base = (theme.bodyMedium ?? const TextStyle()).copyWith(
      color: foreground,
    );
    final spans = <InlineSpan>[];
    void newline() {
      if (spans.isNotEmpty && spans.last is! WidgetSpan) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    void append(List<dynamic> nodes, TextStyle style, {bool ordered = false}) {
      var item = 0;
      for (final node in nodes) {
        if (node is String) {
          spans.add(
            TextSpan(
              text: node.replaceAll(_whitespaceRegex, ' '),
              style: style,
            ),
          );
          continue;
        }
        final element = node as MessageJson;
        final children = element['children'] as List;
        final tag = element['tag'] as String;
        switch (tag) {
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          case 'a' || 'button':
            final rawUrl = element['url'];
            final destination = tag == 'a' && rawUrl is String
                ? Uri.tryParse(rawUrl)
                : null;
            final label = _plainText(children);
            void activate() => complete(destination);
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: tag == 'button' || element['button'] == true
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: FilledButton(
                          onPressed: activate,
                          child: Text(label),
                        ),
                      )
                    : TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          foregroundColor: foreground,
                        ),
                        onPressed: activate,
                        child: Text(
                          label,
                          style: style.copyWith(
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
              ),
            );
          case 'strong' || 'b':
            append(children, style.copyWith(fontWeight: FontWeight.bold));
          case 'em' || 'i':
            append(children, style.copyWith(fontStyle: FontStyle.italic));
          case 'ul' || 'ol':
            append(children, style, ordered: tag == 'ol');
          case 'li':
            newline();
            spans.add(
              TextSpan(text: ordered ? '${++item}. ' : '• ', style: style),
            );
            append(children, style);
          case 'p':
            newline();
            append(children, style);
          default:
            newline();
            append(
              children,
              ((tag == 'h1' ? theme.headlineSmall : theme.titleMedium) ?? style)
                  .copyWith(color: foreground),
            );
        }
      }
    }

    append(nodes, base);
    return Text.rich(TextSpan(children: spans));
  }

  String _plainText(List<dynamic> nodes) => nodes
      .map(
        (node) => node is String
            ? node
            : _plainText((node as MessageJson)['children'] as List),
      )
      .join();
}
