/// Bilingual (বাংলা / English) copy for the AI Teacher screens.
class TeacherStrings {
  const TeacherStrings({
    required this.greeting,
    required this.streakLabel,
    required this.scanPage,
    required this.openPdf,
    required this.welcomeVideo,
    required this.subjects,
    required this.explainSimpler,
    required this.showExample,
    required this.askDoubt,
    required this.doubtHint,
    required this.premium,
    required this.scanTitle,
    required this.camera,
    required this.gallery,
    required this.retake,
    required this.extracting,
    required this.madamThinking,
    required this.explanation,
    required this.readAloud,
    required this.saveNotes,
    required this.saved,
    required this.pdfTitle,
    required this.pickPdf,
    required this.pageOf,
    required this.explainThisPage,
    required this.noTextOnPage,
    required this.history,
    required this.emptyHistory,
    required this.goPremium,
    required this.upgradeTitle,
    required this.upgradeBody,
    required this.freeLeft,
    required this.quotaExceeded,
    required this.aiUnavailable,
    required this.retry,
    required this.cancel,
    required this.settings,
    required this.aiTeacher,
    required this.tryScanner,
    required this.pageWise,
    required this.notes,
    required this.videoSoon,
  });

  final String greeting;
  final String streakLabel;
  final String scanPage;
  final String openPdf;
  final String welcomeVideo;
  final List<String> subjects;
  final String explainSimpler;
  final String showExample;
  final String askDoubt;
  final String doubtHint;
  final String premium;
  final String scanTitle;
  final String camera;
  final String gallery;
  final String retake;
  final String extracting;
  final String madamThinking;
  final String explanation;
  final String readAloud;
  final String saveNotes;
  final String saved;
  final String pdfTitle;
  final String pickPdf;
  final String pageOf;
  final String explainThisPage;
  final String noTextOnPage;
  final String history;
  final String emptyHistory;
  final String goPremium;
  final String upgradeTitle;
  final String upgradeBody;
  final String freeLeft;
  final String quotaExceeded;
  final String aiUnavailable;
  final String retry;
  final String cancel;
  final String settings;
  final String aiTeacher;
  final String tryScanner;
  final String pageWise;
  final String notes;
  final String videoSoon;

  static const TeacherStrings bn = TeacherStrings(
    greeting: 'নমস্কার, পড়ুয়া',
    streakLabel: 'দিনের streak',
    scanPage: 'পাতা স্ক্যান',
    openPdf: 'PDF খুলুন',
    welcomeVideo: 'স্বাগতম ভিডিও',
    subjects: <String>['গণিত', 'বিজ্ঞান', 'ইংরেজি', 'ইতিহাস'],
    explainSimpler: 'আরও সহজে',
    showExample: 'উদাহরণ',
    askDoubt: 'প্রশ্ন করুন',
    doubtHint: 'এই প্রশ্নটা নিয়ে যা খুশি জিজ্ঞেস করুন…',
    premium: 'প্রিমিয়াম',
    scanTitle: 'বইয়ের পাতা স্ক্যান করুন',
    camera: 'ক্যামেরা',
    gallery: 'গ্যালারি',
    retake: 'আবার তুলুন',
    extracting: 'পাতা পড়া হচ্ছে…',
    madamThinking: 'ম্যাডাম ভাবছেন…',
    explanation: 'ম্যাডামের ব্যাখ্যা',
    readAloud: 'পড়ে শোনান',
    saveNotes: 'নোটে রাখুন',
    saved: 'নোটে রাখা হয়েছে',
    pdfTitle: 'PDF থেকে পড়া',
    pickPdf: 'PDF বেছে নিন',
    pageOf: 'পৃষ্ঠা',
    explainThisPage: 'এই পৃষ্ঠাটা বুঝিয়ে দিন',
    noTextOnPage:
        'এই পৃষ্ঠায় লেখা পাওয়া যায়নি (ছবি বা স্ক্যান করা পাতা হতে পারে)।',
    history: 'আমার পড়া',
    emptyHistory:
        'এখনো কিছু সংরক্ষণ করা হয়নি। একটা পাতা স্ক্যান করে শুরু করুন।',
    goPremium: 'প্রিমিয়াম নিন',
    upgradeTitle: 'সব লিমিট খুলে ফেলুন',
    upgradeBody:
        'আনলিমিটেড স্ক্যান, সব ক্লাসের page-wise পড়া, ভয়েসে প্রশ্ন — সব একসাথে।',
    freeLeft: 'আজ বাকি',
    quotaExceeded: 'আজকের ফ্রি সীমা শেষ। প্রিমিয়াম নিলে আনলিমিটেড।',
    aiUnavailable:
        'AI এখন উত্তর দিতে পারছে না। ইন্টারনেট দেখুন বা একটু পরে চেষ্টা করুন।',
    retry: 'আবার চেষ্টা',
    cancel: 'বন্ধ করুন',
    settings: 'সেটিংস',
    aiTeacher: 'AI ম্যাডাম',
    tryScanner: 'স্ক্যান করুন',
    pageWise: 'পৃষ্ঠা ধরে পড়া',
    notes: 'নোট',
    videoSoon: 'ভিডিও এখনো আপলোড হয়নি',
  );

  static const TeacherStrings en = TeacherStrings(
    greeting: 'Hello, student',
    streakLabel: 'day streak',
    scanPage: 'Scan a page',
    openPdf: 'Open PDF',
    welcomeVideo: 'Welcome video',
    subjects: <String>['Math', 'Science', 'English', 'History'],
    explainSimpler: 'Simpler',
    showExample: 'Example',
    askDoubt: 'Ask a doubt',
    doubtHint: 'Ask anything about this question…',
    premium: 'Premium',
    scanTitle: 'Scan a textbook page',
    camera: 'Camera',
    gallery: 'Gallery',
    retake: 'Retake',
    extracting: 'Reading the page…',
    madamThinking: 'Madam is thinking…',
    explanation: 'Madam explains',
    readAloud: 'Read aloud',
    saveNotes: 'Save to notes',
    saved: 'Saved to notes',
    pdfTitle: 'Study from a PDF',
    pickPdf: 'Pick a PDF',
    pageOf: 'Page',
    explainThisPage: 'Explain this page',
    noTextOnPage: 'No text found on this page (it may be a scanned image).',
    history: 'My study',
    emptyHistory: 'Nothing saved yet. Scan a page to begin.',
    goPremium: 'Go Premium',
    upgradeTitle: 'Unlock everything',
    upgradeBody:
        'Unlimited scans, page-wise study for every subject, voice doubts.',
    freeLeft: 'left today',
    quotaExceeded: 'Free limit reached for today. Premium makes it unlimited.',
    aiUnavailable:
        'The AI could not answer right now. Check the network and retry.',
    retry: 'Retry',
    cancel: 'Cancel',
    settings: 'Settings',
    aiTeacher: 'AI Madam',
    tryScanner: 'Scan a page',
    pageWise: 'Page-wise study',
    notes: 'Notes',
    videoSoon: 'The video has not been uploaded yet',
  );
}
