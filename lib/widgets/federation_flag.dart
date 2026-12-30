import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:country_flags/country_flags.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_svg/flutter_svg.dart';
// country_flags bundles its vector artwork as ScalableImage assets.
// ignore: depend_on_referenced_packages
import 'package:jovial_svg/jovial_svg.dart';

class FederationFlag extends StatelessWidget {
  const FederationFlag({
    super.key,
    required this.federation,
    this.width,
    this.height,
    this.borderRadius,
  }) : _contained = false;

  /// Draws the complete flag in its original proportions, even in a tall box.
  const FederationFlag.contained({
    super.key,
    required this.federation,
    this.width,
    this.height,
    this.borderRadius,
  }) : _contained = true;

  /// Federation value from APIs.
  /// Can be ISO2 ("US"), FIDE alpha-3 ("USA"), or a country name ("Norway").
  final String? federation;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final bool _contained;

  /// UK constituent countries that need special flag handling.
  /// Maps FIDE codes to flutter_country_flags PNG asset names.
  static const Map<String, String> _ukSubdivisions = {
    'ENG': 'gb-eng',
    'SCO': 'gb-sct',
    'WLS': 'gb-wls',
  };

  /// Federation values from the Gamebase API that mean "no real federation
  /// resolved" — TWIC fills this in for historical / unrated / unknown players.
  /// Treat them as an unknown placeholder, not as a player without a country
  /// ([CountryUtils.isWithoutCountry]), who gets the FIDE mark.
  static const Set<String> _unknownSentinels = {
    'unknown',
    'unrated',
    'n/a',
    'na',
    '?',
    '-',
  };

  /// True when [federation] resolves to a visible country or FIDE flag.
  ///
  /// Use this before adding surrounding spacing so missing/unknown values do not
  /// leave an empty flag slot.
  static bool hasVisibleFlag(String? federation) {
    final raw = (federation ?? '').trim();
    final normalized = raw.toUpperCase();

    if (raw.isEmpty) return false;
    final lowerRaw = raw.toLowerCase();
    if (_unknownSentinels.contains(lowerRaw)) return false;
    if (CountryUtils.isWithoutCountry(raw)) return true;
    if (_ukSubdivisions.containsKey(normalized)) return true;
    if (lowerRaw == 'england' ||
        lowerRaw == 'scotland' ||
        lowerRaw == 'wales') {
      return true;
    }

    final iso2 = _resolveIso2(raw, normalized);

    return iso2 != null && iso2.length == 2;
  }

  /// The ISO 3166 alpha-2 code [federation] names (an ISO2 or FIDE code, or
  /// a country name), or null when it names no country: unknown, FIDE, or a
  /// UK nation (England, Scotland, Wales have no ISO2 of their own).
  static String? iso2Of(String? federation) {
    final raw = (federation ?? '').trim();
    final normalized = raw.toUpperCase();
    if (raw.isEmpty || _unknownSentinels.contains(raw.toLowerCase())) {
      return null;
    }
    if (CountryUtils.isWithoutCountry(raw)) return null;
    if (_ukSubdivisions.containsKey(normalized)) return null;
    final iso2 = _resolveIso2(raw, normalized);
    return iso2 != null && iso2.length == 2 ? iso2 : null;
  }

  // country_picker's CountryService builds ~250 Country objects in its
  // constructor. A flag sits in every game card and standings row, and
  // hasVisibleFlag plus build each looked the country up, so one instance and a
  // memo per federation string replace a table rebuild on every card build.
  static final CountryService _countries = CountryService();
  static final Map<String, String?> _iso2ByFederation = {};

  /// ISO2 for a trimmed federation value that is not one of the special cases
  /// handled by the callers (unknown sentinels, FIDE, UK subdivisions).
  static String? _resolveIso2(String raw, String normalized) {
    if (_iso2ByFederation.containsKey(raw)) return _iso2ByFederation[raw];

    String? iso2;
    if (normalized.length == 2) {
      iso2 = _countries.findByCode(normalized)?.countryCode;
    } else if (normalized.length == 3) {
      final mapped = CountryUtils.toIso2Code(normalized);
      iso2 = _countries.findByCode(mapped)?.countryCode;
    } else {
      // Country name (e.g. "Norway", "Austria") — use manual mapping first
      // (more reliable), then fall back to country_picker's name lookup.
      final manual = CountryUtils.countryNameToIso2(raw);
      iso2 = manual.isNotEmpty ? manual : CountryUtils.getCountryCode(raw);
    }

    // Federation values are a small closed set; the cap only guards against
    // unexpected free text from an API.
    if (_iso2ByFederation.length >= 2048) _iso2ByFederation.clear();
    return _iso2ByFederation[raw] = iso2;
  }

  @override
  Widget build(BuildContext context) {
    final raw = (federation ?? '').trim();
    final normalized = raw.toUpperCase();

    if (raw.isEmpty) {
      return _noFlag();
    }

    final lowerRaw = raw.toLowerCase();

    if (_unknownSentinels.contains(lowerRaw)) {
      return _noFlag();
    }

    // Neutral players (FID, e.g. RU/BY) and players FIDE lists under no
    // country (NON). Show the FIDE logo so the slot isn't blank when no
    // backfill resolved a real country.
    if (CountryUtils.isWithoutCountry(raw)) {
      return _fideLogoFlag(context);
    }

    if (normalized == 'URS') {
      // Public-domain state flag, Wikimedia Commons: Flag of the Soviet Union.svg.
      return ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.circular(3),
        child: SvgPicture.asset(
          'assets/svgs/federation_urs.svg',
          width: width,
          height: height,
          fit: _contained ? BoxFit.contain : BoxFit.cover,
          semanticsLabel: 'Soviet Union',
        ),
      );
    }

    // Handle UK subdivisions (England, Scotland, Wales) with their own flags.
    if (_ukSubdivisions.containsKey(normalized)) {
      return _ukSubdivisionFlag(context, normalized);
    }
    if (lowerRaw == 'england') return _ukSubdivisionFlag(context, 'ENG');
    if (lowerRaw == 'scotland') return _ukSubdivisionFlag(context, 'SCO');
    if (lowerRaw == 'wales') return _ukSubdivisionFlag(context, 'WLS');

    final iso2 = _resolveIso2(raw, normalized);

    if (iso2 == null || iso2.length != 2) {
      return _noFlag();
    }

    return _iso2Flag(context, iso2);
  }

  Widget _iso2Flag(BuildContext context, String iso2) {
    if (_contained) {
      final code = FlagCode.fromCountryCode(iso2);
      if (code != null) return _vectorFlag(code);
    }
    final radius = borderRadius ?? BorderRadius.circular(3);
    return ClipRRect(
      borderRadius: radius,
      child: iso2 == _kosovoIso2
          ? CountryFlag.fromCountryCode(
              iso2,
              theme: ImageTheme(width: width, height: height),
            )
          : _packageFlagAsset(
              context,
              assetCode: iso2.toLowerCase(),
              fallbackLabel: iso2.toUpperCase(),
            ),
    );
  }

  /// `flutter_country_flags` bundles `xk.png` but its code resolver never
  /// reaches the asset: neither its `Country` enum nor its ISO code table
  /// lists XK, so it paints the grey fallback tile instead. `country_flags`
  /// renders Kosovo correctly and is already used for event flags.
  static const _kosovoIso2 = 'XK';

  Widget _ukSubdivisionFlag(BuildContext context, String fideCode) {
    final assetCode = _ukSubdivisions[fideCode];
    if (assetCode == null) return _noFlag();
    if (_contained) {
      // The asset is named by ISO 3166-2, which calls Scotland SCT.
      return _vectorFlag(assetCode);
    }

    final radius = borderRadius ?? BorderRadius.circular(3);
    return ClipRRect(
      borderRadius: radius,
      child: _packageFlagAsset(
        context,
        assetCode: assetCode,
        fallbackLabel: fideCode,
      ),
    );
  }

  int? _scaledCacheWidth(BuildContext context) {
    final w = width;
    if (w == null || !w.isFinite || w <= 0) return null;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return (w * dpr).ceil();
  }

  int? _scaledCacheHeight(BuildContext context) {
    final h = height;
    if (h == null || !h.isFinite || h <= 0) return null;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return (h * dpr).ceil();
  }

  Widget _packageFlagAsset(
    BuildContext context, {
    required String assetCode,
    required String fallbackLabel,
  }) {
    final cacheWidth = _scaledCacheWidth(context);
    final cacheHeight = cacheWidth == null ? _scaledCacheHeight(context) : null;
    return Image.asset(
      'assets/$assetCode.png',
      package: 'flutter_country_flags',
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fit: _contained ? BoxFit.contain : BoxFit.cover,
      errorBuilder: (_, _, _) => _flagFallback(fallbackLabel),
    );
  }

  Widget _flagFallback(String label) {
    return Container(
      width: width,
      height: height,
      color: Colors.grey[300],
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: (width ?? 20) * 0.2,
          fontWeight: FontWeight.bold,
          color: Colors.grey[600],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _vectorFlag(String code) => ClipRRect(
    borderRadius: borderRadius ?? BorderRadius.zero,
    child: SizedBox(
      width: width,
      height: height,
      child: ScalableImageWidget.fromSISource(
        si: ScalableImageSource.fromSI(
          rootBundle,
          'packages/country_flags/res/si/$code.si',
        ),
        fit: BoxFit.contain,
      ),
    ),
  );

  /// Unknown/missing federation should not render a generic flag-like symbol.
  /// Cards and player rows should only show a flag when we know the country.
  Widget _noFlag() => const SizedBox.shrink();

  Widget _fideLogoFlag(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(3);
    final cacheWidth = _scaledCacheWidth(context);
    final cacheHeight = cacheWidth == null ? _scaledCacheHeight(context) : null;
    return ClipRRect(
      borderRadius: radius,
      child: Image.asset(
        PngAsset.fideLogo,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        fit: _contained ? BoxFit.contain : BoxFit.cover,
      ),
    );
  }
}
