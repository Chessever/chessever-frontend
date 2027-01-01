import 'package:flutter/widgets.dart';

/// The children of an [AnimatedSwitcher], each key once.
///
/// A child that comes and goes faster than it fades is on its way out twice,
/// and a [Stack] takes a key only once. The newest stays.
List<Widget> switcherLayers(Widget? current, List<Widget> previous) {
  final layers = <Key?, Widget>{};
  for (final layer in [...previous, ?current]) {
    layers.remove(layer.key);
    layers[layer.key] = layer;
  }
  return layers.values.toList();
}

/// [AnimatedSwitcher.defaultLayoutBuilder] with [switcherLayers]. Every
/// [AnimatedSwitcher] without a layout of its own uses it: a second tap on a
/// button can bring a child back before its last copy has gone.
Widget switcherStack(Widget? current, List<Widget> previous) => Stack(
  alignment: Alignment.center,
  children: switcherLayers(current, previous),
);
