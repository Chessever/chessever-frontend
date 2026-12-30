import 'package:chessever2/utils/device_graphics_tier.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

/// Centralised scroll-cache configuration for the app's list/feed views.
///
/// Flutter's default cache extent is only 250 logical pixels, smaller than a
/// single game/event card. A card scrolled just out of view is therefore
/// disposed and then rebuilt from scratch when scrolled back into view
/// (chess boards re-render, images reload, async work re-runs, layout jumps).
///
/// Expressing the cache as a multiple of the viewport keeps a screenful alive
/// in each scroll direction on mid/high devices, while tightening the window on
/// low-RAM Android hardware to bound mounted widgets and GPU textures.
const ScrollCacheExtent _kListScrollCacheExtentHigh =
    ScrollCacheExtent.viewport(1.5);
const ScrollCacheExtent _kListScrollCacheExtentLow =
    ScrollCacheExtent.viewport(0.5);

const ScrollCacheExtent _kBoardListScrollCacheExtentHigh =
    ScrollCacheExtent.viewport(1.0);
const ScrollCacheExtent _kBoardListScrollCacheExtentLow =
    ScrollCacheExtent.viewport(0.35);

ScrollCacheExtent get kListScrollCacheExtent => DeviceGraphicsTier.isLow
    ? _kListScrollCacheExtentLow
    : _kListScrollCacheExtentHigh;

/// For lists of heavier board cards: one full screen in each direction on
/// mid/high devices, tightened to 0.35 viewports on low-RAM Android devices.
ScrollCacheExtent get kBoardListScrollCacheExtent => DeviceGraphicsTier.isLow
    ? _kBoardListScrollCacheExtentLow
    : _kBoardListScrollCacheExtentHigh;

/// Pixel cache extent for widgets that only accept a raw double instead of a
/// [ScrollCacheExtent], e.g. `ScrollablePositionedList`'s `minCacheExtent`.
/// ScrollablePositionedList 0.3.8 applies its own two-viewport minimum, so
/// this value does not bound tournament data or the mounted window there.
double listCacheExtentPixels(BuildContext context) =>
    MediaQuery.sizeOf(context).height * (DeviceGraphicsTier.isLow ? 0.5 : 1.5);
