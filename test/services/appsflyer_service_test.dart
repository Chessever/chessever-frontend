import 'dart:async';

import 'package:chessever2/services/appsflyer_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppsFlyer install conversion links', () {
    const link = 'https://chessever.com/events/cup/games?tour=TOUR&round=ROUND';

    test('cached or unmarked install data cannot replay a previous tap', () {
      for (final flag in [false, 'false', null]) {
        handleAppsFlyerInstallConversion(
          {
            'status': 'success',
            'payload': {'is_first_launch': ?flag, 'link': link},
          },
          cacheAttribution: (_) async => fail('unexpected attribution write'),
          openLink: (_) => fail('unexpected navigation'),
        );
      }
    });

    test('a slow attribution write cannot overwrite a newer tap', () async {
      for (final flag in [true, 'true']) {
        final payload = {'is_first_launch': flag, 'link': link};
        final cache = Completer<void>();
        final opened = <String>[];
        final cached = <Map>[];
        handleAppsFlyerInstallConversion(
          flag == true ? {'payload': payload} : payload,
          cacheAttribution: (data) {
            cached.add(data);
            return cache.future;
          },
          openLink: opened.add,
        );
        expect(cached, [payload]);
        expect(opened, [link]);
        opened.add('/app/feed');
        cache.complete();
        await cache.future;
        expect(opened, [link, '/app/feed']);
      }
    });
  });

  group('AppsFlyer attribution helpers', () {
    test('only treats non-organic payloads as affiliate-eligible', () {
      expect(
        appsFlyerIsNonOrganic({
          'af_status': 'Non-organic',
          'af_sub1': 'partner',
        }),
        isTrue,
      );
      expect(
        appsFlyerIsNonOrganic({'af_status': 'Organic', 'af_sub1': 'partner'}),
        isFalse,
      );
      expect(appsFlyerIsNonOrganic({'af_sub1': 'partner'}), isFalse);
    });

    test('extracts affiliate code from supported OneLink fields', () {
      expect(appsFlyerAffiliateCode({'af_sub1': 'gotham'}), 'gotham');
      expect(appsFlyerAffiliateCode({'deep_link_sub1': 'hikaru'}), 'hikaru');
      expect(appsFlyerAffiliateCode({'af_sub1': '  '}), isNull);
    });

    test('utm_source cannot turn an organic install into an affiliate', () {
      final organic = {'utm_source': 'partner', 'af_status': 'Organic'};
      expect(appsFlyerAffiliateCode(organic), 'partner');
      expect(appsFlyerIsNonOrganic(organic), isFalse);
      expect(appsFlyerIsNonOrganic({'utm_source': 'partner'}), isFalse);
    });

    test('the first utm_source partner survives later canonical referrals', () {
      final first = {
        'af_status': 'Non-organic',
        'utm_source': 'original',
        'install_time': '2026-11-09T00:00:00Z',
      };
      expect(
        mergeAppsFlyerInstallAttribution(first, {
          'af_status': 'Non-organic',
          'af_sub1': 'other',
          'install_time': '2026-11-10T00:00:00Z',
        }),
        first,
      );
    });

    group('new signup eligibility matches the website', () {
      final click = DateTime.utc(2026, 11, 9, 12);
      final now = click.add(const Duration(hours: 1));
      DateTime? eligible({
        DateTime? signup,
        Map? payload,
        DateTime? checkedAt,
      }) => appsFlyerSignupAttributionTime(
        payload: payload ?? {'install_time': click.toIso8601String()},
        accountCreatedAt: (signup ?? click.add(const Duration(minutes: 10)))
            .toIso8601String(),
        now: checkedAt ?? now,
      );

      test('a new account after the referral qualifies', () {
        expect(eligible(), click);
      });

      test('login to an account predating the referral cannot qualify', () {
        expect(
          eligible(signup: click.subtract(const Duration(days: 1))),
          isNull,
        );
      });

      test('missing or malformed dates fail closed', () {
        expect(eligible(payload: {}), isNull);
        expect(eligible(payload: {'install_time': 'not-a-date'}), isNull);
        expect(
          appsFlyerSignupAttributionTime(
            payload: {'install_time': click.toIso8601String()},
            accountCreatedAt: 'not-a-date',
            now: now,
          ),
          isNull,
        );
      });
    });
  });
}
