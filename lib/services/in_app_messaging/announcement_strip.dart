import 'package:flutter/material.dart';

import 'message.dart';

class InAppAnnouncementStrip extends StatelessWidget {
  const InAppAnnouncementStrip({
    required this.message,
    required this.open,
    required this.dismiss,
    super.key,
  });
  final InAppMessage message;
  final ValueChanged<Uri> open;
  final VoidCallback dismiss;

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final url = (content['url'] as String?)?.trim();
    final destination = url == null || url.isEmpty ? null : Uri.tryParse(url);
    final text = content['text'] as String;
    final color = Color(
      0xff000000 |
          int.parse((content['color'] as String).substring(1), radix: 16),
    );
    final textColor = color.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    return SafeArea(
      bottom: false,
      child: Material(
        color: color,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (content['height'] as num).toDouble(),
          ),
          child: Row(
            children: [
              Expanded(
                child: destination == null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          text,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: textColor),
                        ),
                      )
                    : TextButton(
                        style: TextButton.styleFrom(foregroundColor: textColor),
                        onPressed: () => open(destination),
                        child: Text(
                          text,
                          style: const TextStyle(
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
              ),
              Semantics(
                label: 'Dismiss announcement',
                child: IconButton(
                  color: textColor,
                  icon: const Icon(Icons.close),
                  onPressed: dismiss,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
