import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerStandingModel _standing(int? rating) => PlayerStandingModel.fromPlayer(
  TournamentPlayer(
    name: 'Unrated, Player',
    federation: '',
    played: 3,
    rating: rating,
    score: 2,
  ),
);

void main() {
  test('a missing rating is unknown, not a published 0', () {
    final missing = _standing(null);
    expect(missing.hasRating, isFalse);
    expect(missing.score, 0, reason: 'still sorts as the lowest rating');

    final published = _standing(0);
    expect(published.hasRating, isTrue);
    expect(_standing(2412).hasRating, isTrue);

    final roundTrip = PlayerStandingModel.fromJson(missing.toJson());
    expect(roundTrip.hasRating, isFalse);
    expect(roundTrip, missing);
    expect(missing.copyWith(overallRank: 4).hasRating, isFalse);
    expect(
      PlayerStandingModel.fromJson(const {
        'name': 'Old cache',
        'score': 2100,
      }).hasRating,
      isTrue,
    );
  });
}
