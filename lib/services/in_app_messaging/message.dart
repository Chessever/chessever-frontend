import 'dart:collection';

typedef MessageJson = Map<String, dynamic>;

enum InAppMessageKind { launch, event, strip }

enum InAppMessageFrequency { publication, session, every }

class InAppMessage {
  InAppMessage.fromJson(MessageJson json)
    : id = json['id'] as String,
      publication = json['publication'] as String,
      kind = InAppMessageKind.values.byName(json['kind'] as String),
      frequency = InAppMessageFrequency.values.byName(
        json['frequency'] as String,
      ),
      startsAt = DateTime.tryParse(json['startsAt'] as String? ?? ''),
      endsAt = DateTime.tryParse(json['endsAt'] as String? ?? ''),
      deviceLocal = json['deviceLocal'] == true,
      content = UnmodifiableMapView(json['content'] as MessageJson);

  final String id;
  final String publication;
  final InAppMessageKind kind;
  final InAppMessageFrequency frequency;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool deviceLocal;
  final MessageJson content;

  bool get showCloseButton => content['showCloseButton'] != false;

  /// The full-screen picture of a launch message. Builds without it read the
  /// markup beside it and show a text pop-up, so both always travel together.
  late final InAppPicture? picture = kind == InAppMessageKind.launch
      ? InAppPicture.read(content['picture'], content['link'])
      : null;

  /// A picture that comes back once a day until the reader taps it. It is not
  /// a [frequency], because builds without it cannot read a new one.
  bool get untilTapped => content['untilTapped'] == true;
  double? get modalWidth => (content['width'] as num?)?.toDouble();
  double? get modalHeight => (content['height'] as num?)?.toDouble();

  bool activeAt(DateTime now) =>
      !(startsAt?.isAfter(now) ?? false) && (endsAt?.isAfter(now) ?? true);

  bool appearsOn(String? screen) =>
      content['allScreens'] == true ||
      (content['screens'] as List).contains(screen);

  bool matches(String name, Map<String, dynamic> properties) {
    final trigger = content['trigger'] as MessageJson;
    return trigger['name'] == name &&
        (trigger['properties'] as List).cast<MessageJson>().every((filter) {
          final key = filter['key'] as String;
          return properties.containsKey(key) &&
              properties[key] == filter['value'];
        });
  }
}

/// A picture as the admin panel measured it, with the words over it.
class InAppPicture {
  const InAppPicture._({
    required this.url,
    required this.aspectRatio,
    required this.edge,
    required this.link,
    required this.title,
    required this.text,
    required this.button,
    required this.buttonColor,
    required this.showWords,
  });

  final String url;
  final double aspectRatio;

  /// The color at the picture's sides, for screens wider than the picture.
  final int edge;
  final Uri link;
  final String title;
  final String text;
  final String button;
  final int buttonColor;

  /// Off when the picture already says it. The words are then only read out.
  final bool showWords;

  /// Null when anything is missing: the text pop-up shows instead.
  static InAppPicture? read(Object? json, Object? link) {
    if (json is! Map<String, dynamic> || link is! String) return null;
    final url = json['url'];
    final width = json['width'];
    final height = json['height'];
    final destination = Uri.tryParse(link);
    if (url is! String ||
        Uri.tryParse(url)?.scheme != 'https' ||
        width is! num ||
        height is! num ||
        width <= 0 ||
        height <= 0 ||
        destination == null ||
        !destination.hasScheme) {
      return null;
    }
    String words(String key) => switch (json[key]) {
      final String value => value.trim(),
      _ => '',
    };
    return InAppPicture._(
      url: url,
      aspectRatio: width / height,
      edge: _color(json['edge']) ?? 0xff0c0c0e,
      link: destination,
      title: words('title'),
      text: words('text'),
      button: words('button'),
      buttonColor: _color(json['buttonColor']) ?? 0xffffffff,
      showWords: json['showWords'] == true,
    );
  }

  static final _hexColorRegex = RegExp(r'^#[0-9a-fA-F]{6}$');

  static int? _color(Object? hex) {
    if (hex is! String || !_hexColorRegex.hasMatch(hex)) {
      return null;
    }
    return 0xff000000 | int.parse(hex.substring(1), radix: 16);
  }
}

/// The API sends priority order. One qualifying message wins per opportunity.
InAppMessage? selectInAppMessage(
  Iterable<InAppMessage> messages,
  InAppMessageKind kind,
  DateTime now,
  bool Function(InAppMessage message) matches,
) {
  for (final message in messages) {
    if (message.kind == kind && message.activeAt(now) && matches(message)) {
      return message;
    }
  }
  return null;
}
