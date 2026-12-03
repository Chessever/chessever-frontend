import 'package:chessever2/widgets/federation_flag.dart';
import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:flutter_country_flags/flutter_country_flags.dart' as fcf;
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:jovial_svg/jovial_svg.dart';

void main() {
  Future<void> pumpFlag(WidgetTester tester, String? federation) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FederationFlag(federation: federation, width: 16, height: 12),
        ),
      ),
    );
  }

  testWidgets('renders a real flag when federation resolves', (tester) async {
    await pumpFlag(tester, 'CHN');

    expect(find.byType(fcf.FlutterCountryFlags), findsOneWidget);
  });

  testWidgets('large flags use vector art in a tall slot', (tester) async {
    for (final federation in ['TUR', 'ARG', 'NEP', 'ENG']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: FederationFlag.contained(
              federation: federation,
              width: 96,
              height: 112,
            ),
          ),
        ),
      );
      final art = find.byWidgetPredicate(
        (widget) => widget is ScalableImageWidget,
      );
      expect(tester.getSize(art), const Size(96, 112));
      expect(find.byType(fcf.FlutterCountryFlags), findsNothing);
    }
  });

  testWidgets('renders Kosovo instead of an unknown XX placeholder', (
    tester,
  ) async {
    await pumpFlag(tester, 'KOS');

    expect(find.byType(CountryFlag), findsOneWidget);
    expect(find.byType(fcf.FlutterCountryFlags), findsNothing);
  });

  test('visibility helper distinguishes FIDE from missing federations', () {
    expect(FederationFlag.hasVisibleFlag('FIDE'), isTrue);
    expect(FederationFlag.hasVisibleFlag('FID'), isTrue);
    expect(FederationFlag.hasVisibleFlag('CHN'), isTrue);
    expect(FederationFlag.hasVisibleFlag(''), isFalse);
    expect(FederationFlag.hasVisibleFlag('?'), isFalse);
    expect(FederationFlag.hasVisibleFlag('Unknown'), isFalse);
  });

  testWidgets('renders FIDE flag for explicit FIDE federation', (tester) async {
    await pumpFlag(tester, 'FIDE');

    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(fcf.FlutterCountryFlags), findsNothing);
  });

  testWidgets('historical Soviet federation has its own flag', (tester) async {
    await pumpFlag(tester, 'URS');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Soviet Union'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders no placeholder for missing or sentinel federation', (
    tester,
  ) async {
    await pumpFlag(tester, '');
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(fcf.FlutterCountryFlags), findsNothing);

    await pumpFlag(tester, 'Unknown');
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(fcf.FlutterCountryFlags), findsNothing);
  });
}
