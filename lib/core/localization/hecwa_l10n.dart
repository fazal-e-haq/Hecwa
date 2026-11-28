import 'package:material_ui/material_ui.dart';

/// Supported Hecwa languages per family profile (Pashto, Urdu, Hindi, English, Roman Urdu).
enum HecwaLanguage {
  urdu('ur', 'اردو', 'Urdu', true),
  pashto('ps', 'پښتو', 'Pashto', true),
  english('en', 'English', 'English', false),
  hindi('hi', 'हिन्दी', 'Hindi', false),
  romanUrdu('ur-Latn', 'Roman Urdu', 'Roman Urdu', false);

  const HecwaLanguage(this.code, this.nativeName, this.englishName, this.isRtl);

  final String code;
  final String nativeName;
  final String englishName;
  final bool isRtl;

  TextDirection get textDirection =>
      isRtl ? TextDirection.rtl : TextDirection.ltr;

  static HecwaLanguage fromCode(String? code) {
    return HecwaLanguage.values.firstWhere(
      (lang) => lang.code == code,
      orElse: () => HecwaLanguage.english,
    );
  }
}

/// Instant multilingual dictionary covering core UI chrome, safety disclaimers,
/// onboarding, navigation, and elderly-accessible labels.
class HecwaL10n {
  HecwaL10n(this.language);

  final HecwaLanguage language;

  String t(String key) {
    final langMap = _strings[language.code] ?? _strings['en']!;
    return langMap[key] ?? _strings['en']![key] ?? key;
  }

  static const Map<String, Map<String, String>> _strings = {
    'en': {
      'app_name': 'Hecwa',
      'tagline': 'Health care with AI',
      'splash_subtitle': 'Multilingual Family Health Agent',
      'disclaimer':
          'This information is for guidance only — always consult a qualified doctor or pharmacist.',
      'confirm_doctor': 'Please confirm with your doctor or pharmacist.',
      'next': 'Next',
      'skip': 'Skip',
      'get_started': 'Get Started',
      'try_demo': 'Try Instant Demo (Ammi Profile)',
      'continue_google': 'Continue with Google',
      'continue_guest': 'Continue as Guest',
      'choose_language': 'Choose Your Family Language',
      'choose_language_sub':
          'Each family member can also have their own voice & text language.',
      'ob1_title': 'Scan Any Parchi or Lab Report',
      'ob1_body':
          'Photograph handwritten prescriptions or English lab slips. Hecwa explains every dose clearly in Pashto, Urdu, Hindi, or English.',
      'ob2_title': 'Catch Duplicate Salts & Save PKR',
      'ob2_body':
          'Automatically checks allergies and duplicate salts against stored family history, and shows verified cheaper Pakistani same-salt brands.',
      'ob3_title': 'Works Even Without Internet',
      'ob3_body':
          'Confirm Subah, Dopahar, Raat dose alarms and run offline checks on Android SQLite with optional on-device Gemma AI.',
      'auth_title': 'Your Family\'s Safe Health Vault',
      'auth_subtitle':
          'Sign in to sync profiles across Android & Web, or test immediately with our pre-seeded Ammi demo.',
      'nav_home': 'Home',
      'nav_scan': 'Scan',
      'nav_tracker': 'Tracker',
      'nav_assistant': 'Assistant',
      'nav_records': 'Sehat File',
      'nav_profile': 'Profile',
      'cloud_gemini': 'Cloud Gemini',
      'offline_gemma': 'Offline Gemma',
      'todays_doses': 'Today\'s Doses',
      'quick_actions': 'Quick Care Actions',
      'scan_parchi': 'Scan Parchi',
      'scan_parchi_sub': 'Handwritten Rx & PKR savings',
      'lab_report': 'Lab Report',
      'lab_report_sub': 'CBC, Sugar, LFT explained',
      'log_vitals': 'BP / Sugar Log',
      'log_vitals_sub': 'Track readings & trends',
      'sehat_assistant': 'Sehat Assistant',
      'sehat_assistant_sub': 'Voice, symptoms & 1122',
      'find_care': 'Find Care',
      'find_care_sub': 'Open clinics & labs nearby',
      'total_pkr_saved': 'Estimated PKR Savings Identified',
      'bara_text': 'Bara Text (Large Font)',
      'bara_text_sub': 'Larger, high-contrast typography for Ammi & Abbu',
      'family_members': 'Family Profiles',
      'add_member': 'Add Member',
      'allergies': 'Known Allergies',
      'conditions': 'Chronic Conditions',
      'diet_guide_title': 'Personalized Daily Diet Guide',
      'diet_guide_sub':
          'Daily nutritional support alongside doctor-prescribed treatment — never a replacement for medicine.',
      'offline_ai_title': 'Offline Edge AI (Gemma 3)',
      'offline_ai_sub':
          'Download lightweight Gemma model on demand for zero-signal Android assistant queries.',
      'sign_out': 'Sign Out',
      'subah': 'Subah (Morning)',
      'dopahar': 'Dopahar (Afternoon)',
      'raat': 'Raat (Night)',
      'taken': 'Taken',
      'skip_dose': 'Skip',
      'pending': 'Pending',
      'emergency_1122': 'Emergency? Call 1122',
    },
    'ur': {
      'app_name': 'ہیکوا',
      'tagline': 'AI کے ساتھ صحت کی نگہداشت',
      'splash_subtitle': 'خاندان کا کثیر لسانی صحت اسسٹنٹ',
      'disclaimer':
          'یہ معلومات صرف رہنمائی کے لیے ہیں — ہمیشہ مستند ڈاکٹر یا فارماسسٹ سے مشورہ کریں۔',
      'confirm_doctor': 'براہ کرم اپنے ڈاکٹر یا فارماسسٹ سے تصدیق کریں۔',
      'next': 'اگلا',
      'skip': 'چھوڑیں',
      'get_started': 'شروع کریں',
      'try_demo': 'فوری ڈیمو آزمائیں (امی پروفائل)',
      'continue_google': 'گوگل کے ساتھ جاری رکھیں',
      'continue_guest': 'بطور مہمان جاری رکھیں',
      'choose_language': 'اپنے خاندان کی زبان منتخب کریں',
      'choose_language_sub':
          'ہر فرد کے لیے الگ زبان اور آواز منتخب کی جا سکتی ہے۔',
      'ob1_title': 'پرچی یا لیب رپورٹ اسکین کریں',
      'ob1_body':
          'ہاتھ سے لکھی پرچی یا انگریزی لیب رپورٹ کی تصویر لیں۔ ہیکوا اردو، پشتو، ہندی یا انگریزی میں آسان وضاحت دیتا ہے۔',
      'ob2_title': 'ڈپلیکیٹ سالٹ پکڑیں اور پیسے بچائیں',
      'ob2_body':
          'الرجی اور ایک جیسے سالٹ کی خودکار جانچ، اور مستند سستے پاکستانی متبادل برانڈز کی قیمتیں دیکھیں۔',
      'ob3_title': 'انٹرنیٹ کے بغیر بھی کام کرے',
      'ob3_body':
          'صبح، دوپہر اور رات کے الارم لگائیں اور اینڈرائیڈ پر آف لائن گیمّا AI اور محفوظ ڈیٹا بیس استعمال کریں۔',
      'auth_title': 'آپ کے خاندان کا محفوظ صحت ریکارڈ',
      'auth_subtitle':
          'اینڈرائیڈ اور ویب پر ریکارڈ محفوظ رکھنے کے لیے سائن ان کریں، یا فوری ڈیمو آزمائیں۔',
      'nav_home': 'ہوم',
      'nav_scan': 'اسکین',
      'nav_tracker': 'ٹریکَر',
      'nav_assistant': 'اسسٹنٹ',
      'nav_records': 'صحت فائل',
      'nav_profile': 'پروفائل',
      'cloud_gemini': 'کلاؤڈ جیمینی',
      'offline_gemma': 'آف لائن گیمّا',
      'todays_doses': 'آج کی خوراکیں',
      'quick_actions': 'فوری سہولیات',
      'scan_parchi': 'پرچی اسکین کریں',
      'scan_parchi_sub': 'دوائی کی وضاحت اور بچت',
      'lab_report': 'لیب رپورٹ',
      'lab_report_sub': 'شوگر، CBC کی آسان تفصیل',
      'log_vitals': 'بلڈ پریشر / شوگر',
      'log_vitals_sub': 'ریڈنگ اور گراف محفوظ کریں',
      'sehat_assistant': 'صحت اسسٹنٹ',
      'sehat_assistant_sub': 'آواز، علامات اور 1122',
      'find_care': 'قریبی کلینک',
      'find_care_sub': 'کھلے ہسپتال اور لیبز',
      'total_pkr_saved': 'تخمینی ماہانہ بچت (روپے)',
      'bara_text': 'بڑا ٹیکسٹ (بڑے حروف)',
      'bara_text_sub': 'امی اور ابو کے لیے واضح اور بڑی لکھائی',
      'family_members': 'خاندان کے افراد',
      'add_member': 'نیا فرد شامل کریں',
      'allergies': 'معلوم الرجی',
      'conditions': 'دائمی بیماریاں',
      'diet_guide_title': 'ذاتی روزانہ خوراک گائیڈ',
      'diet_guide_sub':
          'ڈاکٹر کے علاج کے ساتھ غذائی رہنمائی — یہ دوائی کا متبادل نہیں ہے۔',
      'offline_ai_title': 'آف لائن AI (Gemma 3)',
      'offline_ai_sub':
          'انٹرنیٹ کے بغیر اینڈرائیڈ پر استعمال کے لیے ہلکا ماڈل ڈاؤن لوڈ کریں۔',
      'sign_out': 'سائن آؤٹ',
      'subah': 'صبح',
      'dopahar': 'دوپہر',
      'raat': 'رات',
      'taken': 'لے لی',
      'skip_dose': 'چھوڑ دی',
      'pending': 'باقی',
      'emergency_1122': 'ایمرجنسی؟ 1122 پر کال کریں',
    },
    'ps': {
      'app_name': 'هیکوا',
      'tagline': 'د AI سره روغتیایي پاملرنه',
      'splash_subtitle': 'د کورنۍ څو ژبیز روغتیایي مرستیال',
      'disclaimer':
          'دا معلومات یوازې د لارښوونې لپاره دي — تل له مسلکي ډاکټر یا درمل جوړونکي سره مشوره وکړئ.',
      'confirm_doctor': 'مهرباني وکړئ له خپل ډاکټر یا فارماسسټ سره تایید کړئ.',
      'next': 'بل',
      'skip': 'پرېږدئ',
      'get_started': 'پیل کړئ',
      'try_demo': 'سمدستي ډیمو وګورئ (د مور پروفایل)',
      'continue_google': 'د ګوګل سره دوام ورکړئ',
      'continue_guest': 'د میلمه په توګه دوام ورکړئ',
      'choose_language': 'د خپلې کورنۍ ژبه وټاکئ',
      'choose_language_sub':
          'د کورنۍ هر غړی کولی شي خپله ژبه او غږ وټاکي.',
      'ob1_title': 'نسخه یا لابراتوار راپور سکین کړئ',
      'ob1_body':
          'د لاسي نسخې یا انګلیسي راپور انځور واخلئ. هیکوا هر درمل په پښتو، اردو، هندي یا انګلیسي کې روښانه کوي.',
      'ob2_title': 'ورته سالټ ومومئ او پیسې وسپموئ',
      'ob2_body':
          'په اتوماتيک ډول الرژي او تکراري سالټ ګوري او ارزانه پاکستاني ورته سالټ درمل ښيي.',
      'ob3_title': 'له انټرنیټ پرته هم کار کوي',
      'ob3_body':
          'د سهار، غرمې او شپې یادونې تنظیم کړئ او په انډرایډ کې آفلاین ګیما AI وکاروئ.',
      'auth_title': 'ستاسو د کورنۍ خوندي روغتیایي دوسیه',
      'auth_subtitle':
          'په موبایل او ویب کې د معلوماتو خوندي کولو لپاره ننوتل وکړئ، یا سمدستي ډیمو وګورئ.',
      'nav_home': 'کور',
      'nav_scan': 'سکین',
      'nav_tracker': 'یادونه',
      'nav_assistant': 'مرستیال',
      'nav_records': 'روغتیا فایل',
      'nav_profile': 'پروفایل',
      'cloud_gemini': 'کلاوډ جیمیني',
      'offline_gemma': 'آفلاین ګیما',
      'todays_doses': 'د نن ورځې درمل',
      'quick_actions': 'چټک خدمتونه',
      'scan_parchi': 'نسخه سکین کړئ',
      'scan_parchi_sub': 'د درملو تشریح او سپما',
      'lab_report': 'لابراتوار راپور',
      'lab_report_sub': 'د شکر او وینې معاینات',
      'log_vitals': 'فشار / شکر ثبت',
      'log_vitals_sub': 'اندازې او ګرافونه وګورئ',
      'sehat_assistant': 'روغتیا مرستیال',
      'sehat_assistant_sub': 'غږ، نښې او 1122',
      'find_care': 'نږدې کلینیک',
      'find_care_sub': 'خلاص روغتونونه او لابراتوارونه',
      'total_pkr_saved': 'اټکلي سپما (روپۍ)',
      'bara_text': 'غټ لیک (لوی فونټ)',
      'bara_text_sub': 'د مشرانو لپاره روښانه او غټ توري',
      'family_members': 'د کورنۍ غړي',
      'add_member': 'نوی غړی زیات کړئ',
      'allergies': 'معلومه الرژي',
      'conditions': 'اوږدمهاله ناروغۍ',
      'diet_guide_title': 'ورځنی روغتیایي خواړه لارښود',
      'diet_guide_sub':
          'د ډاکټر د درملنې ترڅنګ غذايي ملاتړ — هېڅکله د درملو بدیل نه دی.',
      'offline_ai_title': 'آفلاین AI (Gemma 3)',
      'offline_ai_sub':
          'له سیګنال پرته کارونې لپاره سپک ماډل ډاونلوډ کړئ.',
      'sign_out': 'وتل',
      'subah': 'سهار',
      'dopahar': 'غرمه',
      'raat': 'شپه',
      'taken': 'واخیستل شو',
      'skip_dose': 'پرېښودل شو',
      'pending': 'پاتې',
      'emergency_1122': 'بیړنۍ حالت؟ 1122 ته زنګ ووهئ',
    },
    'hi': {
      'app_name': 'हेक्वा',
      'tagline': 'AI के साथ स्वास्थ्य देखभाल',
      'splash_subtitle': 'बहुभाषी पारिवारिक स्वास्थ्य सहायक',
      'disclaimer':
          'यह जानकारी केवल मार्गदर्शन के लिए है — हमेशा योग्य डॉक्टर या फार्मासिस्ट से सलाह लें।',
      'confirm_doctor': 'कृपया अपने डॉक्टर या फार्मासिस्ट से पुष्टि करें।',
      'next': 'आगे',
      'skip': 'छोड़ें',
      'get_started': 'शुरू करें',
      'try_demo': 'तुरंत डेमो आज़माएं (अम्मी प्रोफ़ाइल)',
      'continue_google': 'Google के साथ जारी रखें',
      'continue_guest': 'गेस्ट के रूप में जारी रखें',
      'choose_language': 'अपने परिवार की भाषा चुनें',
      'choose_language_sub':
          'हर सदस्य की अपनी पसंदीदा भाषा और आवाज़ हो सकती है।',
      'ob1_title': 'पर्ची या लैब रिपोर्ट स्कैन करें',
      'ob1_body':
          'हाथ से लिखी पर्ची या अंग्रेजी लैब रिपोर्ट की फोटो लें और सरल भाषा में समझें।',
      'ob2_title': 'डुप्लिकेट सॉल्ट पकड़ें और बचत करें',
      'ob2_body':
          'एलर्जी और समान सॉल्ट की स्वचालित जांच करें और किफायती विकल्प देखें।',
      'ob3_title': 'बिना इंटरनेट भी भरोसेमंद',
      'ob3_body':
          'सुबह, दोपहर और रात के रिमाइंडर सेट करें और Android पर ऑफ़लाइन Gemma AI इस्तेमाल करें।',
      'auth_title': 'आपके परिवार का सुरक्षित हेल्थ वॉल्ट',
      'auth_subtitle':
          'Android और Web पर सिंक करने के लिए साइन इन करें, या तुरंत डेमो आज़माएं।',
      'nav_home': 'होम',
      'nav_scan': 'स्कैन',
      'nav_tracker': 'ट्रैकर',
      'nav_assistant': 'सहायक',
      'nav_records': 'सेहत फ़ाइल',
      'nav_profile': 'प्रोफ़ाइल',
      'cloud_gemini': 'क्लाउड जेमिनी',
      'offline_gemma': 'ऑफ़लाइन गेम्मा',
      'todays_doses': 'आज की खुराकें',
      'quick_actions': 'त्वरित सेवाएं',
      'scan_parchi': 'पर्ची स्कैन करें',
      'scan_parchi_sub': 'दवा विवरण और बचत',
      'lab_report': 'लैब रिपोर्ट',
      'lab_report_sub': 'शुगर, CBC सरल भाषा में',
      'log_vitals': 'BP / शुगर लॉग',
      'log_vitals_sub': 'रीडिंग और ट्रेंड चार्ट',
      'sehat_assistant': 'सेहत सहायक',
      'sehat_assistant_sub': 'आवाज़, लक्षण और 1122',
      'find_care': 'नज़दीकी क्लिनिक',
      'find_care_sub': 'खुले अस्पताल और लैब',
      'total_pkr_saved': 'अनुमानित बचत (PKR)',
      'bara_text': 'बड़ा टेक्स्ट (बड़े अक्षर)',
      'bara_text_sub': 'बुज़ुर्गों के लिए स्पष्ट और बड़े अक्षर',
      'family_members': 'परिवार के सदस्य',
      'add_member': 'सदस्य जोड़ें',
      'allergies': 'ज्ञात एलर्जी',
      'conditions': 'पुरानी बीमारियां',
      'diet_guide_title': 'दैनिक आहार मार्गदर्शन',
      'diet_guide_sub':
          'डॉक्टर के इलाज के साथ पोषण सहायता — यह दवा का विकल्प नहीं है।',
      'offline_ai_title': 'ऑफ़लाइन AI (Gemma 3)',
      'offline_ai_sub':
          'बिना नेटवर्क Android सहायक के लिए हल्का मॉडल डाउनलोड करें।',
      'sign_out': 'साइन आउट',
      'subah': 'सुबह',
      'dopahar': 'दोपहर',
      'raat': 'रात',
      'taken': 'ली गई',
      'skip_dose': 'छोड़ी गई',
      'pending': 'बाकी',
      'emergency_1122': 'आपातकाल? 1122 पर कॉल करें',
    },
    'ur-Latn': {
      'app_name': 'Hecwa',
      'tagline': 'AI ke saath sehat ki hifazat',
      'splash_subtitle': 'Multilingual Family Health Agent',
      'disclaimer':
          'Yeh maloomat sirf rehnumai ke liye hain — hamesha mustanad doctor ya pharmacist se mashwara karein.',
      'confirm_doctor':
          'Barah-e-karam apne doctor ya pharmacist se tasdeeq karein.',
      'next': 'Aagay',
      'skip': 'Skip',
      'get_started': 'Shuru Karein',
      'try_demo': 'Fori Demo Azmayein (Ammi Profile)',
      'continue_google': 'Google ke saath Sign In',
      'continue_guest': 'Guest ke taur par jari rakhein',
      'choose_language': 'Apni Family ki Zubaan Chunein',
      'choose_language_sub':
          'Har family member apni alag zubaan aur awaaz rakh sakta hai.',
      'ob1_title': 'Koi Bhi Parchi ya Lab Report Scan Karein',
      'ob1_body':
          'Doctor ki likhi parchi ya English lab report ki photo lein aur aasan zubaan mein samjhein.',
      'ob2_title': 'Duplicate Salt Pakrein aur Paise Bachayein',
      'ob2_body':
          'Allergy aur aik hi salt ki do dawaiyon ka fori alert, aur saste Pakistani same-salt brands dekhein.',
      'ob3_title': 'Bina Internet Bhi Kaam Kare',
      'ob3_body':
          'Subah, Dopahar, Raat ke alarms lagayein aur Android par Offline Gemma AI istemal karein.',
      'auth_title': 'Aapki Family ka Mehfooz Health Vault',
      'auth_subtitle':
          'Android aur Web par sync karne ke liye sign in karein ya fori Ammi demo dekhein.',
      'nav_home': 'Home',
      'nav_scan': 'Scan',
      'nav_tracker': 'Tracker',
      'nav_assistant': 'Assistant',
      'nav_records': 'Sehat File',
      'nav_profile': 'Profile',
      'cloud_gemini': 'Cloud Gemini',
      'offline_gemma': 'Offline Gemma',
      'todays_doses': 'Aaj ki Khurakein',
      'quick_actions': 'Fori Sahuliyat',
      'scan_parchi': 'Parchi Scan Karein',
      'scan_parchi_sub': 'Dawai ki wazahat aur bachat',
      'lab_report': 'Lab Report',
      'lab_report_sub': 'Sugar, CBC aasan zubaan mein',
      'log_vitals': 'BP / Sugar Log',
      'log_vitals_sub': 'Readings aur graph dekhein',
      'sehat_assistant': 'Sehat Assistant',
      'sehat_assistant_sub': 'Awaaz, alamat aur 1122',
      'find_care': 'Qareebi Clinic',
      'find_care_sub': 'Khule hospital aur labs',
      'total_pkr_saved': 'Andazan Bachat (PKR)',
      'bara_text': 'Bara Text (Bari Likhai)',
      'bara_text_sub': 'Ammi aur Abbu ke liye wazeh aur bari likhai',
      'family_members': 'Family Profiles',
      'add_member': 'Naya Member',
      'allergies': 'Maloom Allergies',
      'conditions': 'Purani Bimariyan',
      'diet_guide_title': 'Rozana Diet Guide',
      'diet_guide_sub':
          'Doctor ke ilaaj ke saath ghizai madad — dawai ka mutabadil nahi.',
      'offline_ai_title': 'Offline Edge AI (Gemma 3)',
      'offline_ai_sub':
          'Bina signal Android par chalane ke liye model download karein.',
      'sign_out': 'Sign Out',
      'subah': 'Subah',
      'dopahar': 'Dopahar',
      'raat': 'Raat',
      'taken': 'Le li',
      'skip_dose': 'Chhor di',
      'pending': 'Baqi',
      'emergency_1122': 'Emergency? 1122 par call karein',
    },
  };
}
