import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A step whose picture fills the top and whose words and button rest on the
/// bottom edge: Welcome, Country and Alerts share it.
class OnboardingPictureStep extends StatelessWidget {
  const OnboardingPictureStep({
    super.key,
    required this.picture,
    required this.topPadding,
    required this.bottomPadding,
    required this.children,
    this.ground,
  });

  final Widget picture;
  final double topPadding;
  final double bottomPadding;
  final List<Widget> children;

  /// Laid behind the words, for a picture with no dark floor of its own:
  /// large text on a small phone climbs over it.
  final Color? ground;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(child: picture),
          Positioned.fill(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: ResponsiveHelper.isTablet ? 500 : double.infinity,
                ),
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        SizedBox(height: topPadding + 28),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: switch (ground) {
                              final ground? => LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0, .12, 1],
                                colors: [
                                  ground.withValues(alpha: 0),
                                  ground.withValues(alpha: .86),
                                  ground,
                                ],
                              ),
                              null => null,
                            },
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              24,
                              28,
                              24,
                              bottomPadding + 12,
                            ),
                            child: Column(children: children),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
