import '../art.dart';
import '../core/cup.dart';
import '../core/medal.dart';
import '../core/palette.dart';

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'cup-gold', build: () => buildCup('gold', kGold, 1)),
  TrophyArt(key: 'cup-silver', build: () => buildCup('silver', kSilver, 2)),
  TrophyArt(key: 'cup-bronze', build: () => buildCup('bronze', kBronze, 3)),
  TrophyArt(key: 'medal-gold', build: () => buildMedal(kMedalGold, 1)),
  TrophyArt(key: 'medal-silver', build: () => buildMedal(kMedalSilver, 2)),
  TrophyArt(key: 'medal-bronze', build: () => buildMedal(kMedalBronze, 3)),
];
