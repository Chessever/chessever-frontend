import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/brand_mark.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// Inviting a friend: what it earns, the ways to send the link, and who came.
///
/// Dark blue in both themes, so its inks are fixed and not the theme's.
class InviteCard extends StatelessWidget {
  const InviteCard({
    super.key,
    required this.joined,
    required this.points,
    required this.onInvite,
    required this.onCopy,
    required this.onShowCode,
    required this.onOpenInvites,
  });

  final int joined;
  final int points;

  /// Told where to anchor the share sheet. Null while the username, which the
  /// link is made of, is not there yet; so are [onCopy] and [onShowCode].
  final void Function(BuildContext button)? onInvite;
  final VoidCallback? onCopy;
  final VoidCallback? onShowCode;
  final VoidCallback onOpenInvites;

  static const _quiet = Color(0xFFD7E2ED);
  static const _plate = Color(0x1FFFFFFF);

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18.br),
    );
    final onInvite = this.onInvite;
    return Material(
      type: MaterialType.transparency,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: ShapeDecoration(
          shape: shape,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: [0.15, 1],
            colors: [Color(0xFF0A1E27), Color(0xFF0A5168)],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.sp, 18.sp, 16.sp, 4.sp),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Invite a friend,\nget 100 points',
                          style: AppTypography.textXlBold.copyWith(
                            color: Colors.white,
                            fontSize: 22.f,
                            height: 1.2,
                          ),
                        ),
                        SizedBox(height: 6.h),
                        Text(
                          'It counts when they join with your link and verify '
                          'their account.',
                          style: AppTypography.textSmRegular.copyWith(
                            color: _quiet,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 14.w),
                  Padding(
                    padding: EdgeInsets.only(top: 3.sp, right: 3.sp),
                    child: BrandMark(width: 64.sp, color: context.colors.brand),
                  ),
                ],
              ),
              SizedBox(height: 16.h),
              Builder(
                builder: (button) => FilledButton(
                  onPressed: onInvite == null ? null : () => onInvite(button),
                  style:
                      mainButtonStyle(
                        context,
                        minimumSize: const Size(64, 52),
                        textStyle: AppTypography.textMdBold,
                      ).copyWith(
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? _plate
                              : context.colors.brand,
                        ),
                        foregroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? Colors.white54
                              : context.colors.inkOnAccent,
                        ),
                      ),
                  child: const Text('Send an invite'),
                ),
              ),
              SizedBox(height: 10.h),
              PlateButtonPair(
                background: _plate,
                ink: Colors.white,
                first: (
                  icon: Icons.link_rounded,
                  label: 'Copy link',
                  onTap: onCopy == null ? null : (_) => onCopy!(),
                ),
                second: (
                  icon: Icons.qr_code_2_rounded,
                  label: 'Show QR code',
                  onTap: onShowCode == null ? null : (_) => onShowCode!(),
                ),
              ),
              SizedBox(height: 14.h),
              const Divider(height: 1, thickness: 1, color: Color(0x29FFFFFF)),
              MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    onTap: onOpenInvites,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 50),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              switch (joined) {
                                0 => 'Your invites',
                                1 => '1 friend joined',
                                _ => '$joined friends joined',
                              },
                              style: AppTypography.textSmMedium.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (joined > 0) ...[
                            SizedBox(width: 8.w),
                            Text(
                              '$points points',
                              style: AppTypography.textSmRegular.copyWith(
                                color: _quiet,
                              ),
                            ),
                          ],
                          SizedBox(width: 4.w),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: _quiet,
                            size: 24.ic,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [link] as a QR code for a friend's camera. White in both themes: a camera
/// needs dark squares on a light ground.
Future<void> showInviteCode(
  BuildContext context, {
  required Uri link,
  required String username,
}) => showAlertModal<void>(
  context: context,
  child: _InviteCode(link: link, username: username),
);

class _InviteCode extends StatefulWidget {
  const _InviteCode({required this.link, required this.username});

  final Uri link;
  final String username;

  static const _ink = Color(0xFF0E1A1C);

  @override
  State<_InviteCode> createState() => _InviteCodeState();
}

class _InviteCodeState extends State<_InviteCode> {
  late String _encodedData;
  late QrImage _qrImage;

  @override
  void initState() {
    super.initState();
    _rebuildQr();
  }

  @override
  void didUpdateWidget(covariant _InviteCode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link != widget.link) {
      _rebuildQr();
    }
  }

  void _rebuildQr() {
    _encodedData = '${widget.link}';
    _qrImage = QrImage(QrCode(payload: QrPayload.fromString(_encodedData)));
  }

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(
      maxWidth: 330,
      maxHeight: MediaQuery.sizeOf(context).height * 0.86,
    ),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24.br),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded, color: _InviteCode._ink),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: AspectRatio(
                aspectRatio: 1,
                child: Semantics(
                  image: true,
                  label: 'QR code for ${widget.link}',
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _CodePainter(data: _encodedData, code: _qrImage),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(24.sp, 20.sp, 24.sp, 26.sp),
              child: Column(
                children: [
                  Text(
                    'Join me on ChessEver',
                    textAlign: TextAlign.center,
                    style: AppTypography.textXlBold.copyWith(
                      color: _InviteCode._ink,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    '@${widget.username}',
                    textAlign: TextAlign.center,
                    style: AppTypography.textSmRegular.copyWith(
                      color: const Color(0xFF4D5E61),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CodePainter extends CustomPainter {
  _CodePainter({required this.data, required this.code});

  final String data;
  final QrImage code;

  @override
  void paint(Canvas canvas, Size size) {
    final n = code.moduleCount;
    final side = size.width / n;
    final path = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (code.isDark(y, x)) {
          path.addRect(Rect.fromLTWH(x * side, y * side, side, side));
        }
      }
    }
    // One path without antialiasing, so no hairlines show between squares.
    canvas.drawPath(
      path,
      Paint()
        ..color = _InviteCode._ink
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_CodePainter oldDelegate) => data != oldDelegate.data;
}
