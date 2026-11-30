import 'package:flutter/foundation.dart';

/// One supported language in which Deepa Madam can explain textbook pages,
/// generate homework, answer memory doubts, and speak via TTS / voice input —
/// completely independent of the app's UI language (`en` / `bn`).
@immutable
class AiLanguageOption {
  const AiLanguageOption({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.banglaName,
    required this.promptLanguageName,
    required this.ttsLocale,
    required this.regionLabelEn,
    required this.regionLabelBn,
  });

  /// `'auto'` follows the app UI language; otherwise ISO-639-1 code.
  final String code;
  final String nativeName;
  final String englishName;
  final String banglaName;

  /// Explicit language label injected into AI system & user instructions.
  final String promptLanguageName;

  /// BCP-47 locale passed to `flutter_tts` and `speech_to_text`.
  final String ttsLocale;
  final String regionLabelEn;
  final String regionLabelBn;

  String displayLabel({required bool isBangla}) {
    if (code == 'auto') {
      return isBangla ? banglaName : englishName;
    }
    final localized = isBangla ? banglaName : englishName;
    if (nativeName == localized) return nativeName;
    return '$nativeName · $localized';
  }
}

/// Catalog of global & regional AI teaching languages for worldwide launch.
class AiLanguages {
  const AiLanguages._();

  static const String autoCode = 'auto';

  static const AiLanguageOption autoOption = AiLanguageOption(
    code: autoCode,
    nativeName: 'Auto',
    englishName: 'Match App UI',
    banglaName: 'অ্যাপের ভাষার সাথে মিলিয়ে',
    promptLanguageName: 'English',
    ttsLocale: 'en-IN',
    regionLabelEn: 'Automatic',
    regionLabelBn: 'স্বয়ংক্রিয়',
  );

  static const List<AiLanguageOption> supported = <AiLanguageOption>[
    autoOption,
    AiLanguageOption(
      code: 'bn',
      nativeName: 'বাংলা',
      englishName: 'Bengali',
      banglaName: 'বাংলা',
      promptLanguageName: 'Bengali (বাংলা)',
      ttsLocale: 'bn-IN',
      regionLabelEn: 'India & Bangladesh',
      regionLabelBn: 'ভারত ও বাংলাদেশ',
    ),
    AiLanguageOption(
      code: 'en',
      nativeName: 'English',
      englishName: 'English',
      banglaName: 'ইংরেজি',
      promptLanguageName: 'English',
      ttsLocale: 'en-IN',
      regionLabelEn: 'Global',
      regionLabelBn: 'আন্তর্জাতিক',
    ),
    AiLanguageOption(
      code: 'hi',
      nativeName: 'हिन्दी',
      englishName: 'Hindi',
      banglaName: 'হিন্দি',
      promptLanguageName: 'Hindi (हिन्दी)',
      ttsLocale: 'hi-IN',
      regionLabelEn: 'India',
      regionLabelBn: 'ভারত',
    ),
    AiLanguageOption(
      code: 'ta',
      nativeName: 'தமிழ்',
      englishName: 'Tamil',
      banglaName: 'তামিল',
      promptLanguageName: 'Tamil (தமிழ்)',
      ttsLocale: 'ta-IN',
      regionLabelEn: 'India, Sri Lanka & Singapore',
      regionLabelBn: 'ভারত, শ্রীলঙ্কা ও সিঙ্গাপুর',
    ),
    AiLanguageOption(
      code: 'te',
      nativeName: 'తెలుగు',
      englishName: 'Telugu',
      banglaName: 'তেলুগু',
      promptLanguageName: 'Telugu (తెలుగు)',
      ttsLocale: 'te-IN',
      regionLabelEn: 'India',
      regionLabelBn: 'ভারত',
    ),
    AiLanguageOption(
      code: 'mr',
      nativeName: 'मराठी',
      englishName: 'Marathi',
      banglaName: 'মারাঠি',
      promptLanguageName: 'Marathi (मराठी)',
      ttsLocale: 'mr-IN',
      regionLabelEn: 'India',
      regionLabelBn: 'ভারত',
    ),
    AiLanguageOption(
      code: 'gu',
      nativeName: 'ગુજરાતી',
      englishName: 'Gujarati',
      banglaName: 'গুজরাটি',
      promptLanguageName: 'Gujarati (ગુજરાતી)',
      ttsLocale: 'gu-IN',
      regionLabelEn: 'India',
      regionLabelBn: 'ভারত',
    ),
    AiLanguageOption(
      code: 'ur',
      nativeName: 'اردو',
      englishName: 'Urdu',
      banglaName: 'উর্দু',
      promptLanguageName: 'Urdu (اردو)',
      ttsLocale: 'ur-PK',
      regionLabelEn: 'South Asia & Middle East',
      regionLabelBn: 'দক্ষিণ এশিয়া ও মধ্যপ্রাচ্য',
    ),
    AiLanguageOption(
      code: 'ar',
      nativeName: 'العربية',
      englishName: 'Arabic',
      banglaName: 'আরবি',
      promptLanguageName: 'Arabic (العربية)',
      ttsLocale: 'ar-SA',
      regionLabelEn: 'Middle East & North Africa',
      regionLabelBn: 'মধ্যপ্রাচ্য ও উত্তর আফ্রিকা',
    ),
    AiLanguageOption(
      code: 'es',
      nativeName: 'Español',
      englishName: 'Spanish',
      banglaName: 'স্প্যানিশ',
      promptLanguageName: 'Spanish (Español)',
      ttsLocale: 'es-ES',
      regionLabelEn: 'Latin America & Spain',
      regionLabelBn: 'লাতিন আমেরিকা ও স্পেন',
    ),
    AiLanguageOption(
      code: 'pt',
      nativeName: 'Português',
      englishName: 'Portuguese',
      banglaName: 'পর্তুগিজ',
      promptLanguageName: 'Portuguese (Português)',
      ttsLocale: 'pt-BR',
      regionLabelEn: 'Brazil & Portugal',
      regionLabelBn: 'ব্রাজিল ও পর্তুগাল',
    ),
    AiLanguageOption(
      code: 'id',
      nativeName: 'Bahasa Indonesia',
      englishName: 'Indonesian',
      banglaName: 'ইন্দোনেশিয়ান',
      promptLanguageName: 'Indonesian (Bahasa Indonesia)',
      ttsLocale: 'id-ID',
      regionLabelEn: 'Southeast Asia',
      regionLabelBn: 'দক্ষিণ-পূর্ব এশিয়া',
    ),
    AiLanguageOption(
      code: 'fr',
      nativeName: 'Français',
      englishName: 'French',
      banglaName: 'ফরাসি',
      promptLanguageName: 'French (Français)',
      ttsLocale: 'fr-FR',
      regionLabelEn: 'Europe & Africa',
      regionLabelBn: 'ইউরোপ ও আফ্রিকা',
    ),
  ];

  /// Quick chips surfaced directly on ProfileScreen before opening full sheet.
  static const List<String> quickChipCodes = <String>[
    'auto',
    'bn',
    'en',
    'hi',
    'es',
    'ar',
  ];

  static AiLanguageOption byCode(String? rawCode) {
    final normalized = (rawCode ?? autoCode).trim().toLowerCase();
    for (final item in supported) {
      if (item.code == normalized) return item;
    }
    return autoOption;
  }

  /// Resolves `'auto'` against [uiIsBangla]; explicit language codes always win.
  static AiLanguageOption resolve(
    String? selectedCode, {
    required bool uiIsBangla,
  }) {
    final picked = byCode(selectedCode);
    if (picked.code == autoCode) {
      return byCode(uiIsBangla ? 'bn' : 'en');
    }
    return picked;
  }

  static String promptNameFor(String languageCode) {
    final resolved = byCode(languageCode);
    if (resolved.code == autoCode) return 'English';
    return resolved.promptLanguageName;
  }

  /// Picks the best TTS BCP-47 locale for [text]: script detection wins when an
  /// Indic/Arabic script is unambiguously present; otherwise uses the student's
  /// selected AI language locale.
  static String detectSpeechLocale(
    String text, {
    required String fallbackLanguageCode,
  }) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(text)) return 'bn-IN';
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) return 'ta-IN';
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(text)) return 'te-IN';
    if (RegExp(r'[\u0A80-\u0AFF]').hasMatch(text)) return 'gu-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(text)) {
      return fallbackLanguageCode == 'mr' ? 'mr-IN' : 'hi-IN';
    }
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
      return fallbackLanguageCode == 'ur' ? 'ur-PK' : 'ar-SA';
    }
    final fallback = byCode(fallbackLanguageCode);
    return fallback.code == autoCode ? 'en-IN' : fallback.ttsLocale;
  }

  /// Instant zero-token greeting shown once Deepa Madam has read the page
  /// context, asking the student what they would like to learn from the page
  /// rather than burning output tokens on an unprompted full-page essay.
  static String contextReadyGreeting({
    required String languageCode,
    required String subject,
    String topic = '',
  }) {
    final String code = languageCode.trim().toLowerCase();
    final String cleanTopic = topic.trim();
    final String cleanSubject = subject.trim();
    final String label = cleanTopic.isNotEmpty
        ? cleanTopic
        : (cleanSubject.isNotEmpty ? cleanSubject : 'this lesson');
    return switch (code) {
      'bn' =>
        'আমি **$label** পাতাটির বিষয়বস্তু পড়ে নিয়েছি! বলো, এখান থেকে তুমি কী জানতে বা বুঝতে চাও?\n\n'
            'নিজের প্রশ্ন লেখো বা ভয়েসে বলো—আর পুরো পাতা বুঝতে চাইলে নিচের **পুরো পাতা বোঝাও** বাটনে ট্যাপ করো।',
      'hi' =>
        'मैंने **$label** वाले पन्ने को पढ़ लिया है! बताओ, इस पन्ने से तुम क्या समझना या पूछना चाहते हो?\n\n'
            'नीचे अपना सवाल लिखो या बोलो, या पूरा पन्ना समझने के लिए नीचे दिए बटन पर टैप करो।',
      'ta' =>
        'நான் **$label** பக்கத்தைப் படித்துவிட்டேன்! এই பக்கத்திலிருந்து நீங்கள் என்ன தெரிந்துகொள்ள விரும்புகிறீர்கள் என்று சொல்லுங்கள்.',
      'te' =>
        'నేను **$label** పేజీని చదివాను! ఈ పేజీ నుండి మీరు ఏమి తెలుసుకోవాలనుకుంటున్నారో చెప్పండి.',
      'mr' =>
        'मी **$label** हे पान वाचले आहे! या पानातील कोणता भाग समजून घ्यायचा आहे ते सांगा.',
      'gu' =>
        'મેં **$label** પાનું વાંચી લીધું છે! આ પાનામાંથી તમારે શું સમજવું છે તે જણાવો.',
      'ur' =>
        'میں نے **$label** صفحہ پڑھ لیا ہے! بتائیں، آپ اس صفحے سے کیا سمجھنا یا پوچھنا چاہتے ہیں؟',
      'ar' =>
        'لقد قرأت صفحة **$label**! أخبرني، ماذا تود أن تفهم أو تسأل عنه في هذه الصفحة؟',
      'es' =>
        '¡Ya leí la página sobre **$label**! Dime, ¿qué te gustaría saber o entender de esta página?',
      'pt' =>
        'Já li a página sobre **$label**! Diga-me, o que você gostaria de entender ou perguntar sobre ela?',
      'id' =>
        'Saya sudah membaca halaman tentang **$label**! Katakan, bagian mana yang ingin kamu pahami atau tanyakan?',
      'fr' =>
        'J’ai lu la page sur **$label** ! Dis-moi, qu’aimerais-tu comprendre ou demander sur cette page ?',
      _ =>
        'I have read your **$label** page and have the context ready! What would you like to know or understand from this page?\n\n'
            'Ask any specific question below, or tap **Explain full page** if you want the whole lesson explained.',
    };
  }
}
