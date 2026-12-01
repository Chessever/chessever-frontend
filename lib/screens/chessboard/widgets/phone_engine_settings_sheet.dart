import 'package:chessever2/screens/settings/widgets/engine_settings_body.dart';
import 'package:flutter/material.dart';

/// The body of the board's Engine Experience sheet on a phone (a long press
/// on the engine button, or the engine lines' settings): the title, then the
/// board-only engine settings, scrolling.
///
/// The board opens it in a modal bottom sheet at 85% height. It reads the
/// engine settings through [EngineSettingsBody] (engineSettingsProviderNew);
/// a demo overrides that provider and passes a no-op [trackPersist].
class PhoneEngineSettingsSheetBody extends StatelessWidget {
  const PhoneEngineSettingsSheetBody({
    super.key,
    required this.bothAvailable,
    required this.trackPersist,
  });

  final bool bothAvailable;
  final TrackPersist trackPersist;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Engine Experience',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: EngineSettingsBody(
                boardOnly: true,
                bothAvailable: bothAvailable,
                trackPersist: trackPersist,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
