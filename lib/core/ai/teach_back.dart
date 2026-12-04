import '../localization/hecwa_l10n.dart';

enum TimingCheck {
  daily,
  alternateDays,
  beforeFood,
  afterFood,
  withFood,
  twiceDaily,
  threeTimesDaily,
}

enum TeachBackResult { matches, differs, unclear }

/// Only grade one timing fact from explicit wording. Whole-phrase matching keeps
/// qualifiers, contradictions and extra dose instructions out of a positive result.
String _normalize(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'[\u064B-\u0652]'), '')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp(r'[.!?؟۔,،।]+$'), '')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

const _timings = {
  TimingCheck.daily: [
    'every morning',
    'each morning',
    'every day',
    'daily',
    'once daily',
    'once a day',
    'har subah',
    'roz subah',
    'rozana',
    'ہر صبح',
    'روز صبح',
    'روزانہ',
    'हर सुबह',
    'रोज सुबह',
    'हर दिन',
    'هر سهار',
    'هره ورځ',
  ],
  TimingCheck.alternateDays: [
    'every other morning',
    'every other day',
    'alternate mornings',
    'on alternate days',
    'every second day',
    'har doosri subah',
    'har dusri subah',
    'aik din chor kar',
    'ek din chhor kar',
    'ہر دوسری صبح',
    'ایک دن چھوڑ کر',
    'एक दिन छोड़कर',
    'हर दूसरे दिन',
    'हर दूसरी सुबह',
    'یوه ورځ تر منځ',
    'یوه ورځ په منځ کې',
  ],
  TimingCheck.twiceDaily: [
    'twice daily',
    'twice a day',
    'two times a day',
    'two times daily',
    'din mein do baar',
    'دن میں دو بار',
    'دن میں دو دفعہ',
    'दिन में दो बार',
    'په ورځ کې دوه ځله',
  ],
  TimingCheck.threeTimesDaily: [
    'three times daily',
    'three times a day',
    'din mein teen baar',
    'دن میں تین بار',
    'دن میں تین دفعہ',
    'दिन में तीन बार',
    'په ورځ کې درې ځله',
  ],
  TimingCheck.beforeFood: [
    'before food',
    'before meals',
    'before a meal',
    'before eating',
    'before i eat',
    'before my meal',
    'khane se pehle',
    'کھانے سے پہلے',
    'کھانے سے قبل',
    'खाने से पहले',
    'له خوړو مخکې',
    'له ډوډۍ مخکې',
  ],
  TimingCheck.afterFood: [
    'after food',
    'after meals',
    'after a meal',
    'after eating',
    'after i eat',
    'after my meal',
    'khane ke baad',
    'کھانے کے بعد',
    'खाने के बाद',
    'له خوړو وروسته',
    'له ډوډۍ وروسته',
  ],
  TimingCheck.withFood: [
    'with food',
    'with meals',
    'with a meal',
    'while eating',
    'while i eat',
    'with my meal',
    'khane ke sath',
    'khane ke saath',
    'کھانے کے ساتھ',
    'खाने के साथ',
    'له خوړو سره',
    'له ډوډۍ سره',
  ],
};

TimingCheck? timingIn(String instruction) {
  if (RegExp(r'[?؟]').hasMatch(instruction)) return null;
  final wording = _normalize(instruction).replaceFirst(
    RegExp(r'^(?:take (?:one |a |1 )?(?:tablet|capsule) |take (?:it )?)'),
    '',
  );
  return _byPhrase[wording];
}

final _byPhrase = {
  for (final entry in _timings.entries)
    for (final phrase in entry.value) _normalize(phrase): entry.key,
};

const _days = [
  ['monday', 'peer', 'پیر', 'सोमवार', 'دوشنبه'],
  [
    'tuesday',
    'tues',
    'mangal',
    'منگل',
    'मंगलवार',
    'سه شنبه',
    'سه‌شنبه',
    'سه شنبې',
    'سه‌شنبې',
  ],
  [
    'wednesday',
    'wed',
    'budh',
    'بدھ',
    'बुधवार',
    'چهارشنبه',
    'چارشنبه',
    'چهارشنبې',
    'چارشنبې',
  ],
  ['thursday', 'جمعرات', 'गुरुवार', 'پنجشنبه'],
  ['friday', 'جمعہ', 'शुक्रवार', 'جمعه'],
  ['saturday', 'ہفتہ', 'शनिवार', 'شنبه'],
  ['sunday', 'اتوار', 'रविवार', 'یکشنبه'],
];

TeachBackResult compareTiming(TimingCheck check, String answer) {
  if (RegExp(r'[?؟]').hasMatch(answer)) return TeachBackResult.unclear;
  var text = _normalize(answer);
  if (text.isEmpty) return TeachBackResult.unclear;
  text = text.replaceFirst(
    RegExp(
      r"^(?:(?:i will|i would|i'll|i'd|i) (?:take it |take the next dose |take my next dose |take my medicine )?|my next dose (?:would be|is) |the next dose is |it would be |it is |on )",
    ),
    '',
  );
  text = text
      .replaceFirst(RegExp(r'^on '), '')
      .replaceFirst(RegExp(r'^(?:میں |main |मैं |زه )'), '')
      .replaceFirst(RegExp(r'^د '), '')
      .replaceFirst(
        RegExp(
          r'(?: کو(?: لوں گی| لوں گا)?| کو صبح| ko(?: loon gi| loon ga)?| को(?: लूँगी| लूँगा)?| په ورځ| لوں گی| لوں گا| लूँगी| लूँगा)$',
        ),
        '',
      );
  if (check == TimingCheck.twiceDaily || check == TimingCheck.threeTimesDaily) {
    const counts = {
      1: [
        'once',
        'once a day',
        'once daily',
        'one time',
        'one',
        '1',
        'ایک بار',
        'ایک',
        'ایک دفعہ',
        'एक बार',
        'ایک ځل',
        'یو ځل',
        'ek baar',
      ],
      2: [
        'twice',
        'two times',
        'two',
        '2',
        'دو بار',
        'دو',
        'دو دفعہ',
        'दो बार',
        'دو ځله',
        'دوه ځله',
        'do baar',
      ],
      3: [
        'three times',
        'three',
        '3',
        'تین بار',
        'تین',
        'تین دفعہ',
        'तीन बार',
        'درې ځله',
        'teen baar',
      ],
    };
    final explicit = _byPhrase[text];
    final count = switch (explicit) {
      TimingCheck.twiceDaily => 2,
      TimingCheck.threeTimesDaily => 3,
      _ =>
        counts.entries
            .where((entry) => entry.value.contains(text))
            .firstOrNull
            ?.key,
    };
    if (count == null) return TeachBackResult.unclear;
    return count == (check == TimingCheck.twiceDaily ? 2 : 3)
        ? TeachBackResult.matches
        : TeachBackResult.differs;
  }
  final dayCheck =
      check == TimingCheck.daily || check == TimingCheck.alternateDays;
  if (dayCheck) {
    // In this exercise only the weekday is requested.
    if (const [
      'skip tuesday and take it on wednesday',
      'skip tuesday and take it wednesday',
      'two days later',
      'the day after tuesday',
    ].contains(text)) {
      return check == TimingCheck.alternateDays
          ? TeachBackResult.matches
          : TeachBackResult.differs;
    }
    final day = text.replaceFirst(RegExp(r' morning$'), '');
    final index = _days.indexWhere((words) => words.contains(day));
    if (index >= 0) {
      final expected = check == TimingCheck.daily
          ? DateTime.tuesday
          : DateTime.wednesday;
      return index + 1 == expected
          ? TeachBackResult.matches
          : TeachBackResult.differs;
    }
  }
  final said = _byPhrase[text];
  if (said == null ||
      said == TimingCheck.twiceDaily ||
      said == TimingCheck.threeTimesDaily) {
    return TeachBackResult.unclear;
  }
  final sameQuestion =
      dayCheck ==
      (said == TimingCheck.daily || said == TimingCheck.alternateDays);
  if (!sameQuestion) return TeachBackResult.unclear;
  return check == said ? TeachBackResult.matches : TeachBackResult.differs;
}

typedef _Phrases = ({
  String example,
  String dayQuestion,
  String mealQuestion,
  String countQuestion,
  String match,
  String different,
  String unclear,
  String unsupported,
  Map<TimingCheck, String> explanations,
  String pharmacist,
});

const _phrases = <HecwaLanguage, _Phrases>{
  HecwaLanguage.english: (
    example: 'Every other morning',
    dayQuestion: 'Imagine you took it on Monday. In your own words, which day comes next for this medicine?',
    countQuestion: 'In your own words, how many times in one day does the instruction say to take it?',
    mealQuestion:
        'In your own words, when would you take it in relation to a meal?',
    match: 'That matches the timing.',
    different: 'Let’s look at the timing again.',
    unclear:
        'I couldn’t tell which timing you meant. Try saying it another way.',
    unsupported: 'I can’t check this wording reliably. Ask your pharmacist to explain it.',
    explanations: {
      TimingCheck.daily: 'In the Monday example, the next day is Tuesday.',
      TimingCheck.alternateDays:
          'In the Monday example, skip Tuesday. The next time is Wednesday.',
      TimingCheck.beforeFood: 'The instruction says to take it before eating.',
      TimingCheck.afterFood: 'The instruction says to take it after eating.',
      TimingCheck.withFood: 'The instruction says to take it with a meal.',
      TimingCheck.twiceDaily: 'The instruction says twice in one day.',
      TimingCheck.threeTimesDaily:
          'The instruction says three times in one day.',
    },
    pharmacist: 'How should I follow this timing instruction?',
  ),
  HecwaLanguage.urdu: (
    example: 'ہر دوسری صبح',
    dayQuestion: 'فرض کریں آپ نے دوا پیر کو لی۔ اپنے الفاظ میں بتائیں، اگلی بار کس دن لیں گے؟',
    countQuestion: 'اپنے الفاظ میں بتائیں، ہدایت کے مطابق ایک دن میں کتنی بار دوا لینی ہے؟',
    mealQuestion:
        'اپنے الفاظ میں بتائیں، کھانے کے لحاظ سے آپ یہ دوا کب لیں گے؟',
    match: 'آپ نے وقت صحیح سمجھا ہے۔',
    different: 'آئیے وقت کی ہدایت دوبارہ دیکھیں۔',
    unclear: 'مجھے وقت واضح نہیں ہوا۔ ذرا دوسرے الفاظ میں بتائیں۔',
    unsupported:
        'میں اس ہدایت کی درست جانچ نہیں کر سکتی۔ اپنے فارماسسٹ سے وضاحت لیں۔',
    explanations: {
      TimingCheck.daily: 'پیر کی مثال میں اگلی بار منگل کو ہے۔',
      TimingCheck.alternateDays:
          'پیر کی مثال میں منگل چھوڑ دیں۔ اگلی بار بدھ کو ہے۔',
      TimingCheck.beforeFood: 'ہدایت کے مطابق دوا کھانے سے پہلے لینی ہے۔',
      TimingCheck.afterFood: 'ہدایت کے مطابق دوا کھانے کے بعد لینی ہے۔',
      TimingCheck.withFood: 'ہدایت کے مطابق دوا کھانے کے ساتھ لینی ہے۔',
      TimingCheck.twiceDaily: 'اس ہدایت کے مطابق دن میں دو بار دوا لینی ہے۔',
      TimingCheck.threeTimesDaily:
          'اس ہدایت کے مطابق دن میں تین بار دوا لینی ہے۔',
    },
    pharmacist: 'وقت کی اس ہدایت پر کیسے عمل کروں؟',
  ),
  HecwaLanguage.romanUrdu: (
    example: 'Har doosri subah',
    dayQuestion: 'Farz karein aap ne dawa peer ko li. Apne alfaaz mein batayein, agli baar kis din lein ge?',
    countQuestion: 'Apne alfaaz mein batayein, hidayat ke mutabiq ek din mein kitni baar dawa leni hai?',
    mealQuestion:
        'Apne alfaaz mein batayein, khane ke hisaab se dawa kab lein ge?',
    match: 'Aap ne waqt sahi samjha.',
    different: 'Aaiye waqt ki hidayat dobara dekhein.',
    unclear: 'Mujhe waqt wazeh nahi hua. Doosre alfaaz mein batayein.',
    unsupported: 'Main is hidayat ko yaqeen se check nahi kar sakti. Pharmacist se poochhein.',
    explanations: {
      TimingCheck.daily: 'Peer ki misaal mein agli baar mangal ko hai.',
      TimingCheck.alternateDays:
          'Peer ki misaal mein mangal chhor dein. Agli baar budh ko hai.',
      TimingCheck.beforeFood:
          'Hidayat ke mutabiq dawa khane se pehle leni hai.',
      TimingCheck.afterFood: 'Hidayat ke mutabiq dawa khane ke baad leni hai.',
      TimingCheck.withFood: 'Hidayat ke mutabiq dawa khane ke saath leni hai.',
      TimingCheck.twiceDaily:
          'Is hidayat ke mutabiq din mein do baar dawa leni hai.',
      TimingCheck.threeTimesDaily:
          'Is hidayat ke mutabiq din mein teen baar dawa leni hai.',
    },
    pharmacist: 'Waqt ki is hidayat par kaise amal karun?',
  ),
  HecwaLanguage.hindi: (
    example: 'हर दूसरी सुबह',
    dayQuestion: 'मान लीजिए आपने दवा सोमवार को ली। अपने शब्दों में बताइए, अगली बार किस दिन लेंगे?',
    countQuestion: 'अपने शब्दों में बताइए, निर्देश के अनुसार एक दिन में कितनी बार दवा लेनी है?',
    mealQuestion: 'अपने शब्दों में बताइए, खाने के हिसाब से आप दवा कब लेंगे?',
    match: 'आपने समय सही समझा है।',
    different: 'आइए समय का निर्देश फिर से देखें।',
    unclear: 'मुझे समय स्पष्ट नहीं हुआ। दूसरे शब्दों में बताइए।',
    unsupported: 'मैं इस निर्देश की भरोसेमंद जाँच नहीं कर सकती। अपने फ़ार्मासिस्ट से पूछें।',
    explanations: {
      TimingCheck.daily: 'सोमवार के उदाहरण में अगली बार मंगलवार को है।',
      TimingCheck.alternateDays:
          'सोमवार के उदाहरण में मंगलवार छोड़ दें। अगली बार बुधवार को है।',
      TimingCheck.beforeFood: 'निर्देश के अनुसार दवा खाने से पहले लेनी है।',
      TimingCheck.afterFood: 'निर्देश के अनुसार दवा खाने के बाद लेनी है।',
      TimingCheck.withFood: 'निर्देश के अनुसार दवा खाने के साथ लेनी है।',
      TimingCheck.twiceDaily:
          'इस निर्देश के अनुसार दिन में दो बार दवा लेनी है।',
      TimingCheck.threeTimesDaily:
          'इस निर्देश के अनुसार दिन में तीन बार दवा लेनी है।',
    },
    pharmacist: 'समय के इस निर्देश का पालन कैसे करूँ?',
  ),
  HecwaLanguage.pashto: (
    example: 'یوه ورځ په منځ کې',
    dayQuestion: 'فرض کړئ چې درمل مو د دوشنبې په ورځ واخیستل. په خپلو خبرو ووایئ، بیا یې په کومه ورځ اخلئ؟',
    countQuestion:
        'په خپلو خبرو ووایئ، د لارښوونې له مخې په یوه ورځ کې څو ځله درمل اخلئ؟',
    mealQuestion: 'په خپلو خبرو ووایئ، د خوړو په تړاو دا درمل کله اخلئ؟',
    match: 'تاسو وخت سم درک کړی دی.',
    different: 'راځئ د وخت لارښوونه بیا وګورو.',
    unclear: 'وخت راته روښانه نه شو. په نورو ټکو یې ووایئ.',
    unsupported: 'زه دا لارښوونه په ډاډ سره نشم ارزولای. له خپل درمل جوړونکي څخه پوښتنه وکړئ.',
    explanations: {
      TimingCheck.daily: 'د دوشنبې په بېلګه کې بل وار د سه شنبې ورځ ده.',
      TimingCheck.alternateDays: 'د دوشنبې په بېلګه کې د سه شنبې ورځ پرېږدئ. بل وار د چهارشنبې ورځ ده.',
      TimingCheck.beforeFood: 'لارښوونه وايي چې درمل له خوړو مخکې واخلئ.',
      TimingCheck.afterFood: 'لارښوونه وايي چې درمل له خوړو وروسته واخلئ.',
      TimingCheck.withFood: 'لارښوونه وايي چې درمل له خوړو سره واخلئ.',
      TimingCheck.twiceDaily:
          'د دې لارښوونې له مخې په ورځ کې دوه ځله درمل اخلئ.',
      TimingCheck.threeTimesDaily:
          'د دې لارښوونې له مخې په ورځ کې درې ځله درمل اخلئ.',
    },
    pharmacist: 'د وخت دا لارښوونه څنګه عملي کړم؟',
  ),
};

class TeachBackPrompts {
  TeachBackPrompts(this.language);
  final HecwaLanguage language;
  _Phrases get _copy => _phrases[language] ?? _phrases[HecwaLanguage.english]!;
  String get example => _copy.example;
  String get pharmacist => _copy.pharmacist;
  String get unsupported => _copy.unsupported;
  String question(TimingCheck check) => switch (check) {
    TimingCheck.daily || TimingCheck.alternateDays => _copy.dayQuestion,
    TimingCheck.twiceDaily ||
    TimingCheck.threeTimesDaily => _copy.countQuestion,
    _ => _copy.mealQuestion,
  };
  String feedback(TimingCheck check, TeachBackResult result) {
    if (result == TeachBackResult.unclear) return _copy.unclear;
    final opening = result == TeachBackResult.matches
        ? _copy.match
        : _copy.different;
    return '$opening ${_copy.explanations[check]!}';
  }
}
