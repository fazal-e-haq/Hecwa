/// A bounded public healthcare directory query. Never forwards the chat turn,
/// conversation history, patient name, symptoms, or profile to the directory.
class PakistanCareLookup {
  const PakistanCareLookup._(
    this.facilityType,
    this.publicKeyword,
    this.city,
    this.nearMe,
  );
  final String facilityType;
  final String publicKeyword;
  final String city;
  final bool nearMe;

  String get query => [
    publicKeyword.isEmpty ? facilityType : publicKeyword,
    if (city.isNotEmpty) city,
    'Pakistan',
  ].join(' ');

  static const _knownCities = <String, String>{
    'کراچی': 'Karachi',
    'لاہور': 'Lahore',
    'اسلام آباد': 'Islamabad',
    'راولپنڈی': 'Rawalpindi',
    'پشاور': 'Peshawar',
    'کوئٹہ': 'Quetta',
    'ملتان': 'Multan',
    'فیصل آباد': 'Faisalabad',
    'حیدرآباد': 'Hyderabad',
  };

  static PakistanCareLookup? tryParse(
    String message, {
    String defaultCity = 'Islamabad Pakistan',
  }) {
    var text = message.trim().replaceAll(RegExp(r'[؟?.!]+$'), '').trim();
    if (text.isEmpty ||
        text.length > 140 ||
        RegExp(r'[\r\n@:/\\]|\d').hasMatch(text)) {
      return null;
    }
    if (RegExp(
      r'\b(?:patient|prescription|report|diagnosis|symptoms?|records?|appointment\s+for|because|feeling|my\s+(?:name|mother|father|child|sister|brother|wife|husband|address)|i\s+(?:have|feel|am|need treatment)|what\s+(?:causes|treats))\b|مریض|نسخہ|ہوم ایڈریس',
      caseSensitive: false,
    ).hasMatch(text)) {
      return null;
    }
    final nearMe = RegExp(
      r'\bnear\s+me$|میرے قریب$',
      caseSensitive: false,
    ).hasMatch(text);
    text = text.replaceFirst(
      RegExp(r'\s+(?:near\s+me|میرے قریب)$', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(
        r'^(?:(?:please\s+)?(?:search(?:\s+(?:online|karo))?(?:\s+for)?|look\s+up|find(?:\s+me)?|show\s+me|tell\s+me\s+about|give\s+me\s+(?:the\s+)?details\s+of|(?:what(?:\x27s|\s+(?:is|are))\s+(?:the\s+)?)?(?:ratings?|reviews|address|phone\s+number|contact\s+details|opening\s+hours|hours|details)\s+(?:of|for)|where\s+is|list|recommend)|(?:تلاش کریں|تلاش کرو|سرچ کرو))\s+',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceFirst(
      RegExp(
        r'\s+(?:ki|ka)\s+(?:rating|address|number|details|pata)\s*(?:batao|bataen)?$',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceFirst(
      RegExp(
        r'\s+(?:rating|reviews|address|phone number|details|opening hours)$',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'\s+(?:کی|کا)\s+(?:ریٹنگ|پتہ|نمبر|تفصیل)(?:\s+بتائیں)?$'),
      '',
    );
    String leadingCity = '';
    for (final entry in _knownCities.entries) {
      if (text.startsWith('${entry.key} میں ')) {
        leadingCity = entry.value;
        text = text.substring('${entry.key} میں '.length).trim();
        break;
      }
      if (text.endsWith(' ${entry.key} میں')) {
        leadingCity = entry.value;
        text = text
            .substring(0, text.length - ' ${entry.key} میں'.length)
            .trim();
        break;
      }
    }
    final cityTail = RegExp(
      r'\s+(?:in|near|mein|main)\s+([\p{L}\p{M}][\p{L}\p{M} .-]{0,39})$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    String city = leadingCity;
    if (cityTail != null) {
      city = _city(cityTail[1]!);
      if (city.isEmpty && cityTail[1]!.toLowerCase() != 'pakistan') return null;
      text = text.substring(0, cityTail.start).trim();
    }
    text = text.replaceFirst(
      RegExp(
        r'\s+(?:ratings?|reviews|address|phone number|details|opening hours)$',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceFirst(
      RegExp(r'\s+in\s+pakistan$', caseSensitive: false),
      '',
    );
    text = text.replaceFirst(
      RegExp(
        r'^(?:(?:the|a|an|any|some|best|top|nearest|nearby|good)\s+)+',
        caseSensitive: false,
      ),
      '',
    );
    final generic = RegExp(
      r'^(?:(cardiology|cardiac|heart|eye|dental|children|pediatric|maternity|orthopedic|diabetes|skin|kidney|ent|cancer|emergency|general|private|public)\s+)?(hospitals?|clinics?|medical\s+cent(?:er|re)s?|ہسپتال|اسپتال|کلینک)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (generic != null) {
      final type = _facility(generic[2]!);
      final qualifier = generic[1] ?? '';
      return PakistanCareLookup._(
        type,
        qualifier.isEmpty ? '' : '$qualifier $type',
        city.isNotEmpty || cityTail != null || nearMe
            ? city
            : _city(defaultCity),
        nearMe && cityTail == null && city.isEmpty,
      );
    }
    final isName =
        RegExp(
          r'^(?:[\p{L}\p{M}]+[ .’\x27&-]+){0,9}(?:hospital|clinic|medical\s+cent(?:er|re)|ہسپتال|اسپتال|کلینک)$',
          caseSensitive: false,
          unicode: true,
        ).hasMatch(text) ||
        RegExp(
          r'^(?:PIMS|CMH|AKUH|NICH|NICVD|SIUT|JPMC|LRH|PICC)$',
          caseSensitive: false,
        ).hasMatch(text);
    if (!isName ||
        text.length > 80 ||
        RegExp(
          r'\b(?:my|our|your|their|her|his|should|would|could|can|may|is|are|at|give|have|take|consult|need|newly|said)\b',
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    final type = RegExp(r'clinic|کلینک', caseSensitive: false).hasMatch(text)
        ? 'clinic'
        : 'hospital';
    return PakistanCareLookup._(
      type,
      text,
      city,
      nearMe && cityTail == null && city.isEmpty,
    );
  }

  static String _city(String input) {
    final result = input
        .trim()
        .replaceFirst(RegExp(r'(?:^|[ ,]+)Pakistan$', caseSensitive: false), '')
        .trim();
    if (result.isEmpty ||
        result.length > 40 ||
        result.split(RegExp(r'\s+')).length > 4 ||
        !RegExp(
          r'^[\p{L}\p{M}][\p{L}\p{M} .-]*$',
          unicode: true,
        ).hasMatch(result) ||
        RegExp(
          r'\b(?:my|our|this|that|his|her|home|office|ward|bed|because|what|why|hospital|clinic)\b',
          caseSensitive: false,
        ).hasMatch(result)) {
      return '';
    }
    return result;
  }

  static String _facility(String input) =>
      RegExp(r'clinic|کلینک', caseSensitive: false).hasMatch(input)
      ? 'clinic'
      : 'hospital';
}
