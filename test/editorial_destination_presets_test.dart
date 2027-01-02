import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/feed/news/news_content.dart';
import 'package:chessever2/services/app_destination.dart';
import 'package:chessever2/services/discovery_dots/discovery_dot.dart';
import 'package:chessever2/services/onesignal_push_payload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final paths =
      (jsonDecode(
                File(
                  'test/fixtures/editorial-destination-presets.json',
                ).readAsStringSync(),
              )
              as List)
          .cast<String>();
  test(
    'every published preset reaches mobile from editorial links and push',
    () {
      for (final path in paths) {
        printOnFailure(
          'published preset $path reaches mobile from editorial links and push',
        );

        final destination = parseAppDestination(path);
        expect(destination, isNotNull);
        final https = Uri.parse('https://chessever.com$path');
        expect(linkedAppDestination(https.toString())?.uri, destination!.uri);
        expect(newsInAppRoute(https), destination.uri);
        final push = parseOneSignalPush({
          'custom': {'i': 'preset-link', 'u': https.toString()},
        });
        expect(push?.data['url'], https.toString());
        final nudge = parseDiscoveryDots(
          jsonEncode({
            'dots': [
              {
                'id': 'test-preset',
                'rev': 1,
                'target': 'home.nav.feed',
                'messages': [
                  {'body': 'Visit this page', 'action_url': https.toString()},
                ],
              },
            ],
          }),
        ).single;
        expect(
          nudge.tooltipMessages.single.actionUrl.toString(),
          https.toString(),
        );
      }
    },
  );
}
