import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/material.dart';

/// The spinner over the page while something it is about to open is fetched.
///
/// Tapping around it does nothing, but Android's back closes it. The fetch
/// goes on then, and must neither close a page of its own nor open anything:
/// ask [close], which knows its own route.
class LoadingPopup {
  LoadingPopup.show(BuildContext context) {
    showAlertModal<void>(
      context: context,
      barrierDismissible: false,
      child: PopupGlass(
        padding: EdgeInsets.all(20.sp),
        borderRadius: BorderRadius.circular(16.br),
        child: CircularProgressIndicator(color: context.colors.textPrimary),
      ),
    );
    Navigator.of(context, rootNavigator: true).popUntil((route) {
      _route = route;
      return true;
    });
  }

  late final Route<dynamic> _route;

  /// Takes the spinner down. False when the reader closed it before: they no
  /// longer want what it was fetching. Asked again, it says the same.
  bool close() => _stillWanted;

  late final bool _stillWanted = _close();

  bool _close() {
    if (!_route.isActive) return false;
    final navigator = _route.navigator!;
    _route.isCurrent ? navigator.pop() : navigator.removeRoute(_route);
    return true;
  }
}
