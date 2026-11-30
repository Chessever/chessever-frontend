import 'package:chessever2/screens/chessboard/utils/board_learn_demo.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/learn/learn_destinations.dart';
import 'package:chessever2/screens/learn/learn_gesture.dart';
import 'package:chessever2/screens/learn/learn_models.dart';

/// Every lesson Learn teaches, the lead first, then by area.
///
/// Each lesson names a real interaction, in the words its own screen uses,
/// and its Show me goes to that screen. Before adding one, check the
/// gesture still exists where the lesson says, and that Show me lands on a
/// screen that has something to try it on.
final List<LearnLesson> learnLessons = [
  // ---------------------------------------------------------- on the board
  LearnLesson(
    id: 'board-explorer',
    area: LearnArea.board,
    gesture: LearnGesture.swipe,
    title: 'Swipe the moves for the Opening Explorer',
    summary:
        'Every game has a second panel. Swipe left on the moves to see what '
        'was played from this position. The first 10 moves are free; past '
        'that the explorer is Premium.',
    scene: const LearnScene(
      title: 'Moves',
      lines: ['1. e4 e5  2. Nf3 d6', '3. d4 Bg4  4. dxe5 Bxf3', '5. Qxf3 dxe5'],
      nextTitle: 'Opening Explorer',
      nextLines: ['6. Bc4', '6. Nc3', '6. Bb5+'],
    ),
    where: 'Any game · the moves under the board',
    steps: const [
      LearnStep(
        'Swipe left on the moves.',
        'The notation slides away and the explorer takes its place, for the '
            'position on the board.',
      ),
      LearnStep(
        'Tap a move to play it.',
        'The explorer follows, one position at a time. When only a few games '
            'reach a position, they are listed under the moves.',
      ),
      LearnStep('Swipe right', 'to go back to the moves.'),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.explorer,
        hint: 'Swipe right on the explorer to go back to the moves.',
      ),
      preferLive: false,
      // After 5...dxe5: White to play move 6, as the demo shows.
      classicMoveIndex: 9,
    ),
  ),
  LearnLesson(
    id: 'board-swipe-games',
    area: LearnArea.board,
    gesture: LearnGesture.swipe,
    title: 'Swipe the board to the next game',
    summary:
        'A board opened from a round holds the whole round. Swipe sideways '
        'to go from game to game without going back.',
    scene: const LearnScene(
      title: 'Board 1',
      lines: ['White to move', 'Move 24'],
      nextTitle: 'Board 2',
      nextLines: ['Black to move', 'Move 31'],
    ),
    where: 'Any event · Games · any game',
    steps: const [
      LearnStep(
        'Swipe left or right across the board.',
        'The next or previous game slides in, at its own position.',
      ),
      LearnStep(
        'Tap the players’ names at the top.',
        'Every game of the round drops down; tap one to jump straight to it.',
      ),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.swipeGames,
        hint: 'Swipe across the board for the next game.',
      ),
    ),
  ),
  LearnLesson(
    id: 'board-like',
    area: LearnArea.board,
    gesture: LearnGesture.doubleTap,
    title: 'Double-tap the board to like a game',
    summary:
        'Double-tap the same square and the game is kept in My Likes, to '
        'replay, share or study later.',
    scene: const LearnScene(
      title: 'Board',
      lines: ['Double-tap one square'],
      nextTitle: 'Liked',
      nextLines: ['Saved to My Likes'],
    ),
    where: 'Any game · the board',
    steps: const [
      LearnStep(
        'Double-tap one square.',
        'Two quick taps on the same square, anywhere on the board.',
      ),
      LearnStep('Find it again', 'in My Likes, on My Space.'),
    ],
    showMe: (context, ref) =>
        learnOpenBoard(context, const BoardLearnRequest(BoardLearnDemo.like)),
  ),
  LearnLesson(
    id: 'board-pinch',
    area: LearnArea.board,
    gesture: LearnGesture.pinch,
    title: 'Pinch the board to resize it',
    summary:
        'Make the board bigger to see the position, or smaller to make room '
        'for the moves and the engine.',
    scene: const LearnScene(title: 'Board', lines: ['Two fingers, apart']),
    where: 'Any game · the board',
    steps: const [
      LearnStep(
        'Pinch on the board.',
        'Fingers apart makes it bigger, together makes it smaller.',
      ),
      LearnStep(
        'The size holds',
        'while you swipe through the round’s other games.',
      ),
    ],
    showMe: (context, ref) =>
        learnOpenBoard(context, const BoardLearnRequest(BoardLearnDemo.pinch)),
  ),
  LearnLesson(
    id: 'board-hold-arrows',
    area: LearnArea.board,
    gesture: LearnGesture.longPress,
    title: 'Hold the arrows to jump to the start or end',
    summary:
        'Press and hold back or forward under the board to jump straight to '
        'the first position or the last move.',
    scene: const LearnScene(
      title: 'Under the board',
      lines: ['Hold  ›'],
      nextTitle: 'Last move',
      nextLines: ['The game’s final position'],
    ),
    where: 'Any game · the arrows under the board',
    steps: const [
      LearnStep('Hold the forward arrow', 'to jump to the last move.'),
      LearnStep('Hold the back arrow', 'to go back to the first position.'),
      LearnStep('Tap an arrow', 'to step one move at a time.'),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.hint,
        hint: 'Hold the back or forward arrow under the board.',
      ),
    ),
  ),
  LearnLesson(
    id: 'board-hold-engine',
    area: LearnArea.board,
    gesture: LearnGesture.longPress,
    title: 'Hold the engine button for its settings',
    summary:
        'A tap shows or hides the engine. Hold it to choose the engine, how '
        'many lines it shows, its arrows and its thinking time.',
    scene: const LearnScene(
      title: 'Engine',
      lines: ['Hold the engine button'],
      nextTitle: 'Engine Experience',
      nextLines: ['Engine: SF · Toby', 'Number of Lines', 'Show Arrows'],
    ),
    where: 'Any game · the engine button under the board',
    steps: const [
      LearnStep('Tap the engine button', 'to show or hide its lines.'),
      LearnStep('Hold it', 'for its settings, without leaving the game.'),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.hint,
        hint: 'Hold the engine button, at the left under the board.',
      ),
    ),
  ),
  LearnLesson(
    id: 'board-hold-move',
    area: LearnArea.board,
    gesture: LearnGesture.longPress,
    title: 'Hold a move to comment or annotate',
    summary:
        'Hold any move in the notation to comment on it, mark it !? or ±, '
        'promote a side line or delete from there.',
    scene: const LearnScene(
      title: 'Moves',
      lines: ['14. Nxe5', '14... Qd4'],
      nextTitle: 'Move',
      nextLines: ['Comment', 'Annotate (!? ± ∞ =)', 'Delete'],
    ),
    where: 'Any game · a move in the notation',
    steps: const [
      LearnStep('Hold a move.', 'Its options rise from the bottom.'),
      LearnStep(
        'Play your own move on the board',
        'to start a side line; hold it later to promote it.',
      ),
      LearnStep('Double-tap a comment', 'to edit it.'),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.hint,
        hint: 'Hold any move in the notation.',
      ),
    ),
  ),
  LearnLesson(
    id: 'board-engine-lines',
    area: LearnArea.board,
    gesture: LearnGesture.tap,
    title: 'Tap into an engine line',
    summary:
        'Tap a move inside a Stockfish line to step through it on the board. '
        'Hold a move there for the line’s options, among them Insert entire '
        'line.',
    scene: const LearnScene(
      title: 'Stockfish',
      lines: ['+0.8  23. Rd1 Qe7 24. Bf4'],
      nextTitle: 'Engine line options',
      nextLines: ['Insert entire line', 'Show Threats', 'Add null move after'],
    ),
    where: 'Any game · the engine lines',
    steps: const [
      LearnStep(
        'Tap a move in a Stockfish line',
        'to see the position it leads to, without playing it. A tap on a '
            'Toby move plays it.',
      ),
      LearnStep('Tap the line’s card', 'to play its first move.'),
      LearnStep(
        'Hold a move in a line,',
        'then tap Insert entire line to add it to your analysis.',
      ),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.hint,
        hint: 'Turn the engine on, then tap a move inside one of its lines.',
      ),
    ),
  ),

  // --------------------------------------------------------- finding games
  LearnLesson(
    id: 'games-hold-card',
    area: LearnArea.games,
    gesture: LearnGesture.longPress,
    title: 'Hold any card for its menu',
    summary:
        'Events, games, players and collections all have one. Hold a card '
        'to share it, add it to My Space or turn on No Spoilers.',
    scene: const LearnScene(
      title: 'Events',
      lines: ['Live · Round 5', 'Starts tomorrow'],
      nextTitle: 'Event',
      nextLines: ['Turn on No Spoilers', 'Share', 'Add to My Space'],
    ),
    where: 'Events, Today, Library and everywhere cards are',
    steps: const [
      LearnStep('Hold a card.', 'It lifts, and its menu opens beside it.'),
      LearnStep('Tap outside', 'to put it back.'),
    ],
    showMe: (context, ref) => learnOpenHome(
      context,
      BottomNavBarItem.tournaments,
      hint: 'Hold any event card for its menu.',
    ),
  ),
  LearnLesson(
    id: 'games-standings',
    area: LearnArea.games,
    gesture: LearnGesture.tap,
    title: 'Tap a standings row for the scorecard',
    summary:
        'Every row in an event’s standings opens its scorecard: each game or '
        'match, its result and, for a player, their rating change.',
    scene: const LearnScene(
      title: 'Standings',
      lines: ['1   6½ / 9', '2   6 / 9', '3   5½ / 9'],
      nextTitle: 'Scorecard',
      nextLines: ['Round 1 · Win', 'Round 2 · Draw'],
    ),
    where: 'Any event · Standings',
    steps: const [
      LearnStep('Tap a row.', 'Its scorecard opens.'),
      LearnStep(
        'Swipe the scorecard sideways',
        'to go through the other players.',
      ),
      LearnStep(
        'Hold a round in the round picker',
        'to add that round to My Space.',
      ),
    ],
    showMe: (context, ref) =>
        learnOpenStandings(context, hint: 'Tap any row for its scorecard.'),
  ),
  LearnLesson(
    id: 'games-feed',
    area: LearnArea.games,
    gesture: LearnGesture.swipeUp,
    title: 'Feed boards play themselves',
    summary:
        'Swipe up through games as they replay. Double-tap one to like it, '
        'hold its right side to speed it up, hold the board for more.',
    scene: const LearnScene(
      title: 'Feed',
      lines: ['Replaying · move 18'],
      nextTitle: 'Next game',
      nextLines: ['Replaying · move 4'],
    ),
    where: 'Feed, at the bottom',
    steps: const [
      LearnStep('Swipe up', 'for the next game.'),
      LearnStep('Hold the right third of the board', 'to play it at 2×.'),
      LearnStep('Drag the line under the board', 'to scrub through it.'),
      LearnStep(
        'Hold the board',
        'to open the game, share it or add it to My Space.',
      ),
    ],
    showMe: (context, ref) => learnOpenHome(
      context,
      BottomNavBarItem.feed,
      hint: 'Hold the right side of a board to speed it up.',
    ),
  ),
  LearnLesson(
    id: 'games-stories',
    area: LearnArea.games,
    gesture: LearnGesture.swipeUp,
    title: 'Swipe up on a story to open its game',
    summary:
        'The story row on Today steps through a collection’s best moments. '
        'Swipe up on one to open that game at that move.',
    scene: const LearnScene(
      title: 'Story',
      lines: ['The moment', 'Move 27'],
      nextTitle: 'The game',
      nextLines: ['Opened at move 27'],
    ),
    where: 'Home · Today · the story row',
    steps: const [
      LearnStep(
        'Tap the right side',
        'for the next story, the left to go back.',
      ),
      LearnStep('Hold', 'to pause.'),
      LearnStep('Swipe sideways', 'for the next collection.'),
      LearnStep('Drag down', 'to close.'),
    ],
    showMe: (context, ref) =>
        learnOpenStories(context, hint: 'Swipe up to open this game.'),
  ),
  LearnLesson(
    id: 'games-news',
    area: LearnArea.games,
    gesture: LearnGesture.swipe,
    title: 'Swipe between news stories',
    summary:
        'In the News reader, swipe sideways for the next story, or keep '
        'pulling past the end of one to turn to the next.',
    scene: const LearnScene(
      title: 'News',
      lines: ['Today’s story'],
      nextTitle: 'News',
      nextLines: ['The next story'],
    ),
    where: 'Home · Discovery · News',
    steps: const [
      LearnStep('Swipe sideways', 'for the next or previous story.'),
      LearnStep('Pull past the end', 'of a story to turn to the next.'),
    ],
    showMe: (context, ref) =>
        learnOpenNews(context, hint: 'Swipe sideways for the next story.'),
  ),
  LearnLesson(
    id: 'games-board-explorer',
    area: LearnArea.games,
    gesture: LearnGesture.path,
    title: 'Explore an opening on its own board',
    summary:
        'Profile has a board of its own: play a line and see how often each '
        'move was played and how it scored. The first 10 moves are free; '
        'deeper lines are Premium.',
    scene: const LearnScene(
      title: 'Profile',
      lines: ['Board', 'Your line, move by move'],
    ),
    where: 'Profile · Board',
    steps: const [
      LearnStep(
        'Play moves on the board',
        'and the statistics follow, up to move 10 without Premium.',
      ),
      LearnStep('Drag up or down on the board', 'to flip it.'),
      LearnStep('Hold the arrows', 'to step through your line.'),
    ],
    showMe: (context, ref) => learnOpenLink(
      context,
      '/app/explorer',
      hint: 'Drag up or down on the board to flip it.',
    ),
  ),

  // ----------------------------------------------------------- your things
  LearnLesson(
    id: 'space-edit',
    area: LearnArea.space,
    gesture: LearnGesture.longPress,
    title: 'Arrange My Space',
    summary:
        'Put what you follow in the order you want. Hold a card to move it, '
        'tap the cards you saved to select them, and remove what you no '
        'longer need.',
    scene: const LearnScene(
      title: 'My Space',
      lines: ['Prep', 'Library', 'Likes'],
      nextTitle: 'Edit',
      nextLines: ['Hold to Reorder', 'Tap to Select'],
    ),
    where: 'Home · My Space · + · Edit',
    steps: const [
      LearnStep(
        'Tap +, then Edit.',
        'Hold any card until it lifts, then drag it.',
      ),
      LearnStep(
        'Tap the cards you saved to select them,',
        'then tap the check: they leave My Space, and Undo puts them back.',
      ),
      LearnStep(
        'Removing a card',
        'takes it off My Space only; the thing itself stays where it was. '
            'Prep, Library and Likes always stay.',
      ),
    ],
    showMe: (context, ref) => learnOpenSpaceEdit(context),
  ),
  LearnLesson(
    id: 'space-swipe-cards',
    area: LearnArea.space,
    gesture: LearnGesture.swipe,
    title: 'Swipe a liked game away',
    summary:
        'In Likes, swipe a game left to remove it. In the Miniatures list, '
        'the same swipe lets you add a game to a folder.',
    scene: const LearnScene(
      title: 'Likes',
      lines: ['A liked game', 'Another one'],
      nextTitle: 'Removed',
      nextLines: ['Gone from Likes'],
    ),
    where: 'Home · My Space · Likes',
    steps: const [
      LearnStep('Swipe a game card left', 'to remove it from Likes.'),
      LearnStep(
        'In the Miniatures list,',
        'swipe a game left to add it to a folder.',
      ),
    ],
    showMe: (context, ref) => learnOpenLink(
      context,
      '/app/my-likes',
      hint: 'Swipe a game left to remove it.',
    ),
  ),
  LearnLesson(
    id: 'space-prep-star',
    area: LearnArea.space,
    gesture: LearnGesture.tap,
    title: 'Star a prep profile for its new games',
    summary:
        'Star a player in Prep and choose Notify me: you hear when they play '
        'new games on Lichess or Chess.com, so your preparation is never out '
        'of date.',
    scene: const LearnScene(
      title: 'Prep',
      lines: ['Your next opponent  ☆'],
      nextTitle: 'Starred',
      nextLines: ['You’ll hear about new games'],
    ),
    where: 'Home · My Space · Prep',
    steps: const [
      LearnStep(
        'Tap a profile’s star.',
        'You choose: notify me, or just star.',
      ),
      LearnStep('Tap it again', 'to stop.'),
    ],
    showMe: (context, ref) => learnOpenLink(
      context,
      '/app/my-prep',
      hint: 'Tap the star on a profile.',
    ),
  ),

  // ------------------------------------------------------------ everywhere
  LearnLesson(
    id: 'everywhere-retap',
    area: LearnArea.everywhere,
    gesture: LearnGesture.tap,
    title: 'Tap your tab again to go to the top',
    summary:
        'Deep in a long list? Tap its tab at the bottom again and the page '
        'goes back to the top. On Feed, to the first post; on Home, back to '
        'Today.',
    scene: const LearnScene(
      title: 'Far down the list',
      lines: ['Round 7', 'Round 6', 'Home  ·  Events  ·  Feed'],
      target: 2,
      nextTitle: 'Back at the top',
      nextLines: ['Round 9'],
    ),
    where: 'The tabs at the bottom',
    steps: const [
      LearnStep('Tap the tab you are on.', 'The page goes back to the top.'),
    ],
    showMe: (context, ref) => learnOpenHome(
      context,
      BottomNavBarItem.forYou,
      homeTab: ForYouTab.today,
      hint: 'Scroll down, then tap Home again.',
    ),
  ),
  LearnLesson(
    id: 'everywhere-start-screen',
    area: LearnArea.everywhere,
    gesture: LearnGesture.longPress,
    title: 'Hold a tab to start the app there',
    summary:
        'Open ChessEver where you always go first. Hold a tab at the bottom '
        'to make it your start screen. A Premium feature.',
    scene: const LearnScene(
      title: 'Tabs',
      lines: ['Home  ·  Events  ·  Feed'],
      nextTitle: 'Start screen',
      nextLines: ['Open the app on Events'],
    ),
    where: 'The tabs at the bottom · Settings · Customization',
    steps: const [
      LearnStep('Hold a tab.', 'It becomes the screen the app opens on.'),
      LearnStep('Change it back', 'in Settings, under Customization.'),
    ],
    showMe: (context, ref) => learnOpenHome(
      context,
      BottomNavBarItem.forYou,
      hint: 'Hold a tab at the bottom to start the app there.',
    ),
  ),
  LearnLesson(
    id: 'everywhere-screenshot',
    area: LearnArea.everywhere,
    gesture: LearnGesture.tap,
    title: 'Screenshot a game to share it',
    summary:
        'Take a screenshot of a game, an event’s standings, a scorecard or a '
        'profile and ChessEver offers a clean card to share instead. On '
        'iPhone, and on Android 14 or later.',
    scene: const LearnScene(
      title: 'After a screenshot',
      lines: ['Share card for this game'],
      nextTitle: 'Share card',
      nextLines: ['Share Image', 'Share GIF', 'Copy link'],
    ),
    where: 'Games, event standings, scorecards and profiles',
    steps: const [
      LearnStep('Take a screenshot', 'the way you always do.'),
      LearnStep(
        'The share card opens by itself.',
        'Share it as an image or a GIF, or copy its link. Close keeps just '
            'your screenshot.',
      ),
    ],
    showMe: (context, ref) => learnOpenBoard(
      context,
      const BoardLearnRequest(
        BoardLearnDemo.hint,
        hint: 'Take a screenshot of this game.',
      ),
    ),
  ),
];
