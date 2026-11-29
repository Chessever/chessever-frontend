import 'package:chessever2/utils/fide_time_control_pool.dart';
import 'package:flutter_test/flutter_test.dart';

/// The clock strings are real `tours.info.tc` values from production, except
/// in the tests that say they are shapes no section has written yet.
void main() {
  group('fidePoolFromTimeControlText', () {
    void expectPool(String? pool, List<String> texts) {
      for (final text in texts) {
        expect(fidePoolFromTimeControlText(text), pool, reason: text);
      }
    }

    test('a move count is not a base time', () {
      // The Croatian Team Championship 2026 string, stored as rapid because
      // "40 +" was read as forty minutes.
      expectPool('standard', [
        '90/40 + 30 min + 30 sec/move',
        '90/40+30+30',
        "90/40 + 30' + 30\"",
        '90/40 30/rest + 30 sec',
        "90'/40 + 30' + 30''",
        '90 min / 40 moves + 30 min + 30 sec / move',
        '90min/40moves+30min/end+30sec increment per move starting from move 1',
        '100 min / 40 moves + 50 min / 20 moves + 15 min + 30 sec / move',
        '40/90; 30 min + increment 30 sec from start',
        '40/90, SD/30; +30',
        '40/80/d30, SD30/d30',
        '40 moves in 90 min f.b. 30 minutes with 30 seconds added per move',
        '40 moves in 2 hours f.b. 1 hour to complete the game',
        '[90 min (40) + 30 min] + 30 s by move',
        '(100min + 30sec)/40 moves + (30min+30sec)',
      ]);
    });

    test('an hour or more on the first clock is classical', () {
      expectPool('standard', [
        '90 min + 30 sec / move',
        '90+30',
        '90 + 30',
        "90' + 30\"/move",
        '90’+30’’',
        '90m+30s',
        '90min + 30sec/move',
        '60 min',
        "60'",
        '60 D10',
        '90/30',
        '90/90 + 30sipm',
        '90+30 + 30sec. inc',
        '90 + 30 + 30 sec pro Zug',
        '90+30 (15 minutes added after move 40)',
        '90 min + 30 sec/move, plus 15 min + 30 sec/move',
        '90 Minutes Flat',
        '"90 min + 30 sec"',
        'G/90;+30',
        'g60d5',
        'G/60;10d',
        'G:110 + 10 sec',
        'G 90 mins + 30 secs per move',
        'Game 90/+30',
        '1h30/40 - 30\' + [30\'\']',
        '1h50+10',
        '1 h 30 min + 30 s/move',
        '1:30 + 30s/move',
        '1:30.00 + 30 seconds increment from move 1',
        'All moves in 1hr 50 mins + 10 sec inc',
        'Classical',
        'Classic time format',
        'Standard',
        'Classical 90+30',
        'Classical: 90min/40moves + 30min + 30sec/move',
        'Clásico : 60\' + 30\'\'',
        'STD 60\' + 30" de bonus',
        'Standard: 90 minutes with 30 second increment from move 1',
      ]);
    });

    test('base minutes plus increment seconds reaches an hour', () {
      expectPool('standard', [
        '30 min + 30 sec / move',
        "30'+30\"",
        '30+30',
        '45 min + 30 sec / move',
        '45 dakika + 30 saniye / hamle',
        '45+15',
        '45 minutes + 15',
        '50 min + 10 sec',
        "50' + [10\"]",
        '55 min + 5 sec / move',
        '40 min + 20 seg',
        '35 min + 30 sec',
      ]);
    });

    test('more than ten minutes and less than an hour is rapid', () {
      expectPool('rapid', [
        '15 min + 10 sec / move',
        '15+10',
        "15' + 10\"/move",
        '15m+10s',
        '15 Minutes + 05 Seconds',
        '10 min + 5 sec / move',
        '10+5',
        '"10 min + 5 sec"',
        '10 min + 5 sec / move"',
        '10 minutes for game with 5 seconds increment from move 1',
        '10 minutos + 5 segundos por jugada',
        '10 min con 5 segundos por movida',
        '15 minutos para la partida con incrementos de 10 segundos desde el '
            'primer movimi',
        '8 min + 3 sec / move',
        '8 min + 4 sec',
        '12 min.+5 sek.',
        '13+2 seconds',
        '25mins, 5secs increment all moves.',
        '25mins, 5secs delay.',
        '25 min + 5 sec delay / move',
        '25 minutos sin incremento',
        '20 minutes to finish',
        '20 minutes + 2 seconds per move starting from move 41',
        '20 min',
        '45 min + 10 sec / move',
        '40 min + 15 sec / move',
        '25 min + 30 sec / move',
        'g25d5',
        '25 d5',
        'G/25; d5',
        'G/45; d5',
        'G/15;+3',
        'G20+10',
        'G:25 min + 5',
        '1500 + 10',
        '480+4',
        'Rapid',
        "Rapid 10' + 5\"",
        'Rapid: 8 minutes per game with 4 seconds increment from move 1',
        "Rapid: 10 min + 3'' for all game",
      ]);
    });

    test('ten minutes or less is blitz', () {
      expectPool('blitz', [
        '3 min + 2 sec / move',
        '3+2',
        '3+0',
        "3' + 2\"",
        '3m+2s',
        '3min/all + 2s/move',
        '3 minutos + 2 segundos por jugada',
        '3 minutes with 2 second increment from move 1',
        '5 min + 3 sec / move',
        '5+0',
        '5 min',
        '5 min + 5 sec / move',
        '7 min + 3 sec',
        '4 min + 2 sek',
        '2 min + 1 sec / move',
        '1+0',
        'G/3;+2',
        'G3 + 2"',
        'Blitz',
        'Blitz 3+2',
        'Blitz time-control',
      ]);
    });

    test('several controls in one text are declined', () {
      expectPool(null, [
        'Rounds 1-11: 90+30 classical, 30 min added at move 40 | '
            'Playoff: 15+10 rapid, then 5+2 blitz',
        'Round 1-3: 20min + 5 sec / move. Round 4-7: 90min + 30 sec / move',
        'rounds 1-3 20 min + 10 sec, rounds 4-7 90 mins + 30 sec increment',
        'R1-4: 15 min + 5 sek, R5-8: 90 min + 30 sek',
        'R1-2: 15+5, R3: 45+15, R4-7: 90+30',
        '1-3: 20 minutes + 5 sec  4-7: 90 minutes + 30 sec',
        '1.-5. k. - 30 min +30 sec / 6.-7.k. - 60 min +30 sec',
        "2 Games 90' + 30\" / Tiebreaks 3' + 2\" / Armagedoon white 3' "
            "black 2'",
        "2 Games 25' + 10\" / Tiebreaks 3' + 2\" / Armagedoon white 3' "
            "black 2'",
        "5'+3\" / 15'+10\"",
        '5+1 / 3+1 / 1+1',
        '5+1, 3+1 and 1+1',
        '(30+10), (30+10), (10+5), (10+5), (5+3), (5+3)',
        "45'+10\" (90'+30\")",
        '25+10 and 90+30',
        '20+5 & 90+30',
        '15 min + 10 sec and 90 min + 30 sec',
        "15' + 5'' rounds 1,2  then 90' + 30'' round 3 onwards",
        'Rapid 25 min + 10 sec / move | Blitz 5 min + 2 sec / move',
        'Rapid: 10min + 5sec Blitz: 3min+2sec',
        'Match Boards 1-6: 90 min + 30 sec | Match Boards 7-8 : 50 min + 10 '
            'sec',
        'Championship Section: 110+10|  U2100 - U1100 Sections: 100+10',
        '2 x 12 min + 3 sec/move',
        "3 x 3’ + 2’’; 3 x 6’ + 3’’; 3  x 9’ + 4’’",
        '3+0 games',
        'GM: 60 seconds  / Opponent: 5 min',
        'Classical & Rapid',
        'Rapid and Blitz',
        'Blitz & Bullet',
        'Round 1-3: Rapid; Round 4-9: Classical',
      ]);
    });

    test('text that is not a clock is declined', () {
      expectPool(null, [
        '',
        '   ',
        'Multiple',
        'Classsical',
        'Carlsen, Nepomniachtchi, Vachier-Lagrave',
        r'$36,000 in prizes',
        '500.000 pesos in prizes.',
        'January 25-29',
        '14 Teams',
        '8-team Knockout',
        '12-game match',
        'adjudication after 15 min',
        '3 sec 2 move',
        '45" + 30\'',
        '90 in + 30 sec/move',
      ]);
      expect(fidePoolFromTimeControlText(null), isNull);
    });

    test('shapes no section has written yet are declined, not guessed', () {
      expectPool(null, [
        // Seconds, or a base and an increment either way round.
        '180+2',
        '25/10',
        '60+1',
        '60+0',
        '120+1',
        // Minutes and seconds, not hours and minutes.
        '3:00 + 2',
        '5:00+3',
        '1:00+1',
        // A length of time, not a base and an increment.
        '2 min 30 sec',
        '2\'30"',
        // A second control after a classical first one.
        '90+30 / 15+10 / 3+2',
        '90+30, 15+10, 3+2',
        '90+30 then 15+10',
        '60+30 final 15+10',
        '90 min + 30 sec, tie break 15 min + 10 sec',
        '90 min + 30 sec, play off 3+2',
        '90+30; TB 3+2',
        // A mark with no clock behind it.
        '30+ players',
        '65+',
        '15 +',
        // A number no clock has.
        '15+9223372036854775808',
        '15 min + 10000000000000000000 sec',
      ]);
      // The same shapes with a clock in them are still read.
      expectPool('standard', ['2:00 + 30', '1:00 + 30', '60+30', 'g60+5']);
    });

    test('the same text is answered the same way twice', () {
      for (var i = 0; i < 2; i++) {
        expect(fidePoolFromTimeControlText('15 min + 10 sec'), 'rapid');
        expect(fidePoolFromTimeControlText('14 Teams'), isNull);
      }
    });

    test('a named list that the clock contradicts is declined', () {
      expect(fidePoolFromTimeControlText("Rapid 3' +2''"), isNull);
    });

    test('ten minutes with no increment is left to the labels', () {
      // Blitz by FIDE's letter, run and labelled as rapid (Esports World
      // Cup). The reader does not pick a side.
      expectPool(null, [
        '10 min',
        '10 min, no increment',
        '10 min + 0 sec / move',
        '10min KO',
      ]);
      expect(fidePoolFromTimeControlText('10 min + 2 sec'), 'rapid');
      expect(fidePoolFromTimeControlText('8 min + 2 sec'), 'blitz');
    });
  });

  group('fidePoolFromPgnTimeControlTag', () {
    String? pool(String tag) =>
        fidePoolFromPgnTimeControlTag('[TimeControl "$tag"]');

    test('a base of 300 or more is seconds', () {
      expect(pool('300+3'), 'blitz');
      expect(pool('300'), 'blitz');
      expect(pool('600+1'), 'rapid');
      expect(pool('900+10'), 'rapid');
      expect(pool('2700+10'), 'rapid');
      expect(pool('5400+30'), 'standard');
    });

    test('organizer tags written in minutes are read as minutes', () {
      // 32,077 games carried "90+30" in the 120 days before this was fixed,
      // all but one of them in sections labelled standard. Read as seconds
      // it is rapid.
      expect(pool('90+30'), 'standard');
      expect(pool('45+30'), 'standard');
      expect(pool('50+10'), 'standard');
      expect(pool('110+10'), 'standard');
      expect(pool('90'), 'standard');
      expect(pool('10+5'), 'rapid');
      expect(pool('15+5'), 'rapid');
      expect(pool('10+3'), 'rapid');
      expect(pool('45+10'), 'rapid');
    });

    test('readings that agree need no choice', () {
      expect(pool('3+2'), 'blitz');
      expect(pool('5+3'), 'blitz');
      expect(pool('15+10'), 'rapid');
      expect(pool('25+10'), 'rapid');
    });

    test('three and four minutes in seconds stay blitz', () {
      expect(pool('180'), 'blitz');
      expect(pool('180+2'), 'blitz');
      expect(pool('240+2'), 'blitz');
    });

    test('60 and 120 are both a real blitz and a real classical clock', () {
      // "60+30" is sixty minutes in 102 classical sections; "60" and "120"
      // are bullet and blitz on chess.com events. The section decides.
      expect(pool('60+30'), isNull);
      expect(pool('60'), isNull);
      expect(pool('60+1'), isNull);
      expect(pool('120'), isNull);
      expect(pool('120+30'), isNull);
    });

    test('ten minutes flat is left to the section', () {
      // "600" is on 881 games of rapid sections (Russian Rapid Championship,
      // Esports World Cup) and on none of a blitz one.
      for (final tag in ['600', '600+0', '10+0']) {
        expect(pool(tag), isNull, reason: tag);
        expect(
          isTenMinuteFlatPgnTimeControlTag('[TimeControl "$tag"]'),
          isTrue,
          reason: tag,
        );
      }
      for (final tag in ['600+1', '10', '10+5', '6000', '1600']) {
        expect(
          isTenMinuteFlatPgnTimeControlTag('[TimeControl "$tag"]'),
          isFalse,
          reason: tag,
        );
      }
      expect(isTenMinuteFlatPgnTimeControlTag(null), isFalse);
    });

    test('a lone number under an hour is an increment that lost its base', () {
      // "30" is on 172 games of 90+30 sections, "5" on a 10+5 section, "10"
      // on a 45+10 one.
      expect(pool('30'), isNull);
      expect(pool('5'), isNull);
      expect(pool('10'), isNull);
    });

    test('no tag, a complex tag and a zero base are not a pool', () {
      expect(fidePoolFromPgnTimeControlTag(null), isNull);
      expect(fidePoolFromPgnTimeControlTag(''), isNull);
      expect(fidePoolFromPgnTimeControlTag('1. e4 e5'), isNull);
      expect(pool('40/5400+30:1800+30'), isNull);
      expect(pool('-'), isNull);
      expect(pool('0'), isNull);
      expect(pool('200+5'), isNull);
    });
  });

  group('resolveTourFidePool', () {
    test('a classical section under an event labelled rapid', () {
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: '90/40 + 30 min + 30 sec/move',
          eventLabel: 'rapid',
        ),
        'standard',
      );
      // A row cached before the section's label was read.
      expect(
        resolveTourFidePool(
          clockText: '90/40 + 30 min + 30 sec/move',
          eventLabel: 'rapid',
        ),
        'standard',
      );
    });

    test('Lichess fills in "standard": it never overrides a fast clock', () {
      // Cup of Russia 2026 Rapid Grand Prix: the form's default over 15+10.
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: '15 min + 10 sec',
          eventLabel: 'rapid',
        ),
        'rapid',
      );
      // And not by itself: the event's label stands when the clock is
      // not readable.
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: 'R1-4: 15+5, R5-8: 90+30',
          eventLabel: 'blitz',
        ),
        'blitz',
      );
      expect(resolveTourFidePool(declared: 'standard'), 'standard');
    });

    test('a side event keeps its own list inside a classical festival', () {
      expect(
        resolveTourFidePool(
          declared: 'standard',
          clockText: '3 min + 2 sec / move',
          eventLabel: 'standard',
        ),
        'blitz',
      );
      expect(
        resolveTourFidePool(clockText: 'Blitz', eventLabel: 'standard'),
        'blitz',
      );
    });

    test('rapid or blitz on the section decides when the clock cannot', () {
      expect(
        resolveTourFidePool(
          declared: 'blitz',
          clockText: '5+1, 3+1 and 1+1',
          eventLabel: 'standard',
        ),
        'blitz',
      );
      expect(
        resolveTourFidePool(declared: 'rapid', clockText: '10 min'),
        'rapid',
      );
      expect(
        resolveTourFidePool(declared: 'rapid', eventLabel: 'blitz'),
        'rapid',
      );
    });

    test('the clock outranks a label that contradicts it', () {
      expect(
        resolveTourFidePool(
          declared: 'rapid',
          clockText: '3 min + 2 sec / move',
          eventLabel: 'blitz',
        ),
        'blitz',
      );
      expect(
        resolveTourFidePool(
          declared: 'blitz',
          clockText: '75 min + 30 sec',
          eventLabel: 'standard',
        ),
        'standard',
      );
    });

    group('a section cloned from another keeps the other clock', () {
      const mastersClock =
          '40 moves in 90 min f.b. 30 minutes with 30 seconds added per move';

      test('the classical section of a triathlon reading the rapid clock', () {
        // Biel 2026, tour t5Qe6UGB: games of an hour, text copied from the
        // rapid section. Lichess rated it standard.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '10 minutes + 5 seconds increment per move',
            eventLabel: 'standard',
            sectionName:
                '59th Biel International Chess Festival 2026 | '
                'Biel Hospital Center(TRI)|Standard',
          ),
          'standard',
        );
      });

      test('a rapidplay reading the masters clock', () {
        // London Chess Classic 2026: five rounds a day, ninety minutes
        // apart, under the clock of the Masters.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: mastersClock,
            eventLabel: 'rapid',
            sectionName: 'London Chess Classic 2026: Super Rapidplay',
          ),
          'rapid',
        );
        // The event's label is rewritten by the data hub and has read
        // "standard" and "rapid" for this event within an hour.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: mastersClock,
            eventLabel: 'standard',
            sectionName: 'London Chess Classic 2026: Super Rapidplay',
          ),
          'rapid',
        );
        // The Masters of the same event: same clock, same label.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: mastersClock,
            eventLabel: 'rapid',
            sectionName: 'London Chess Classic 2026: Masters',
          ),
          'standard',
        );
      });

      test('a blitz section reading the rapid clock', () {
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            clockText: '10 minutes + 5 seconds increment per move',
            eventLabel: 'standard',
            sectionName: 'Biel 2026 | Hospital Center(TRI)|Blitz',
          ),
          'blitz',
        );
      });

      test('a blitz side event that kept the open\'s clock', () {
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '90 min + 30 sec / move',
            eventLabel: 'standard',
            sectionName: '5. Open Hvar 2026 | Blitz',
          ),
          'blitz',
        );
      });

      test('a list in the event\'s part of the name is not the section', () {
        // A sponsor, not a time control.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: "90' + 30\"/move",
            eventLabel: 'standard',
            sectionName: '2025 Blitz Fuel GM/IM Invitational | GM-A',
          ),
          'standard',
        );
        // "Friday Night Blitz" played at 15+3: the label is with the clock.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '15+3',
            eventLabel: 'rapid',
            sectionName: 'Friday Night Blitz 05.22.2026',
          ),
          'rapid',
        );
      });

      test('a rapid or blitz label on the clock\'s side keeps the clock', () {
        // The section's own label and its clock agree: two against a name.
        // (This misses the one section where both were cloned, Bangkok
        // Summer Open 2026 | Rapid: played at 10+2 under "3 min + 2 sec",
        // fideTC blitz and a "3+2" tag on every game.)
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            clockText: '3 min + 2 sec / move',
            eventLabel: 'standard',
            sectionName: 'Summer Open 2026 | Rapid',
          ),
          'blitz',
        );
      });

      test('the event label never decides between a name and a clock', () {
        // The label is rewritten by the data hub; a classical section must
        // not turn blitz because its event's title has a sponsor in it.
        for (final label in ['standard', 'rapid', 'blitz']) {
          expect(
            resolveTourFidePool(
              declared: 'standard',
              clockText: "90' + 30\"/move",
              eventLabel: label,
              sectionName: '2025 Blitz Fuel GM/IM Invitational | GM-A',
            ),
            'standard',
            reason: label,
          );
          expect(
            resolveTourFidePool(
              declared: 'standard',
              clockText: '15+3',
              eventLabel: label,
              sectionName: 'Friday Night Blitz 05.22.2026',
            ),
            'rapid',
            reason: label,
          );
        }
      });

      test('the section\'s own part of a name that spells two lists', () {
        // "National Rapid & National Blitz ... | Blitz" under the rapid
        // section's clock.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: "15' + 10\"/move",
            eventLabel: 'rapid',
            sectionName:
                '3rd National Rapid & 2nd National Blitz Chess Championship '
                'Nepal - 2026| Blitz',
          ),
          'blitz',
        );
        // The word one part before the last still belongs to the section.
        expect(
          resolveTourFidePool(
            clockText: '15 min + 10 sec',
            eventLabel: 'rapid',
            sectionName: 'Youth Festival 2026 | Blitz | G18',
          ),
          'blitz',
        );
      });

      test('the name alone does not overrule the clock', () {
        // Nothing but the name says rapid: the clock stands.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '90 min + 30 sec / move',
            eventLabel: 'standard',
            sectionName: 'Rapid Wien Open 2026',
          ),
          'standard',
        );
        // The section's own rapid or blitz label is on the clock's side.
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            clockText: '3 min + 2 sec / move',
            eventLabel: 'rapid',
            sectionName: 'Team Rapid Cup 2026',
          ),
          'blitz',
        );
        // A name with two lists, or none, says nothing.
        expect(
          resolveTourFidePool(
            clockText: '3 min + 2 sec / move',
            eventLabel: 'rapid',
            sectionName: 'World Rapid & Blitz 2026 | Open',
          ),
          'blitz',
        );
        expect(
          resolveTourFidePool(
            clockText: '15 min + 10 sec',
            eventLabel: 'standard',
            sectionName: 'London Chess Classic 2026: Juniors',
          ),
          'rapid',
        );
      });

      test('a name that agrees with the clock changes nothing', () {
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: '15 min + 10 sec',
            eventLabel: 'standard',
            sectionName: 'Cup of Russia 2026 | Final Rapid Grand Prix',
          ),
          'rapid',
        );
      });
    });

    group('a section with no clock to read', () {
      test('its own part of the name comes before every label', () {
        // Ukrainian U20 2025 | Boys Classical: games of ninety minutes under
        // an event labelled blitz.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'blitz',
            sectionName: 'Ukrainian U20 Championships 2025 | Boys Classical',
          ),
          'standard',
        );
        // Five-minute games in a festival labelled standard.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'standard',
            sectionName:
                'Pesta Sukan Kementerian Kewangan 2026 Kali Ke-47 | Blitz',
          ),
          'blitz',
        );
        // A blitz section cloned from the rapid one, label and all.
        expect(
          resolveTourFidePool(
            declared: 'rapid',
            eventLabel: 'rapid',
            sectionName: 'XLI Intersuj 2026 | Blitz',
          ),
          'blitz',
        );
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            eventLabel: 'blitz',
            sectionName: "WR Women's Chess Tour 2026 - Grand Final | Rapid",
          ),
          'rapid',
        );
      });

      test('the Spanish and Portuguese words for rapid', () {
        // Colombia Nacional Rápidas y Blitz: fifteen-minute games in the
        // "Rapidas" sections of an event labelled blitz.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'blitz',
            sectionName: 'Colombia Nacional Rápidas y Blitz | Rapidas Sub 10',
          ),
          'rapid',
        );
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'standard',
            sectionName: 'I Torneio Internacional de Cascavel - Rápido',
          ),
          'rapid',
        );
        // Its blitz section, with a clock.
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            clockText: '3 min + 2 seg',
            eventLabel: 'blitz',
            sectionName: 'Colombia Nacional Rápidas y Blitz | Blitz Sub 10',
          ),
          'blitz',
        );
      });

      test('a list anywhere in the name comes before the event label', () {
        // Twenty-five-minute games, an event labelled standard.
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'standard',
            sectionName:
                '1st Castle Masters International Open Rapid FIDE Rated '
                'Chess Tournament 2026',
          ),
          'rapid',
        );
        // But after the section's own rapid or blitz label.
        expect(
          resolveTourFidePool(
            declared: 'blitz',
            eventLabel: 'standard',
            sectionName: 'Rapid Wien Chess Festival 2026',
          ),
          'blitz',
        );
      });

      test('a text it cannot read is no clock either', () {
        expect(
          resolveTourFidePool(
            declared: 'standard',
            clockText: 'R1-4: 15+5, R5-8: 90+30',
            eventLabel: 'standard',
            sectionName: 'Autumn Festival 2026 | Blitz',
          ),
          'blitz',
        );
      });

      test('a name that says nothing leaves the labels as they were', () {
        expect(
          resolveTourFidePool(
            declared: 'rapid',
            eventLabel: 'blitz',
            sectionName: 'London Chess Classic 2026: Juniors',
          ),
          'rapid',
        );
        expect(
          resolveTourFidePool(
            declared: 'standard',
            eventLabel: 'rapid',
            sectionName: 'World Rapid & Blitz 2026 | Open',
          ),
          'rapid',
        );
      });
    });

    test(
      'with nothing from the section, the event label is used as before',
      () {
        expect(resolveTourFidePool(eventLabel: 'rapid'), 'rapid');
        expect(resolveTourFidePool(eventLabel: 'Blitz'), 'blitz');
        expect(resolveTourFidePool(eventLabel: 'classical'), 'standard');
        expect(resolveTourFidePool(eventLabel: 'bullet'), 'bullet');
        expect(resolveTourFidePool(eventLabel: '  '), 'standard');
        expect(resolveTourFidePool(), 'standard');
      },
    );
  });
}
