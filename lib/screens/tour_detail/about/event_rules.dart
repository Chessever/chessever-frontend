/// What one point of an event's rules is about, in the order it is read.
enum RuleTopic {
  games('Games'),
  win('To win'),
  level('Equal points'),
  clock('Time for each player'),
  points('Points'),
  draws('Draws'),
  late('Late arrival'),
  teams('Teams'),
  entry('Who can play'),
  days('Days'),
  prizes('Prizes'),
  next('What it leads to'),
  hall('In the playing hall'),
  other('Good to know');

  const RuleTopic(this.title);

  final String title;
}

/// One titled point of the rules.
class EventRule {
  const EventRule(this.topic, this.title, this.text);

  final RuleTopic topic;
  final String title;
  final String text;
}

/// The rules written for an event as titled points: a paragraph is told apart
/// sentence by sentence, and what belongs to another section of the event
/// ("In blitz, ..." on the rapid page) is left out.
///
/// [tour] is the section's own name. [clock] is what the page says itself: a
/// clock in words is not repeated. How many rounds there are is told by the
/// stages, so it is only kept where [shapeToo] asks for it. [match] is an
/// event of two players.
List<EventRule> rulesInPoints(
  String text, {
  String tour = '',
  bool knockout = false,
  bool match = false,
  String clock = '',
  bool shapeToo = false,
}) {
  final cut = tour.indexOf(RegExp(r'[|:]'));
  final own = _tagsIn(cut < 0 ? tour : tour.substring(cut + 1));
  final found = <RuleTopic, List<String>>{};
  var speeds = const <String>{};
  RuleTopic? before;
  var dropped = false;
  final summary = text.split('\n').first;
  for (final sentence in _sentences(text)) {
    final said = _tagsIn(sentence).intersection(_speeds);
    if (_lead(sentence).intersection(_speeds).isNotEmpty) speeds = said;
    final scope = speeds;
    // "Rapid is 15+10; blitz is 3+2" says nothing about the next sentence.
    if (said.length > 1) speeds = const {};
    // "Those points ..." goes on about what was said last, or falls with it.
    final goesOn = _goesOn.hasMatch(sentence);
    RuleTopic? whole = goesOn ? before : null;
    if (goesOn && dropped) continue;
    dropped = false;
    for (final part in sentence.split(RegExp(r';\s+'))) {
      final topic = whole != null && goesOn ? whole : _topicOf(part) ?? whole;
      whole ??= topic;
      if (_noise.hasMatch(part) || dropped && _goesOn.hasMatch(part)) {
        dropped = true;
        continue;
      }
      final lead = _lead(part);
      bool elsewhere(Set<String> kind, Set<String> inherited) {
        final mine = own.intersection(kind);
        final theirs = lead.intersection(kind).isEmpty
            ? inherited
            : _tagsIn(part).intersection(kind);
        if (theirs.isEmpty) return false;
        // "Group A ..." is not for a section with a name of another kind.
        return mine.isEmpty
            ? cut >= 0 && kind == _fields
            : mine.intersection(theirs).isEmpty;
      }

      if (elsewhere(_speeds, scope) || elsewhere(_fields, const {})) continue;
      if (topic == null &&
          !shapeToo &&
          (_shape.hasMatch(part) || summary.contains(part))) {
        continue;
      }
      (found[topic ?? RuleTopic.other] ??= []).add(_tidy(part));
    }
    before = whole;
  }
  if (!match && !knockout && !shapeToo) found.remove(RuleTopic.games);

  // The page has the clock already: "3 min + 2 sec a move".
  if (clock.isNotEmpty &&
      (RegExp(r'^\d+ min \+ \d+ sec a move$').hasMatch(clock) ||
          !found.containsKey(RuleTopic.clock))) {
    found[RuleTopic.clock] = [clock];
  }

  return [
    for (final topic in RuleTopic.values)
      if (found[topic] case final lines?)
        EventRule(
          topic,
          topic != RuleTopic.level
              ? topic.title
              : match
              ? 'If the match is level'
              : knockout || lines.any(_tiedMatch.hasMatch)
              ? 'If a match is level'
              : lines.any(_first.hasMatch)
              ? 'If first place is shared'
              : topic.title,
          lines.join(' '),
        ),
  ];
}

final _goesOn = RegExp(
  r'^(those|these|they|this|next come|both players)\b|\brespectively\b',
  caseSensitive: false,
);

final _tiedMatch = RegExp(r'\btied (knockout )?match\b', caseSensitive: false);

final _first = RegExp(
  r'\bfirst place\b|\bfor first\b|\bdetermines the champion\b',
  caseSensitive: false,
);

const _speeds = {'rapid', 'blitz', 'random'};
const _fields = {
  'open',
  'women',
  'masters',
  'challengers',
  'futures',
  'a',
  'b',
  'compact',
  'seniors',
  'quads',
};

final _tags = <String, RegExp>{
  'rapid': RegExp(r'\brapid\b', caseSensitive: false),
  'blitz': RegExp(r'\bblitz\b', caseSensitive: false),
  'random': RegExp(
    r'\bfischer random\b|\bfreestyle\b|\bchess ?960\b',
    caseSensitive: false,
  ),
  'open': RegExp(r'\bopen\b(?!-)', caseSensitive: false),
  'women': RegExp(r"\bwomen(['’]s)?\b|\bgirls\b", caseSensitive: false),
  'masters': RegExp(r'\bmasters\b', caseSensitive: false),
  'challengers': RegExp(r'\bchallengers\b', caseSensitive: false),
  'futures': RegExp(r'\bfutures\b', caseSensitive: false),
  'a': RegExp(r'\b(group|open)[ -]a\b', caseSensitive: false),
  'b': RegExp(r'\b(group|open)[ -]b\b', caseSensitive: false),
  'compact': RegExp(r'\bcompact\b', caseSensitive: false),
  'seniors': RegExp(r'\bseniors\b', caseSensitive: false),
  'quads': RegExp(r'\bquads\b', caseSensitive: false),
};

Set<String> _tagsIn(String text) => {
  for (final MapEntry(:key, :value) in _tags.entries)
    if (value.hasMatch(text)) key,
};

/// What a sentence is about by its first words: "The 11-round Rapid ...".
Set<String> _lead(String text) =>
    _tagsIn(text.trim().split(RegExp(r'\s+')).take(4).join(' '));

/// Sentences, but "12:00 p.m. Saint Louis" and "U.S. Chess" are not two.
Iterable<String> _sentences(String text) => text
    .split(RegExp(r'\n+|\s·\s|(?<=[.!?])(?<!\b[ap]\.m\.)(?<!U\.S\.)\s+'))
    .map((sentence) => sentence.trim())
    .where((sentence) => sentence.isNotEmpty);

const _months =
    'january|february|march|april|may|june|july|august|september|october|'
    'november|december';

final _topics = <(RuleTopic, RegExp)>[
  (
    RuleTopic.entry,
    RegExp(
      r'\bmust (turn|not have)\b|\bhad not reached\b|\bborn in\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.games,
    RegExp(
      r'^(\w+ )?classical games\.?$|\beach match includes\b|'
      r'\bevery scheduled game\b|\bknockout matches combine\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.days,
    RegExp(
      '\\brest days?\\b|\\brounds? starts?\\b|\\bplay starts\\b|'
      '\\b($_months) \\d',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.level,
    RegExp(
      r'\bti(e|ed|es)\b|\btie-?break|\bplay-?offs?\b|\barmageddon\b|'
      r'\bsudden-death\b|\bbid\b|\bmini-match\b|\d[–-]\d score',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.draws,
    RegExp(
      r'\bdraw (offers?|agreements?)\b|\bagree a draw\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.late,
    RegExp(r'\bminutes late\b|\bdefault time\b', caseSensitive: false),
  ),
  (
    RuleTopic.win,
    RegExp(r'\bfirst (player )?to reach\b', caseSensitive: false),
  ),
  (
    RuleTopic.points,
    RegExp(
      r'\b(wins?|draws?|loss(es)?)\b.*\bpoints?\b|'
      r'\bpoints?\b.*\b(wins?|draws?|loss(es)?)\b|\bstandings use\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.prizes,
    RegExp(
      r'[€$£] ?\d|\b(?<!pairings and )prizes?\b|\bjackpot\b|\btroph(y|ies)\b|\bmedals\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.clock,
    RegExp(
      r'\bminutes?\b|\bseconds?\b|\b\d+\+\d+\b|\bincrements?\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.next,
    RegExp(
      r'\bqualif(y|ies)\b|\btakes the .* title\b|\bnorm\b|\bworld title\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.entry,
    RegExp(
      r'\brated\b|\blicen[cs]e\b|\beligible\b|'
      r'\badmits\b|\bnominations\b|\binvitational\b|\bbelow \d{4}\b',
      caseSensitive: false,
    ),
  ),
  (
    RuleTopic.hall,
    RegExp(r'\bprohibited\b|\belectronic\b', caseSensitive: false),
  ),
  (
    RuleTopic.teams,
    RegExp(r'\bteams?\b|\breserves?\b|\bboards\b', caseSensitive: false),
  ),
];

RuleTopic? _topicOf(String text) {
  for (final (topic, words) in _topics) {
    if (words.hasMatch(text)) return topic;
  }
  return null;
}

/// How many rounds, players and sections: the stages say it.
final _shape = RegExp(
  r'\brounds?\b|\bround[ -]robins?\b|\bswiss\b|\bknockout\b|'
  r'\ball-play-all\b|\bchampionships?\b|\btournaments?\b|\bsections?\b|'
  r'\bgames per player\b|\bfaces all\b|\b(semi-?)?finals?\b',
  caseSensitive: false,
);

/// What is about the festival or the page, not about how to play.
final _noise = RegExp(
  r'\bhub\b|\bseparate\b|\bside (events?|tournaments?)\b|'
  r'\bnot (yet )?(published|confirmed)\b|\bawaiting\b|\bdepends? on the\b|'
  r'\borgani[sz](es|ed by|ing the)\b|\borganizer (advertises|lists)\b|'
  r'\bsee the\b|\bfestival\b|\blaunch presentation\b|\bamounts shown\b|'
  r'\bvenues?\b|\bopening ceremony\b|\breturns to\b|\bare at\b|'
  r'\bprogramme\b|\bcompetitions in\b|\beach play\b|\binstead\b|'
  r'\bruns (january|february|march|april|may|june|july|august|september|'
  r'october|november|december) \d.*\d{4}\b|'
  r'\bconfirmed\b|\bcompleted the field\b|\bfield includes\b|\barrival/',
  caseSensitive: false,
);

/// "15 minutes plus a 10-second increment" as the page says it elsewhere.
String _tidy(String part) {
  var text = part
      .trim()
      .replaceAllMapped(
        RegExp(
          r',? with (an? )?(\d+)([- ]seconds?)( increment)?( per move)?'
          r'(?=[ .;,]|$)',
        ),
        (m) => ', plus ${m[2]} sec a move',
      )
      .replaceAllMapped(
        RegExp(
          r'(\bplus|\+) ?(an? )?(\d+)[- ]seconds?( increment)?( per move)?',
        ),
        (m) => '+ ${m[3]} sec a move',
      )
      .replaceAllMapped(
        RegExp(r'\b(\d+) minutes(?! late)\b'),
        (m) => '${m[1]} min',
      )
      .replaceAll(RegExp(r'\+(?=\d+ min)'), '+ ')
      .replaceAll(RegExp(r'\bfrom move (one|1)\b'), 'from the start')
      .replaceFirst(
        RegExp(
          r'^(in (blitz|rapid), |time control: |(the classical time control '
          r'is|classical games use|each game uses|games use|both sections use) )',
          caseSensitive: false,
        ),
        '',
      );
  if (text.isEmpty) return text;
  text = '${text[0].toUpperCase()}${text.substring(1)}';
  return RegExp(r'[.!?:]$').hasMatch(text) ? text : '$text.';
}
