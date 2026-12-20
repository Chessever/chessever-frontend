import 'package:flutter/material.dart';

import 'dart:math';

class ResponsiveHelper {
  // Base design dimensions
  static const double baseWidth = 393.0;
  static const double baseHeight = 852.0;

  // Tablet layout constraints
  static const double tabletContentMaxWidth = 1200.0;
  static const double tabletSplitMasterMinWidth = 320.0;
  static const double tabletSplitDetailMinWidth = 400.0;

  static late double _screenWidth;
  static late double _screenHeight;
  static late double _scaleWidth;
  static late double _scaleHeight;
  static late DeviceType _deviceType;
  static late Orientation _orientation;

  /// The scale behind [font]: the smaller of the two axis scales of
  /// [typeReferenceSize].
  static late double _fontScale;

  /// Phone or tablet formula for [font], from the width of
  /// [typeReferenceSize]. Equal to [deviceType] except in a phone held on
  /// its side (wider than 600 there), which keeps the phone's.
  static late DeviceType _typeClass;

  /// [typeReferenceSize]'s height scale, behind [typeLineHeight].
  static late double _typeScaleHeight;

  static Object? _metricsKey;
  static int _revision = 0;

  /// Rises every time [initFromSize] changes any scale factor. The type
  /// scale (`AppTypography`) is rebuilt when it moves, and
  /// `AdaptiveWindowScope` rebuilds the tree below it, so every size always
  /// describes the window the app is drawn in, not the one it launched in.
  static int get revision => _revision;

  /// Reads only the one aspect it needs.
  ///
  /// `MediaQuery.of` subscribes the calling element to *every* aspect of the
  /// MediaQueryData, `viewInsets` included — so every screen that called this
  /// in its build method rebuilt on each frame of the software keyboard
  /// sliding in or out. `sizeOf` subscribes to size alone, which does not
  /// change while the keyboard animates; orientation is derived from it.
  static void init(BuildContext context) {
    initFromSize(MediaQuery.sizeOf(context));
  }

  /// Same as [init], for a window size already in hand.
  ///
  /// [AdaptiveWindowScope] calls this every time the window changes size
  /// (iPhone Duo folding or opening, iPad Split View, a foldable), so the
  /// scale factors and [isTablet] always describe the window the app is
  /// actually drawn in, not the one it launched in.
  ///
  /// [size] is the content area. [windowSize] is the whole window, side
  /// insets included (defaults to [size]); [displaySize] the screen in
  /// logical pixels, when known. Both only pick the type scale's reference
  /// for a phone-class window ([typeReferenceSize]).
  static void initFromSize(Size size, {Size? windowSize, Size? displaySize}) {
    _screenWidth = size.width;
    _screenHeight = size.height;
    // Mirrors MediaQueryData.orientation, which is derived from size alone.
    _orientation = size.width > size.height
        ? Orientation.landscape
        : Orientation.portrait;

    // Calculate scale factors
    _scaleWidth = _screenWidth / baseWidth;
    _scaleHeight = _screenHeight / baseHeight;

    // Determine device type
    _deviceType = _getDeviceType();

    final reference = typeReferenceSize(
      content: size,
      window: windowSize ?? size,
      display: displaySize,
    );
    _fontScale = min(
      reference.width / baseWidth,
      reference.height / baseHeight,
    );
    _typeClass = reference.width >= 600 ? DeviceType.tablet : DeviceType.phone;
    _typeScaleHeight = reference.height / baseHeight;

    final key = (size, _fontScale, _typeClass, _typeScaleHeight);
    if (key != _metricsKey) {
      _metricsKey = key;
      _revision++;
    }
  }

  /// The window whose size sets the type scale ([font], and through it
  /// `AppTypography`). Every other scale ([width], [height], [spacing],
  /// [icon], [borderRadius]) reads the content area itself, as before.
  ///
  /// * A tablet-class window (window or content area 600 or more on its
  ///   short side: an iPad, the iPhone Duo open, in any orientation, Split
  ///   View on an iPad) is its own reference, exactly as a fresh launch in
  ///   it measured before.
  /// * A portrait phone window is its own reference, exactly as before.
  /// * A phone on its side is measured as itself upright: the window's
  ///   short side by its long side, side insets included, which is the
  ///   portrait window it was rotated from. Its type stays the size it has
  ///   in portrait instead of following the short height (at 390 tall the
  ///   formula set 16 at 10).
  /// * A phone window much shorter than its phone screen (Android split
  ///   screen or a pop-up window) is measured as the upright screen, so
  ///   splitting the screen does not shrink the type.
  static Size typeReferenceSize({
    required Size content,
    required Size window,
    Size? display,
  }) {
    if (content.shortestSide >= 600 || window.shortestSide >= 600) {
      return content;
    }
    if (display != null &&
        display.shortestSide > 0 &&
        display.shortestSide < 600 &&
        window.longestSide < display.longestSide * 0.85) {
      return Size(display.shortestSide, display.longestSide);
    }
    if (content.height >= content.width) return content;
    return Size(window.shortestSide, window.longestSide);
  }

  static DeviceType _getDeviceType() {
    // Classify the space available to this window. A tall, narrow split-screen
    // window still needs phone navigation, regardless of its diagonal.
    return _screenWidth >= 600 ? DeviceType.tablet : DeviceType.phone;
  }

  // Scale width based on device type
  static double width(double size) {
    switch (_deviceType) {
      case DeviceType.phone:
        return size * _scaleWidth;
      case DeviceType.tablet:
        // For tablets, use a more conservative scaling to prevent oversized elements
        return size * min(_scaleWidth, 1.5);
    }
  }

  // Scale height based on device type
  static double height(double size) {
    switch (_deviceType) {
      case DeviceType.phone:
        return size * _scaleHeight;
      case DeviceType.tablet:
        // For tablets, use a more conservative scaling
        return size * min(_scaleHeight, 1.5);
    }
  }

  // Font scaling with device-specific multipliers
  static double font(double size) {
    double scaledSize;

    switch (_typeClass) {
      case DeviceType.phone:
        // For phones, scale normally but with limits
        scaledSize = size * _fontScale;
        break;
      case DeviceType.tablet:
        // For tablets, increase font size but not linearly
        scaledSize = size * (1 + (_fontScale - 1) * 0.7);
        break;
    }

    // Ensure minimum readable size and maximum reasonable size
    return scaledSize.clamp(10.0, 40.0);
  }

  /// A type style's line height, [line] over [size] in design points, as
  /// `line.h / size.h` measured on [typeReferenceSize]: the same value,
  /// bit for bit, the type scale always set, and in a phone on its side the
  /// value it has upright.
  static double typeLineHeight(double line, double size) {
    final scale = switch (_typeClass) {
      DeviceType.phone => _typeScaleHeight,
      DeviceType.tablet => min(_typeScaleHeight, 1.5),
    };
    return line * scale / (size * scale);
  }

  // Padding/margin scaling
  static double spacing(double size) {
    switch (_deviceType) {
      case DeviceType.phone:
        return size * min(_scaleWidth, _scaleHeight);
      case DeviceType.tablet:
        // More generous spacing on tablets
        return size * min(_scaleWidth, _scaleHeight) * 1.2;
    }
  }

  // Icon scaling
  static double icon(double size) {
    switch (_deviceType) {
      case DeviceType.phone:
        return size * min(_scaleWidth, _scaleHeight);
      case DeviceType.tablet:
        return size * min(_scaleWidth, _scaleHeight) * 1.1;
    }
  }

  // Border radius scaling
  static double borderRadius(double size) {
    switch (_deviceType) {
      case DeviceType.phone:
        return size * min(_scaleWidth, _scaleHeight);
      case DeviceType.tablet:
        // Slightly more pronounced border radius on tablets for better visual appeal
        return size * min(_scaleWidth, _scaleHeight) * 1.15;
    }
  }

  // Getters for device info
  static DeviceType get deviceType => _deviceType;

  static double get screenWidth => _screenWidth;

  static double get screenHeight => _screenHeight;

  static bool get isPhone => _deviceType == DeviceType.phone;

  static bool get isTablet => _deviceType == DeviceType.tablet;

  // Orientation getters
  static bool get isLandscape => _orientation == Orientation.landscape;

  static bool get isPortrait => _orientation == Orientation.portrait;

  static Orientation get orientation => _orientation;

  // Tablet-specific layout helpers

  /// Returns true if the screen is wide enough for a split-view layout
  /// (master-detail pattern). Typically used in tablet landscape mode.
  static bool get shouldUseSplitView =>
      isTablet &&
      _screenWidth >= (tabletSplitMasterMinWidth + tabletSplitDetailMinWidth);

  /// Fits columns to a content area's actual width, including the gaps. Pass
  /// LayoutBuilder/SliverLayoutBuilder constraints after local padding/rails.
  static int columnsForWidth(
    double availableWidth, {
    double minItemWidth = 280,
    double spacing = 16,
    int maxColumns = 3,
    int minColumns = 1,
  }) {
    assert(minItemWidth > 0 && spacing >= 0);
    assert(minColumns > 0 && maxColumns >= minColumns);
    if (!availableWidth.isFinite || availableWidth <= 0) return minColumns;
    return ((availableWidth + spacing) / (minItemWidth + spacing))
        .floor()
        .clamp(minColumns, maxColumns);
  }

  /// Returns the recommended number of grid columns for tablet layouts
  /// based on current orientation and screen width.
  /// Max 3 columns to keep content readable
  static int get tabletGridColumns {
    if (!isTablet) return 1;
    return columnsForWidth(min(_screenWidth, tabletContentMaxWidth) - 48);
  }

  /// Returns appropriate grid cross-axis count for content lists
  /// (games, events, players, etc.)
  static int getGridCrossAxisCount({int phoneCount = 1}) {
    if (!isTablet) return phoneCount;
    return tabletGridColumns;
  }

  /// Returns max width constraint for content on tablets to prevent
  /// content from stretching too wide on large screens.
  static double get contentMaxWidth {
    if (!isTablet) return double.infinity;
    return tabletContentMaxWidth;
  }

  /// Returns horizontal padding for tablet to center content
  static double get tabletHorizontalPadding {
    if (!isTablet) return 0;
    final excessWidth = _screenWidth - tabletContentMaxWidth;
    return excessWidth > 0 ? excessWidth / 2 : 24.0;
  }

  /// Returns the master panel flex ratio for split-view layouts
  static int get splitViewMasterFlex => 2;

  /// Returns the detail panel flex ratio for split-view layouts
  static int get splitViewDetailFlex => 3;

  /// Returns an adaptive value based on device type
  /// Example: ResponsiveHelper.adaptive(phone: 16.0, tablet: 24.0)
  static T adaptive<T>({required T phone, required T tablet}) {
    return isTablet ? tablet : phone;
  }

  /// Returns an adaptive value based on device and orientation
  static T adaptiveOrientation<T>({
    required T phonePortrait,
    T? phoneLandscape,
    required T tabletPortrait,
    required T tabletLandscape,
  }) {
    if (isTablet) {
      return isLandscape ? tabletLandscape : tabletPortrait;
    }
    return isLandscape ? (phoneLandscape ?? phonePortrait) : phonePortrait;
  }

  /// Returns appropriate card width for grid layouts
  static double getCardWidth({double phoneWidth = double.infinity}) {
    if (!isTablet) return phoneWidth;
    // Calculate card width based on grid columns and spacing
    final availableWidth = min(_screenWidth, tabletContentMaxWidth);
    final spacing = 16.0 * (tabletGridColumns - 1);
    final padding = 32.0; // 16 on each side
    return (availableWidth - spacing - padding) / tabletGridColumns;
  }

  /// Returns appropriate aspect ratio for cards on tablets
  static double getCardAspectRatio({double phoneRatio = 1.0}) {
    if (!isTablet) return phoneRatio;
    // Slightly wider cards on tablet for better visual balance
    return phoneRatio * 1.1;
  }

  /// Returns BoxConstraints for bottom sheets on tablets.
  /// On tablets, sheets are constrained to a max width for better UX.
  /// On phones, no constraints are applied (full width).
  static BoxConstraints? get bottomSheetConstraints {
    if (!isTablet) return null;
    return const BoxConstraints(maxWidth: 500);
  }

  /// Returns the max width for bottom sheets on tablets (500px).
  /// Returns double.infinity on phones.
  static double get bottomSheetMaxWidth {
    return isTablet ? 500.0 : double.infinity;
  }
}

enum DeviceType {
  phone, // iPhone, Android phones
  tablet, // iPad, Android tablets
}

// Extension for easier usage
extension ResponsiveExtension on num {
  //for width
  double get w => ResponsiveHelper.width(toDouble());

  //for height
  double get h => ResponsiveHelper.height(toDouble());

  //for font Size
  double get f => ResponsiveHelper.font(toDouble());

  //for padding, margin - EdgeInsets
  double get sp => ResponsiveHelper.spacing(toDouble());

  //for icon sizing
  double get ic => ResponsiveHelper.icon(toDouble());

  //for border radius
  double get br => ResponsiveHelper.borderRadius(toDouble());
}
