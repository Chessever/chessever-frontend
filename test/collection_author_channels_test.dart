import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthorChannel (Trello #1457)', () {
    test('reads only https links on each channel\'s own site', () {
      final links = AuthorChannel.parseLinks({
        'website': 'https://anna.example/about',
        'youtube': 'https://www.youtube.com/@AnnaChess',
        'twitch': 'https://youtube.com/not-twitch',
        'x': 'http://x.com/insecure',
        'lichess': 'https://lichess.org/@/anna',
        'facebook': 'https://facebook.com/anna',
        'chesscom': 42,
      });
      // In display order, whatever order the server sent.
      expect(links.keys, [
        AuthorChannel.youtube,
        AuthorChannel.lichess,
        AuthorChannel.website,
      ]);
      expect(
        links[AuthorChannel.youtube].toString(),
        'https://www.youtube.com/@AnnaChess',
      );
      expect(AuthorChannel.parseLinks(null), isEmpty);
      expect(AuthorChannel.parseLinks(['https://youtube.com']), isEmpty);
    });

    test('a catalog author carries its links', () {
      final author = CollectionAuthor.fromJson({
        'id': 'credit:0123456789abcdef0123456789abcdef',
        'name': 'Anna',
        'links': {'tiktok': 'https://www.tiktok.com/@anna'},
      });
      expect(author.links.keys, [AuthorChannel.tiktok]);
      expect(
        CollectionAuthor.fromJson({'id': 'x', 'name': 'Old server'}).links,
        isEmpty,
      );
    });

    test('lookalike hosts and credentials are refused', () {
      expect(
        AuthorChannel.youtube.linkFrom('https://evilyoutube.com/x'),
        isNull,
      );
      expect(AuthorChannel.twitch.linkFrom('https://u:p@twitch.tv/x'), isNull);
      expect(AuthorChannel.website.linkFrom('javascript:alert(1)'), isNull);
      expect(
        AuthorChannel.chesscom.linkFrom('https://m.chess.com/member/a'),
        isNotNull,
      );
    });
  });

  group('the editor\'s channel lines', () {
    test('recognise each site and add https to a bare address', () {
      final parsed = parseAuthorChannelLines(
        'lichess.org/@/anna\n\n  https://twitter.com/anna  \nanna.example\n',
      );
      expect(parsed.error, isNull);
      expect(parsed.links.keys, [
        AuthorChannel.x,
        AuthorChannel.lichess,
        AuthorChannel.website,
      ]);
      expect(
        parsed.links[AuthorChannel.lichess].toString(),
        'https://lichess.org/@/anna',
      );
      expect(
        authorChannelLines(parsed.links),
        'https://twitter.com/anna\nhttps://lichess.org/@/anna\nhttps://anna.example',
      );
    });

    test('refuse a second link to one site and a non-link', () {
      expect(
        parseAuthorChannelLines('youtube.com/@a\nyoutu.be/b').error,
        'Add one YouTube link only',
      );
      expect(
        parseAuthorChannelLines('a.example\nb.example').error,
        'Add one website only',
      );
      expect(parseAuthorChannelLines('just words').error, isNotNull);
      expect(parseAuthorChannelLines('  \n ').links, isEmpty);
    });

    test('are sent only to a server that serves them', () {
      final legacy = LibraryBookMetadata.fromJson({'title': 'Book'});
      expect(legacy.authorLinks, isNull);
      expect(legacy.toJson().containsKey('authorLinks'), isFalse);

      final current = LibraryBookMetadata.fromJson({
        'title': 'Book',
        'authorLinks': {'youtube': 'https://youtube.com/@anna'},
      });
      expect(current.toJson()['authorLinks'], {
        'youtube': 'https://youtube.com/@anna',
      });
      // A cleared set travels as {}, which the server reads as "clear".
      final cleared = LibraryBookMetadata(title: 'Book', authorLinks: const {});
      expect(cleared.toJson()['authorLinks'], <String, String>{});
    });
  });

  test('every collection is Premium unless the server says free', () {
    expect(
      CollectionAccess.parse(null, CollectionKind.event),
      CollectionAccess.premium,
    );
    expect(
      CollectionAccess.parse('unknown', CollectionKind.analysis),
      CollectionAccess.premium,
    );
    expect(
      CollectionAccess.parse('free', CollectionKind.book),
      CollectionAccess.free,
    );
    expect(
      const Collection(
        id: 'e',
        slug: 'e',
        kind: CollectionKind.event,
        title: 'Event',
      ).access,
      CollectionAccess.premium,
    );
  });

  test('an author star is never read as a tournament star', () {
    const id = 'collection_author:credit:0123456789abcdef0123456789abcdef';
    expect(isNonEventFavoriteId(id), isTrue);
    expect(favoriteEventIdCandidates(id, eventName: 'Anna'), {id});
    expect(
      favoriteEventMatchesId(
        storedEventId: id,
        candidateId: 'cal_event_anna',
        eventName: 'Anna',
      ),
      isFalse,
    );
  });
}
