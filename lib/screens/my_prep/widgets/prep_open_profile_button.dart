import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:flutter/material.dart';

/// Opens a profile from beneath its sources: My Games, an unfolded opponent,
/// and the player's Library folder.
class PrepOpenProfileButton extends StatelessWidget {
  const PrepOpenProfileButton({super.key, required this.profileId});

  final String profileId;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: () {
        HapticFeedbackService.cardTap();
        PrepProfileScreen.open(context, profileId);
      },
      style: mainButtonStyle(context, minimumSize: const Size.fromHeight(48)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text('Open profile', textAlign: TextAlign.center)),
          SizedBox(width: 8.w),
          Icon(Icons.arrow_forward_rounded, size: 18.sp),
        ],
      ),
    );
  }
}
