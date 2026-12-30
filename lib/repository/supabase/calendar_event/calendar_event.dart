class CalendarEvent {
  final String name;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? location;
  final String? timeControl;
  final DateTime createdAt;
  final String? description;
  final String? imageUrl;
  final String? websiteUrl;
  final String? countryCode;
  final String? country;
  final String? city;
  final List<dynamic>? players;
  final String? fideEventId;

  /// True when this event belongs to the curated FIDE Main Events ("major")
  /// calendar and is appropriate to surface in the Upcoming filter. The full
  /// calendar feed keeps every event; only Upcoming restricts to these.
  final bool isMajorUpcoming;

  /// True on the row the FIDE major-events scrape wrote. The web calendar
  /// counts an event as major when this or [isMajorUpcoming] is set on any
  /// row sharing its [fideEventId]. Reads false where the column is absent.
  final bool isMajorEvent;

  CalendarEvent({
    required this.name,
    this.startDate,
    this.endDate,
    this.location,
    this.timeControl,
    required this.createdAt,
    this.description,
    this.imageUrl,
    this.websiteUrl,
    this.countryCode,
    this.country,
    this.city,
    this.players,
    this.fideEventId,
    this.isMajorUpcoming = false,
    this.isMajorEvent = false,
  });

  factory CalendarEvent.fromJson(Map<String, dynamic> json) => CalendarEvent(
    name: json['name'] as String,
    startDate:
        json['start_date'] == null
            ? null
            : DateTime.parse(json['start_date'] as String),
    endDate:
        json['end_date'] == null
            ? null
            : DateTime.parse(json['end_date'] as String),
    location: json['location'] as String?,
    timeControl: json['time_control'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    description: json['description'] as String?,
    imageUrl: json['image_url'] as String?,
    websiteUrl: json['website_url'] as String?,
    countryCode: json['country_code'] as String?,
    country: json['country'] as String?,
    city: json['city'] as String?,
    players: json['players'] as List<dynamic>?,
    fideEventId: json['fide_event_id'] as String?,
    isMajorUpcoming: json['is_major_upcoming_event'] as bool? ?? false,
    isMajorEvent: json['is_major_event'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'start_date': startDate?.toIso8601String(),
    'end_date': endDate?.toIso8601String(),
    'location': location,
    'time_control': timeControl,
    'created_at': createdAt.toIso8601String(),
    'description': description,
    'image_url': imageUrl,
    'website_url': websiteUrl,
    'country_code': countryCode,
    if (country != null) 'country': country,
    if (city != null) 'city': city,
    'players': players,
    'fide_event_id': fideEventId,
    'is_major_upcoming_event': isMajorUpcoming,
    'is_major_event': isMajorEvent,
  };

  @override
  String toString() =>
      'CalendarEvent($name, location:$location, timeControl:$timeControl, description:$description)';
}
