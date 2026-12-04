import 'dart:async';

import 'package:chessever2/services/in_app_messaging/announcement_strip.dart';
import 'package:chessever2/services/in_app_messaging/message.dart';
import 'package:chessever2/services/in_app_messaging/modal.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

InAppMessage event(String id) => InAppMessage.fromJson({
  'id': id,
  'publication': 'publication-$id',
  'kind': 'event',
  'frequency': 'publication',
  'startsAt': '2026-12-03T14:00:00Z',
  'endsAt': '2026-12-03T19:00:00Z',
  'content': {
    'trigger': {
      'name': 'Player Favorite Toggled',
      'properties': [
        {'key': 'is_favorited', 'value': true},
        {'key': 'total', 'value': 2},
        {'key': 'optional', 'value': null},
      ],
    },
  },
});

void main() {
  test('schedule includes its start and excludes its end', () {
    final message = event('one');
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 13, 59)), isFalse);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 14)), isTrue);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 19)), isFalse);
  });

  test(
    'requires exact event and typed properties, and observes priority order',
    () {
      final first = event('first');
      final next = event('next');
      const name = 'Player Favorite Toggled';
      final now = DateTime.utc(2026, 12, 3, 15);
      final properties = {'is_favorited': true, 'total': 2, 'optional': null};
      expect(first.matches(name, {...properties, 'total': '2'}), isFalse);
      expect(first.matches(name, {'is_favorited': true, 'total': 2}), isFalse);
      expect(first.matches(name.toLowerCase(), properties), isFalse);
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message.matches(name, properties),
        ),
        same(first),
      );
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message != first && message.matches(name, properties),
        ),
        same(next),
      );
    },
  );

  testWidgets(
    'tracks pushed screens and suppresses modals while a sheet is open',
    (tester) async {
      final observer = InAppMessageRoutes();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [observer],
          home: const Scaffold(),
        ),
      );
      expect(observer.ordinaryPage, isFalse);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) {
            observer.identify(context, 'inbox');
            return const Scaffold();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(observer.ordinaryPage, isTrue);
      expect(observer.isPageCurrent, isTrue);
      expect(observer.screen, 'inbox');
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(title: Text('Existing dialog')),
      );
      await tester.pumpAndSettle();
      expect(observer.screen, 'inbox');
      expect(observer.isPageCurrent, isFalse);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(observer.isPageCurrent, isTrue);
    },
  );

  testWidgets(
    'shows the default close control and dismisses on an outside tap',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final message = modalMessage({});
      unawaited(presentModal(navigator, message));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close message'), findsOneWidget);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'hides close, keeps the configured size, and opens a destination from HTML',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final message = modalMessage({
        'showCloseButton': false,
        'width': 280,
        'height': 300,
      });
      final result = presentModal(navigator, message);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close message'), findsNothing);
      final modalSurface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(modalSurface), const Size(280, 300));
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Old separate action'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Open Feed'));
      await tester.pumpAndSettle();
      expect(await result, Uri.parse('https://chessever.com/app/feed'));
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'supports an HTML close button when the corner control is hidden',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final result = presentModal(
        navigator,
        modalMessage({'showCloseButton': false}),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'a strip without a link renders plain text and can be dismissed',
    (tester) async {
      Uri? opened;
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppAnnouncementStrip(
              message: stripMessage(''),
              open: (uri) => opened = uri,
              dismiss: () => dismissed = true,
            ),
          ),
        ),
      );
      final announcement = find.text('Tournament starts today');
      expect(announcement, findsOneWidget);
      expect(
        find.ancestor(of: announcement, matching: find.byType(InkWell)),
        findsNothing,
      );
      expect(
        tester.widget<Text>(announcement).style?.decoration,
        isNot(TextDecoration.underline),
      );
      await tester.tap(announcement);
      expect(opened, isNull);
      await tester.tap(find.byIcon(Icons.close));
      expect(dismissed, isTrue);
    },
  );

  testWidgets('a linked announcement still opens its configured destination', (
    tester,
  ) async {
    final destination = Uri.parse('https://chessever.com/app/feed');
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InAppAnnouncementStrip(
            message: stripMessage(destination.toString()),
            open: (uri) => opened = uri,
            dismiss: () {},
          ),
        ),
      ),
    );
    final button = find.widgetWithText(InkWell, 'Tournament starts today');
    expect(button, findsOneWidget);
    await tester.tap(button);
    expect(opened, destination);
  });

  testWidgets(
    'a custom modal background uses contrasting content and close icon colors',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final pending = presentModal(
        navigator,
        modalMessage({
          'backgroundColor': '#123456',
          'markup': [
            {
              'tag': 'h2',
              'children': ['Promotion'],
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.backgroundColor, const Color(0xff123456));
      expect(dialog.surfaceTintColor, Colors.transparent);
      final title = tester.widget<RichText>(
        find.text('Promotion', findRichText: true),
      );
      final colors = <Color?>[];
      title.text.visitChildren((span) {
        if (span is TextSpan && span.text == 'Promotion') {
          colors.add(span.style?.color);
        }
        return true;
      });
      expect(colors, [Colors.white]);
      final close = find.widgetWithIcon(IconButton, Icons.close);
      expect(tester.widget<IconButton>(close).color, Colors.white);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(await pending, isNull);
    },
  );

  testWidgets(
    'overflowing strip text follows its direction and stops when it fits',
    (tester) async {
      const text = 'Tournament coverage starts in twenty minutes';
      Widget preview(
        double width, {
        bool reduceMotion = false,
        MessageJson options = const {},
      }) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            child: InAppAnnouncementStrip(
              message: stripMessage('', text: text, options: options),
              open: (_) {},
              dismiss: () {},
              reduceMotion: reduceMotion,
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        preview(
          220,
          options: {'showCloseButton': false, 'height': 19.5, 'textSize': 10.5},
        ),
      );
      await tester.pump();
      final copies = find.text(text);
      expect(copies, findsOneWidget);
      final strip = find.byType(InAppAnnouncementStrip);
      expect(tester.getSize(strip), const Size(220, 19.5));
      expect(tester.widget<Text>(copies).style?.fontSize, 10.5);
      expect(
        tester.getTopRight(copies).dx,
        closeTo(tester.getTopLeft(strip).dx, 1),
      );
      final left = tester.getTopLeft(copies).dx;
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(copies).dx, greaterThan(left));
      final ticker = find.descendant(
        of: strip,
        matching: find.byType(AnimatedBuilder),
      );
      final motion =
          tester.widget<AnimatedBuilder>(ticker).listenable
              as AnimationController;
      motion.value = 1;
      await tester.pump();
      expect(
        tester.getTopLeft(copies).dx,
        closeTo(tester.getTopRight(strip).dx, 1),
      );
      await tester.pumpWidget(
        preview(
          220,
          options: {
            'showCloseButton': false,
            'scrollDirection': 'right-to-left',
          },
        ),
      );
      await tester.pump();
      expect(
        tester.getTopLeft(copies).dx,
        closeTo(tester.getTopRight(strip).dx, 1),
      );
      final right = tester.getTopLeft(copies).dx;
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(copies).dx, lessThan(right));
      final reverseMotion =
          tester.widget<AnimatedBuilder>(ticker).listenable
              as AnimationController;
      reverseMotion.value = 1;
      await tester.pump();
      expect(
        tester.getTopRight(copies).dx,
        closeTo(tester.getTopLeft(strip).dx, 1),
      );
      await tester.pumpWidget(preview(800));
      expect(copies, findsOneWidget);
      final stationary = tester.getTopLeft(copies).dx;
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(copies).dx, stationary);
      await tester.pumpWidget(preview(220, reduceMotion: true));
      expect(copies, findsOneWidget);
      expect(tester.getSize(copies).height, greaterThan(20));
      await tester.pumpWidget(
        preview(
          220,
          options: {'textMode': 'multiline', 'showCloseButton': false},
        ),
      );
      expect(copies, findsOneWidget);
      expect(tester.getSize(copies).height, greaterThan(20));
      expect(find.byIcon(Icons.close), findsNothing);
    },
  );

  testWidgets(
    'transparent modals keep the content visible without a colored surface',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final pending = presentModal(
        navigator,
        modalMessage({
          'backgroundColor': '#123456',
          'transparentBackground': true,
        }),
      );
      await tester.pumpAndSettle();
      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.backgroundColor, Colors.transparent);
      expect(dialog.elevation, 0);
      final close = find.widgetWithIcon(IconButton, Icons.close);
      expect(tester.widget<IconButton>(close).color, Colors.white);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(await pending, isNull);
    },
  );

  testWidgets('transparent strips display the selected text color', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InAppAnnouncementStrip(
            message: stripMessage(
              '',
              options: {'transparentBackground': true, 'textColor': '#aabbcc'},
            ),
            open: (_) {},
            dismiss: () {},
          ),
        ),
      ),
    );
    final material = find.descendant(
      of: find.byType(InAppAnnouncementStrip),
      matching: find.byType(Material),
    );
    expect(tester.widget<Material>(material).color, Colors.transparent);
    final label = tester.widget<Text>(find.text('Tournament starts today'));
    expect(label.style?.color, const Color(0xffaabbcc));
  });
}

InAppMessage modalMessage(MessageJson options) => InAppMessage.fromJson({
  'id': 'modal',
  'publication': 'modal-publication',
  'kind': 'launch',
  'frequency': 'publication',
  'content': {
    'markup': [
      {
        'tag': 'a',
        'button': true,
        'url': 'https://chessever.com/app/feed',
        'children': ['Open Feed'],
      },
      {
        'tag': 'button',
        'children': ['Done'],
      },
    ],
    'buttons': [
      {'label': 'Old separate action', 'action': 'close'},
    ],
    ...options,
  },
});

Future<Uri?> presentModal(
  GlobalKey<NavigatorState> navigator,
  InAppMessage message,
) => navigator.currentState!.push<Uri?>(
  inAppMessageDialogRoute(
    context: navigator.currentContext!,
    message: message,
    onAction: (context, destination) => Navigator.of(context).pop(destination),
  ),
);

InAppMessage stripMessage(
  String url, {
  String text = 'Tournament starts today',
  MessageJson options = const {},
}) => InAppMessage.fromJson({
  'id': 'strip',
  'publication': 'strip-publication',
  'kind': 'strip',
  'frequency': 'publication',
  'content': {
    'text': text,
    'height': 72,
    'color': '#224466',
    'url': url,
    ...options,
  },
});
