import 'package:flutter/widgets.dart';

/// The children of an [AnimatedSwitcher]'s own `layoutBuilder`, each key once.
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
