import 'art.dart';
import 'families/acrylic.dart' as acrylic;
import 'families/classic.dart' as classic;
import 'families/column.dart' as column;
import 'families/crystal.dart' as crystal;
import 'families/lava.dart' as lava;
import 'families/modern.dart' as modern;
import 'families/plaque.dart' as plaque;
import 'families/ribbon_medal.dart' as ribbon_medal;
import 'families/urn_cup.dart' as urn_cup;

final Map<String, List<TrophyArt>> kFamilies = <String, List<TrophyArt>>{
  'classic': classic.arts,
  'crystal': crystal.arts,
  'lava': lava.arts,
  'ribbon_medal': ribbon_medal.arts,
  'column': column.arts,
  'urn_cup': urn_cup.arts,
  'acrylic': acrylic.arts,
  'plaque': plaque.arts,
  'modern': modern.arts,
};

List<String> get familyNames => kFamilies.keys.toList(growable: false);

List<TrophyArt> artForFamily(String family) {
  final List<TrophyArt>? list = kFamilies[family];
  if (list == null) {
    throw ArgumentError.value(family, 'family', 'Unknown family. Known: ${familyNames.join(', ')}');
  }
  return list;
}

List<TrophyArt> allArt() => <TrophyArt>[for (final List<TrophyArt> list in kFamilies.values) ...list];
