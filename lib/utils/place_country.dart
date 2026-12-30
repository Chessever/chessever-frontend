import 'package:chessever2/utils/country_utils.dart';
import 'package:country_flags/country_flags.dart' show FlagCode;
import 'package:country_picker/country_picker.dart';

/// The ISO alpha-2 code of the country a venue is in, or null when the words
/// do not say. For the flag an event without a picture shows, so a wrong
/// country is worse than none.
///
/// Venues are written by hand: "Yerevan, Armenia", "Budapest, HUN",
/// "Riga (LAT)", "Akron, OH USA", "Haryana", "Wrocław". Read in turn, the
/// last part first: a country or its federation code, then a state or a
/// region, then a city where chess is played. Two letters alone are never a
/// country: "Gorgonzola (MI)" is a province, "Lugano (TI)" a canton.
///
/// The caller rules out online events ([isOnlineEventLocation]).
String? placeCountryCode(String? place) {
  final text = place?.trim() ?? '';
  if (text.isEmpty) return null;
  return _known.putIfAbsent(text, () {
    if (_known.length > 600) _known.clear();
    final code = _read(text);
    return code != null && FlagCode.fromCountryCode(code) != null ? code : null;
  });
}

final Map<String, String?> _known = {};

String? _read(String text) {
  final whole = ' ${_fold(text).replaceAll(_notWord, ' ')} ';
  // Written with China after it, and still under a flag of its own.
  if (whole.contains(' hong kong ')) return 'HK';
  if (whole.contains(' macau ') || whole.contains(' macao ')) return 'MO';

  final parts = [
    for (final part in text.split(_separators))
      if (part.trim().replaceAll(_edges, '') case final p when p.isNotEmpty) p,
  ].reversed.toList();
  for (final part in parts) {
    final code = _country(part);
    if (code != null) return code;
  }
  for (final (index, part) in parts.indexed) {
    final words = _words(part);
    for (final name in _endings(words)) {
      if (_regions[name] case final code?) return code;
    }
    // "Lisle, IL", "Bellevue, WA 98004": only where an address ends.
    if (index == 0 && !text.trimRight().endsWith(')')) {
      final state = RegExp(r'^([A-Z]{2})(?: \d{5})?$').firstMatch(part)?[1];
      if (state != null && _states.contains(state)) return 'US';
    }
  }
  for (final MapEntry(key: city, value: code) in _cities.entries) {
    if (whole.contains(' $city ')) return code;
  }
  return null;
}

final _separators = RegExp(r'[,;|/()·•]| [-–—] ');
final _edges = RegExp(r'^[\s.*"“”]+|[\s.*"“”]+$');
final _notWord = RegExp(r'[^a-z0-9]+');

List<String> _words(String part) =>
    _fold(part).split(_notWord).where((word) => word.isNotEmpty).toList();

/// "new mexico usa" → itself, "mexico usa", "usa": the longest name wins.
Iterable<String> _endings(List<String> words) sync* {
  for (var i = words.length > 4 ? words.length - 4 : 0; i < words.length; i++) {
    yield words.sublist(i).join(' ');
  }
}

String? _country(String part) {
  // A code is written in capitals: "HUN", or "Baltimore, Maryland USA".
  final last = part.split(RegExp(r'\s+')).last;
  if (RegExp(r'^[A-Z]{3}$').hasMatch(last)) {
    final code = CountryUtils.toIso2Code(last);
    if (code.length == 2 && code != 'XX') return code;
  }
  for (final name in _endings(_words(part))) {
    if (_countries[name] case final code?) return code;
  }
  return null;
}

const _plain = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', //
  'ą': 'a', 'ă': 'a', 'ç': 'c', 'ć': 'c', 'č': 'c', 'ď': 'd', 'đ': 'd',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
  'ğ': 'g', 'ģ': 'g', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
  'ı': 'i', 'ķ': 'k', 'ł': 'l', 'ļ': 'l', 'ľ': 'l', 'ñ': 'n', 'ń': 'n',
  'ň': 'n', 'ņ': 'n', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ø': 'o', 'ő': 'o', 'ř': 'r', 'ś': 's', 'š': 's', 'ş': 's', 'ș': 's',
  'ť': 't', 'ţ': 't', 'ț': 't', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ū': 'u', 'ů': 'u', 'ű': 'u', 'ý': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z',
  'ß': 'ss', 'æ': 'ae', 'œ': 'oe', '\u0307': '', '’': '', "'": '',
};

String _fold(String text) =>
    text.toLowerCase().split('').map((c) => _plain[c] ?? c).join();

/// Every country by its English name, and the other names venues use.
final Map<String, String> _countries = {
  for (final country in CountryService().getAll())
    _words(country.name).join(' '): country.countryCode,
  'usa': 'US', 'u s a': 'US', 'united states of america': 'US', //
  'uk': 'GB', 'great britain': 'GB', 'england': 'GB', 'scotland': 'GB',
  'wales': 'GB', 'northern ireland': 'GB', 'uae': 'AE', 'emirates': 'AE',
  'turkiye': 'TR', 'turkey': 'TR', 'czechia': 'CZ', 'czech republic': 'CZ',
  'holland': 'NL', 'the netherlands': 'NL', 'netherlands': 'NL',
  'russia': 'RU', 'russian federation': 'RU', 'iran': 'IR', 'syria': 'SY',
  'vietnam': 'VN', 'viet nam': 'VN', 'korea': 'KR', 'south korea': 'KR',
  'republic of korea': 'KR', 'moldova': 'MD', 'macedonia': 'MK',
  'north macedonia': 'MK', 'bosnia': 'BA', 'bosnia and herzegovina': 'BA',
  'kosovo': 'XK', 'taiwan': 'TW', 'chinese taipei': 'TW', 'laos': 'LA',
  'bolivia': 'BO', 'venezuela': 'VE', 'tanzania': 'TZ', 'palestine': 'PS',
  'ivory coast': 'CI', 'cote divoire': 'CI', 'faroe islands': 'FO',
  // As their own languages write them, and one spelling met in the data.
  'espana': 'ES', 'latvija': 'LV', 'ucrania': 'UA', 'deutschland': 'DE',
  'gemany': 'DE', 'italia': 'IT', 'polska': 'PL', 'osterreich': 'AT',
  'schweiz': 'CH', 'suisse': 'CH', 'svizzera': 'CH', 'hrvatska': 'HR',
  'srbija': 'RS', 'slovenija': 'SI', 'slovensko': 'SK', 'magyarorszag': 'HU',
  'brasil': 'BR', 'sverige': 'SE', 'norge': 'NO', 'danmark': 'DK',
  'suomi': 'FI', 'eesti': 'EE', 'lietuva': 'LT', 'belgique': 'BE',
};

/// Two-letter states an address ends with. Those that are as often a country
/// ("Berlin, DE") or a word are left out.
const _states = {
  'AK', 'AZ', 'CA', 'CT', 'DC', 'FL', 'GA', 'HI', 'IA', 'IL', 'KS', 'KY', //
  'LA', 'MD', 'MI', 'MN', 'MO', 'MS', 'NC', 'ND', 'NE', 'NH', 'NJ', 'NM',
  'NV', 'NY', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC', 'SD', 'TN', 'TX', 'UT',
  'VA', 'VT', 'WA', 'WI', 'WV', 'WY',
};

/// States and regions. Not Georgia, which is a country here.
const _regions = {
  'missouri': 'US', 'texas': 'US', 'california': 'US', 'florida': 'US', //
  'nevada': 'US', 'virginia': 'US', 'illinois': 'US', 'new york': 'US',
  'new mexico': 'US', 'north carolina': 'US', 'south carolina': 'US',
  'ohio': 'US', 'michigan': 'US', 'minnesota': 'US', 'wisconsin': 'US',
  'washington': 'US', 'oregon': 'US', 'arizona': 'US', 'colorado': 'US',
  'maryland': 'US', 'massachusetts': 'US', 'new jersey': 'US',
  'pennsylvania': 'US', 'connecticut': 'US', 'tennessee': 'US',
  'kentucky': 'US', 'indiana': 'US', 'iowa': 'US', 'louisiana': 'US',
  'oklahoma': 'US', 'utah': 'US', 'ontario': 'CA', 'quebec': 'CA',
  'british columbia': 'CA', 'alberta': 'CA', 'manitoba': 'CA',
  'gujarat': 'IN', 'haryana': 'IN', 'maharashtra': 'IN', 'tamil nadu': 'IN',
  'madhya pradesh': 'IN', 'uttar pradesh': 'IN', 'andhra pradesh': 'IN',
  'rajasthan': 'IN', 'karnataka': 'IN', 'kerala': 'IN', 'odisha': 'IN',
  'west bengal': 'IN', 'assam': 'IN', 'chhattisgarh': 'IN', 'bihar': 'IN',
  'telangana': 'IN', 'goa': 'IN', 'punjab india': 'IN', 'selangor': 'MY',
  'queensland': 'AU', 'new south wales': 'AU', 'tasmania': 'AU',
  'canary islands': 'ES', 'islas canarias': 'ES', 'tenerife': 'ES',
  'menorca': 'ES', 'mallorca': 'ES', 'catalonia': 'ES', 'andalusia': 'ES',
  'illes balears': 'ES', 'crete': 'GR', 'rhodes': 'GR', 'sardinia': 'IT',
  'sicily': 'IT', 'tuscany': 'IT', 'corsica': 'FR', 'bavaria': 'DE',
  'hainan': 'CN', 'anhui': 'CN', 'zhejiang': 'CN', 'guangdong': 'CN',
  'vojvodina': 'RS',
};

/// Cities named alone in the calendar and the broadcasts, and the capitals.
/// Left out where the name is as likely another place: Perth, San Jose, Leon,
/// Cordoba, Santiago, Valencia, Cambridge, Birmingham.
const _cities = {
  // United States and Canada
  'saint louis': 'US', 'st louis': 'US', 'charlotte': 'US', 'houston': 'US', //
  'las vegas': 'US', 'chicago': 'US', 'los angeles': 'US', 'dallas': 'US',
  'san francisco': 'US', 'atlanta': 'US', 'philadelphia': 'US',
  'albuquerque': 'US', 'calgary': 'CA', 'toronto': 'CA', 'montreal': 'CA',
  'vancouver': 'CA', 'ottawa': 'CA',
  // Britain and Ireland
  'london': 'GB', 'glasgow': 'GB', 'edinburgh': 'GB', 'sussex': 'GB',
  'guildford': 'GB', 'hastings': 'GB', 'liverpool': 'GB', 'manchester': 'GB',
  'dublin': 'IE', 'limerick': 'IE',
  // Western Europe
  'paris': 'FR', 'aix en provence': 'FR', 'cannes': 'FR', 'strasbourg': 'FR',
  'berlin': 'DE', 'munich': 'DE', 'hamburg': 'DE', 'dortmund': 'DE',
  'karlsruhe': 'DE', 'dusseldorf': 'DE', 'cologne': 'DE', 'frankfurt': 'DE',
  'baden baden': 'DE', 'kaiserslautern': 'DE', 'magdeburg': 'DE',
  'hassloch': 'DE', 'willingen': 'DE', 'oer erkenschwick': 'DE',
  'weissenhaus': 'DE', 'gmund am tegernsee': 'DE', 'amsterdam': 'NL',
  'rotterdam': 'NL', 'wijk aan zee': 'NL', 'wijk can zee': 'NL',
  'groningen': 'NL', 'hoorn': 'NL', 'leiden': 'NL', 'the hague': 'NL',
  'brussels': 'BE', 'antwerp': 'BE', 'ghent': 'BE', 'geraardsbergen': 'BE',
  'wachtebeke': 'BE', 'geneva': 'CH', 'zurich': 'CH', 'basel': 'CH',
  'lausanne': 'CH', 'biel': 'CH', 'vienna': 'AT', 'graz': 'AT',
  'salzburg': 'AT', 'linz': 'AT', 'pasching': 'AT',
  // Southern Europe
  'madrid': 'ES', 'barcelona': 'ES', 'seville': 'ES', 'sevilla': 'ES',
  'huelva': 'ES', 'sitges': 'ES', 'benidorm': 'ES', 'linares': 'ES',
  'roquetas de mar': 'ES', 'guardamar': 'ES', 'gibraltar': 'GI',
  'lisbon': 'PT', 'lisboa': 'PT', 'porto': 'PT', 'portimao': 'PT',
  'rome': 'IT', 'roma': 'IT', 'milan': 'IT', 'milano': 'IT', 'turin': 'IT',
  'torino': 'IT', 'naples': 'IT', 'napoli': 'IT', 'trieste': 'IT',
  'montesilvano': 'IT', 'spilimbergo': 'IT', 'aqui terme': 'IT',
  'athens': 'GR', 'thessaloniki': 'GR', 'paphos': 'CY', 'nicosia': 'CY',
  'limassol': 'CY', 'monte carlo': 'MC',
  // Nordic and Baltic
  'oslo': 'NO', 'stavanger': 'NO', 'bergen': 'NO', 'stockholm': 'SE',
  'malmo': 'SE', 'gothenburg': 'SE', 'copenhagen': 'DK', 'helsinki': 'FI',
  'reykjavik': 'IS', 'riga': 'LV', 'tallinn': 'EE', 'vilnius': 'LT',
  // Central and Eastern Europe
  'warsaw': 'PL', 'wroclaw': 'PL', 'krakow': 'PL', 'katowice': 'PL',
  'rzeszow': 'PL', 'gdansk': 'PL', 'poznan': 'PL', 'gorzow': 'PL',
  'chotowa': 'PL', 'polanica zdroj': 'PL', 'prague': 'CZ', 'praha': 'CZ',
  'brno': 'CZ', 'ostrava': 'CZ', 'pardubice': 'CZ', 'stare mesto': 'CZ',
  'roznov pod radhostem': 'CZ', 'bratislava': 'SK', 'skalica': 'SK',
  'dolny kubin': 'SK', 'budapest': 'HU', 'nagykanizsa': 'HU',
  'bucharest': 'RO', 'cluj napoca': 'RO', 'sofia': 'BG', 'belgrade': 'RS',
  'beograd': 'RS', 'novi sad': 'RS', 'vrnjacka banja': 'RS', 'zagreb': 'HR',
  'split': 'HR', 'trogir': 'HR', 'ljubljana': 'SI', 'sarajevo': 'BA',
  'skopje': 'MK', 'budva': 'ME', 'herceg novi': 'ME', 'podgorica': 'ME',
  'tirana': 'AL', 'durres': 'AL', 'kyiv': 'UA', 'kiev': 'UA', 'lviv': 'UA',
  'odesa': 'UA', 'rivne': 'UA', 'kharkiv': 'UA', 'chisinau': 'MD',
  'minsk': 'BY', 'moscow': 'RU', 'saint petersburg': 'RU',
  'st petersburg': 'RU', 'khanty mansiysk': 'RU', 'kazan': 'RU',
  'sochi': 'RU', 'tula': 'RU',
  // Caucasus, Central Asia, Middle East
  'yerevan': 'AM', 'jermuk': 'AM', 'tsaghkadzor': 'AM', 'tbilisi': 'GE',
  'batumi': 'GE', 'baku': 'AZ', 'shusha': 'AZ', 'almaty': 'KZ',
  'astana': 'KZ', 'aktobe': 'KZ', 'atyrau': 'KZ', 'shymkent': 'KZ',
  'turkistan': 'KZ', 'oskemen': 'KZ', 'tashkent': 'UZ', 'samarkand': 'UZ',
  'bukhara': 'UZ', 'bishkek': 'KG', 'osh': 'KG', 'dushanbe': 'TJ',
  'istanbul': 'TR', 'ankara': 'TR', 'antalya': 'TR', 'izmir': 'TR',
  'konya': 'TR', 'jerusalem': 'IL', 'tel aviv': 'IL', 'haifa': 'IL',
  'dubai': 'AE', 'abu dhabi': 'AE', 'al ain': 'AE', 'sharjah': 'AE',
  'fujairah': 'AE', 'doha': 'QA', 'riyadh': 'SA', 'jeddah': 'SA',
  'tehran': 'IR', 'baghdad': 'IQ', 'amman': 'JO', 'beirut': 'LB',
  'dekwaneh': 'LB',
  // Asia and Oceania
  'new delhi': 'IN', 'delhi': 'IN', 'mumbai': 'IN', 'chennai': 'IN',
  'kolkata': 'IN', 'pune': 'IN', 'bengaluru': 'IN', 'bangalore': 'IN',
  'mangalore': 'IN', 'bhubaneswar': 'IN', 'dhaka': 'BD', 'colombo': 'LK',
  'kaluthara': 'LK', 'kathmandu': 'NP', 'beijing': 'CN', 'shanghai': 'CN',
  'shenzhen': 'CN', 'hangzhou': 'CN', 'liaocheng': 'CN', 'kowloon': 'HK',
  'ulaanbaatar': 'MN', 'tokyo': 'JP', 'osaka': 'JP', 'seoul': 'KR',
  'taipei': 'TW', 'bangkok': 'TH', 'hanoi': 'VN', 'ho chi minh': 'VN',
  'manila': 'PH', 'quezon city': 'PH', 'jakarta': 'ID', 'kuala lumpur': 'MY',
  'melbourne': 'AU', 'sydney': 'AU', 'brisbane': 'AU', 'canberra': 'AU',
  'auckland': 'NZ', 'christchurch': 'NZ',
  // Africa
  'cairo': 'EG', 'giza': 'EG', 'cape town': 'ZA', 'johannesburg': 'ZA',
  'nairobi': 'KE', 'lagos': 'NG', 'abuja': 'NG', 'accra': 'GH',
  'kampala': 'UG', 'lusaka': 'ZM', 'harare': 'ZW', 'windhoek': 'NA',
  'gaborone': 'BW', 'lome': 'TG', 'casablanca': 'MA', 'marrakech': 'MA',
  'tunis': 'TN', 'algiers': 'DZ', 'addis ababa': 'ET',
  // Latin America
  'mexico city': 'MX', 'havana': 'CU', 'varadero': 'CU', 'bogota': 'CO',
  'medellin': 'CO', 'lima': 'PE', 'quito': 'EC', 'caracas': 'VE',
  'buenos aires': 'AR', 'caba': 'AR', 'sao paulo': 'BR',
  'rio de janeiro': 'BR', 'florianopolis': 'BR', 'montevideo': 'UY',
  'asuncion': 'PY', 'la paz': 'BO', 'panama city': 'PA',
};
