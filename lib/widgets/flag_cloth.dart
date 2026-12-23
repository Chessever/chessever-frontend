import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

/// A country's flag as cloth: soft folds of light and shade over the flat
/// artwork.
class FlagCloth extends StatelessWidget {
  const FlagCloth(this.country, {super.key, this.depth = 1});

  final String country;
  final double depth;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      CountryFlag.fromCountryCode(
        country,
        theme: const ImageTheme(
          width: double.infinity,
          height: double.infinity,
        ),
      ),
      for (final (angle, colors) in [
        (
          .42,
          [
            0x3D000000,
            0x26FFFFFF,
            0x1F000000,
            0x2BFFFFFF,
            0x33000000,
            0x1AFFFFFF,
            0x2E000000,
            0x24FFFFFF,
            0x47000000,
          ],
        ),
        (
          .16,
          [
            0x24000000,
            0x00000000,
            0x1A000000,
            0x14FFFFFF,
            0x00000000,
            0x1F000000,
          ],
        ),
      ])
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1, -angle),
              end: Alignment(1, angle),
              colors: [
                for (final c in colors)
                  Color(c).withValues(alpha: ((c >> 24) & 0xFF) / 255 * depth),
              ],
            ),
          ),
        ),
    ],
  );
}
