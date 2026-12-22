import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:chessever2/screens/chessboard/video/video_player.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';

class FakePlayer extends EventVideoPlayer {
  int revision = -1;
  int loads = 0;
  bool disposed = false;
  final GlobalKey viewKey = GlobalKey();
  Widget? fullscreen;
  VoidCallback? onFullscreenHidden;
  @override
  bool get failed => false;
  @override
  Widget? get fullscreenView => fullscreen;
  @override
  void enterFullscreen(Widget view, VoidCallback onHidden) {
    fullscreen = view;
    onFullscreenHidden = onHidden;
    notifyListeners();
  }

  @override
  void exitFullscreen() {
    fullscreen = null;
    onFullscreenHidden = null;
    notifyListeners();
  }

  @override
  void closeFullscreen() => exitFullscreen();
  @override
  void synchronize(EventVideoSession session) {
    if (revision != session.playerRevision) {
      revision = session.playerRevision;
      loads++;
    }
  }

  @override
  Widget buildView() => Container(
    key: viewKey,
    color: Colors.black,
    child: const Center(
      child: Text('Player', style: TextStyle(color: Colors.white)),
    ),
  );
  @override
  void retry() {}
  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

Widget harness(
  EventVideoSession session,
  FakePlayer player, {
  String game = 'g1',
  String tour = 'tour',
  bool sideBySide = false,
  VoidCallback? onVideoInteraction,
  bool completed = false,
  List<EventVideoStream> analysisStreams = const [],
  DateTime? broadcastStackFrom,
}) => MaterialApp(
  home: EventVideoHost(
    gameId: game,
    tourId: tour,
    roundId: 'round',
    completed: completed,
    analysisStreams: analysisStreams,
    broadcastStackFrom: broadcastStackFrom,
    session: session,
    player: player,
    onVideoInteraction: onVideoInteraction,
    child: Scaffold(
      body: Builder(
        builder: (context) {
          final session = EventVideoScope.maybeOf(context)!.session;
          return Column(
            children: [
              Row(
                children: [
                  TextButton(
                    key: const ValueKey('toggle'),
                    onPressed: session.toggle,
                    child: Text(session.visible ? 'Hide' : 'Show'),
                  ),
                ],
              ),
              Expanded(
                child: session.showVideo
                    ? EventVideoGameLayout(
                        sideBySide: sideBySide,
                        board: const SizedBox(
                          height: 250,
                          child: Center(child: Text('Board')),
                        ),
                        engine: const SizedBox(
                          height: 44,
                          child: Text('One engine line'),
                        ),
                        analysis: ListView(
                          children: List.generate(
                            20,
                            (i) => Text('Notation $i'),
                          ),
                        ),
                      )
                    : const Text('Normal engine lines'),
              ),
            ],
          );
        },
      ),
    ),
  ),
);

/// A list long enough that the picker grid has to scroll on a phone.
