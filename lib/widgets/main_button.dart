import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:flutter/material.dart';

/// The app's one main button: the blue pill of the Premium pages.
///
/// Whatever moves the reader on (Download, Apply, Save, Buy) wears this on a
/// [FilledButton]. Anything quieter beside it is text or a tonal surface, so
/// a page never shows two of them side by side.
ButtonStyle mainButtonStyle(
  BuildContext context, {
  Size minimumSize = const Size(64, 48),
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 18,
    vertical: 10,
  ),
  TextStyle? textStyle,
}) {
  final colors = context.colors;
  return FilledButton.styleFrom(
    backgroundColor: colors.brand,
    foregroundColor: colors.inkOnAccent,
    disabledBackgroundColor: colors.textPrimary.withValues(alpha: 0.10),
    disabledForegroundColor: context.textInk(0.5),
    minimumSize: minimumSize,
    padding: padding,
    shape: const StadiumBorder(),
    textStyle: textStyle ?? AppTypography.textSmBold,
  );
}

/// A main button's words where the button is narrow, such as beside Reset in a
/// filter popup: one line, drawn smaller rather than cut or broken in two.
class MainButtonLabel extends StatelessWidget {
  const MainButtonLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}

/// The spinner a main button shows while its action runs.
class MainButtonSpinner extends StatelessWidget {
  const MainButtonSpinner({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      // The button's own ink: it is disabled, so gray, while its action runs.
      color:
          DefaultTextStyle.of(context).style.color ??
          context.colors.inkOnAccent,
    ),
  );
}
