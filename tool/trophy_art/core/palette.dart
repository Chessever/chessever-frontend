import 'lottie.dart';
import 'num.dart';

class Metal {
  const Metal({
    required this.deep,
    required this.shadow,
    required this.mid,
    required this.light,
    required this.spec,
    required this.reflect,
    required this.engrDark,
    required this.engrLight,
  });
  final int deep, shadow, mid, light, spec, reflect, engrDark, engrLight;
}

const Metal kGold = Metal(
  deep: 0xFF3F2506,
  shadow: 0xFF855111,
  mid: 0xFFD0921F,
  light: 0xFFF3C04A,
  spec: 0xFFFFF0BE,
  reflect: 0xFFFFD36A,
  engrDark: 0xFF57350A,
  engrLight: 0xFFFFE7A0,
);

const Metal kSilver = Metal(
  deep: 0xFF282D34,
  shadow: 0xFF5F6974,
  mid: 0xFFAEB7C0,
  light: 0xFFDDE3E8,
  spec: 0xFFFDFEFF,
  reflect: 0xFFD5DEE6,
  engrDark: 0xFF363D45,
  engrLight: 0xFFF5F8FA,
);

const Metal kBronze = Metal(
  deep: 0xFF321509,
  shadow: 0xFF723519,
  mid: 0xFFB35E2C,
  light: 0xFFE39355,
  spec: 0xFFFFD0A6,
  reflect: 0xFFEE9A60,
  engrDark: 0xFF472011,
  engrLight: 0xFFFFC48E,
);

class MedalPalette {
  const MedalPalette({
    required this.name,
    required this.hi,
    required this.bright,
    required this.mid,
    required this.shade,
    required this.deep,
    required this.core,
    required this.refl,
    required this.reflHi,
    required this.edge,
    required this.spec,
    required this.light,
    required this.shadow,
    required this.reflect,
    required this.engrDark,
    required this.engrLight,
  });
  final String name;
  final int hi, bright, mid, shade, deep, core, refl, reflHi, edge;
  final int spec, light, shadow, reflect, engrDark, engrLight;
}

const MedalPalette kMedalGold = MedalPalette(
  name: 'gold',
  hi: 0xFFF4C9,
  bright: 0xFFDC80,
  mid: 0xD8A13A,
  shade: 0x9B681F,
  deep: 0x5E3A0E,
  core: 0x2A1705,
  refl: 0xE8B655,
  reflHi: 0xFFDC8E,
  edge: 0x35200A,
  spec: 0xFFF0BE,
  light: 0xF3C04A,
  shadow: 0x855111,
  reflect: 0xFFD36A,
  engrDark: 0x57350A,
  engrLight: 0xFFE7A0,
);

const MedalPalette kMedalSilver = MedalPalette(
  name: 'silver',
  hi: 0xFFFFFF,
  bright: 0xE9EEF4,
  mid: 0xB4BEC9,
  shade: 0x7C8794,
  deep: 0x4A535F,
  core: 0x1B212A,
  refl: 0xCAD4DF,
  reflHi: 0xF4F8FC,
  edge: 0x242A33,
  spec: 0xFDFEFF,
  light: 0xDDE3E8,
  shadow: 0x5F6974,
  reflect: 0xD5DEE6,
  engrDark: 0x363D45,
  engrLight: 0xF5F8FA,
);

const MedalPalette kMedalBronze = MedalPalette(
  name: 'bronze',
  hi: 0xFFDCBE,
  bright: 0xEAA978,
  mid: 0xBB7348,
  shade: 0x884C2F,
  deep: 0x592D1B,
  core: 0x23100A,
  refl: 0xD28B5F,
  reflHi: 0xF5BD94,
  edge: 0x30160C,
  spec: 0xFFD0A6,
  light: 0xE39355,
  shadow: 0x723519,
  reflect: 0xEE9A60,
  engrDark: 0x472011,
  engrLight: 0xFFC48E,
);

MedalPalette medalPaletteFromMetal(Metal m) => MedalPalette(
  name: 'metal',
  hi: m.spec,
  bright: m.reflect,
  mid: m.mid,
  shade: m.shadow,
  deep: m.deep,
  core: m.deep,
  refl: m.reflect,
  reflHi: m.spec,
  edge: m.deep,
  spec: m.spec,
  light: m.light,
  shadow: m.shadow,
  reflect: m.reflect,
  engrDark: m.engrDark,
  engrLight: m.engrLight,
);

const int kWoodDark = 0xFF2A160D;
const int kWoodMid = 0xFF744424;
const int kWoodLight = 0xFFB4784A;
const int kWoodHi = 0xFFE2B07C;
const int kWoodGrain = 0xFF23120A;
const int kWoodRim = 0xFFD49A68;

const List<double> kMetalStops = <double>[0, 0.07, 0.20, 0.29, 0.39, 0.52, 0.63, 0.71, 0.86, 0.95, 1];
const List<double> kWoodStops = <double>[0, 0.08, 0.25, 0.38, 0.58, 0.72, 0.88, 1];

List<int> metalColors(Metal m) => <int>[m.deep, m.mid, m.light, m.spec, m.light, m.mid, m.shadow, m.deep, m.reflect, m.shadow, m.deep];
List<int> get woodColors => <int>[kWoodDark, kWoodMid, kWoodLight, kWoodMid, kWoodDark, kWoodDark, kWoodMid, kWoodDark];

List<Stop> shiftedStops(List<double> base, List<int> colors, double shift) {
  final int n = base.length;
  final List<Stop> out = <Stop>[];
  for (int i = 0; i < n; i++) {
    final double pos = i == 0 ? 0 : (i == n - 1 ? 1 : clampd(base[i] + shift, 0.012, 0.988));
    out.add(Stop(pos, colors[i]));
  }
  return out;
}
