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
