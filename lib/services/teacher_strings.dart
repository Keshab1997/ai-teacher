import 'package:bangla_kit/bangla_kit.dart';

/// Bilingual (বাংলা / English) copy for the AI Teacher screens.
class TeacherStrings {
  const TeacherStrings({
    required this.isBangla,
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
    required this.navHome,
    required this.navMyStudy,
    required this.navPremium,
    required this.navSettings,
    required this.aiPaused,
    required this.seeAll,
    required this.heroPrompt,
    required this.welcome,
    required this.later,
    required this.madamWaiting,
    required this.madamWaitingSub,
    required this.startNoLogin,
    required this.alreadyHaveAccount,
    required this.hideEmail,
    required this.continueWithGoogle,
    required this.orEmail,
    required this.email,
    required this.password,
    required this.passwordHelper,
    required this.pleaseWait,
    required this.signInVerb,
    required this.createAccount,
    required this.newAccount,
    required this.signInLink,
    required this.forgotPassword,
    required this.guest,
    required this.signOut,
    required this.accountKeepsData,
    required this.quotaUnlimitedAll,
    required this.quotaUnlimitedScans,
    required this.quotaUnlimitedDoubts,
    required this.quotaNothingFree,
    required this.accountToUse,
    required this.appearance,
    required this.themeSystem,
    required this.themeLight,
    required this.themeDark,
    required this.banglaLanguage,
    required this.myAccount,
    required this.admin,
    required this.adminConsole,
    required this.dataAndTools,
    required this.backupRestore,
    required this.shareAppCard,
    required this.appTour,
    required this.appAndUpdates,
    required this.checkForUpdates,
    required this.rateAndFeedback,
    required this.privacyPolicy,
    required this.privacyAndData,
    required this.ready,
    required this.copyShareCaption,
    required this.unlockAdmin,
    required this.enterConsole,
    required this.unlockDevPasscode,
    required this.premiumActive,
    required this.monthly,
    required this.yearly,
    required this.save33,
    required this.continueLabel,
    required this.restorePurchases,
    required this.aiPausedTitle,
    required this.aiPausedBody,
    required this.gotIt,
    required this.understood,
    required this.freeLimitTitle,
    required this.freeLimitBody,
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

  // ── Navigation (app_shell) ────────────────────────────────────────────────
  final String navHome;
  final String navMyStudy;
  final String navPremium;
  final String navSettings;
  final String aiPaused;

  // ── Home ─────────────────────────────────────────────────────────────────
  final String seeAll;
  final String heroPrompt;

  // ── Auth ─────────────────────────────────────────────────────────────────
  final String welcome;
  final String later;
  final String madamWaiting;
  final String madamWaitingSub;
  final String startNoLogin;
  final String alreadyHaveAccount;
  final String hideEmail;
  final String continueWithGoogle;
  final String orEmail;
  final String email;
  final String password;
  final String passwordHelper;
  final String pleaseWait;
  final String signInVerb;
  final String createAccount;
  final String newAccount;
  final String signInLink;
  final String forgotPassword;
  final String guest;
  final String signOut;
  final String accountKeepsData;
  final String quotaUnlimitedAll;
  final String quotaUnlimitedScans;
  final String quotaUnlimitedDoubts;
  final String quotaNothingFree;
  final String accountToUse;

  // ── Settings ─────────────────────────────────────────────────────────────
  final String appearance;
  final String themeSystem;
  final String themeLight;
  final String themeDark;
  final String banglaLanguage;
  final String myAccount;
  final String admin;
  final String adminConsole;
  final String dataAndTools;
  final String backupRestore;
  final String shareAppCard;
  final String appTour;
  final String appAndUpdates;
  final String checkForUpdates;
  final String rateAndFeedback;
  final String privacyPolicy;
  final String privacyAndData;
  final String ready;
  final String copyShareCaption;

  // ── Admin gate ───────────────────────────────────────────────────────────
  final String unlockAdmin;
  final String enterConsole;
  final String unlockDevPasscode;

  // ── Paywall / AI-paused sheets ───────────────────────────────────────────
  final String premiumActive;
  final String monthly;
  final String yearly;
  final String save33;
  final String continueLabel;
  final String restorePurchases;
  final String aiPausedTitle;
  final String aiPausedBody;
  final String gotIt;
  final String understood;
  final String freeLimitTitle;
  final String freeLimitBody;

  /// "৩টি পাতা/দিন" / "3 pages/day" — interpolation has to live in the strings
  /// object, otherwise the number and its unit always agree in the wrong language.
  String pluralScans(int n) =>
      isBangla ? '${BanglaDigits.toBangla(n)}টি পাতা/দিন' : '$n pages/day';

  String pluralDoubts(int n) => isBangla
      ? '${BanglaDigits.toBangla(n)}টি প্রশ্ন/দিন'
      : '$n questions/day';

  String quotaBoth(String scansText, String doubtsText) => isBangla
      ? 'গেস্ট হিসেবেও $scansText ও $doubtsText ফ্রি। পরে যখন খুশি অ্যাকাউন্ট '
          'খুলতে পারবেন।'
      : 'Guests also get $scansText and $doubtsText. You can create an account '
          'whenever you like.';

  /// Which locale this bundle speaks, so interpolating helpers pick the right
  /// form. An explicit field rather than `identical(this, TeacherStrings.bn)`,
  /// because a bundle built anywhere else would silently get English grammar.
  final bool isBangla;

  static const TeacherStrings bn = TeacherStrings(
    isBangla: true,
    greeting: 'নমস্কার, পড়ুয়া',
    streakLabel: 'দিনের streak',
    scanPage: 'পাতা স্ক্যান',
    openPdf: 'PDF খুলুন',
    welcomeVideo: 'স্বাগতম ভিডিও',
    subjects: <String>['বিজ্ঞান', 'ইংরেজি', 'বাংলা', 'ইতিহাস'],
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
    aiTeacher: 'দীপা সরকার',
    tryScanner: 'স্ক্যান করুন',
    pageWise: 'পৃষ্ঠা ধরে পড়া',
    notes: 'নোট',
    videoSoon: 'ভিডিও এখনো আপলোড হয়নি',
    navHome: 'হোম',
    navMyStudy: 'আমার পড়া',
    navPremium: 'প্রিমিয়াম',
    navSettings: 'সেটিংস',
    aiPaused: 'AI বন্ধ',
    seeAll: 'সব দেখুন',
    heroPrompt: 'পড়াটা সহজ করে দিই, চলো!',
    welcome: 'স্বাগতম',
    later: 'পরে',
    madamWaiting: 'ম্যাডাম অপেক্ষা করছেন',
    madamWaitingSub: 'বইয়ের পাতা তুলুন, বাংলায় বুঝে নিন',
    startNoLogin: 'শুরু করুন — লগইন ছাড়াই',
    alreadyHaveAccount: 'আগে থেকে অ্যাকাউন্ট আছে?',
    hideEmail: 'ইমেল লুকান',
    continueWithGoogle: 'Google দিয়ে চালিয়ে যান',
    orEmail: 'অথবা ইমেল',
    email: 'ইমেল',
    password: 'পাসওয়ার্ড',
    passwordHelper: 'কমপক্ষে ৬ অক্ষর',
    pleaseWait: 'একটু অপেক্ষা করুন…',
    signInVerb: 'সাইন ইন করুন',
    createAccount: 'অ্যাকাউন্ট খুলুন',
    newAccount: 'নতুন অ্যাকাউন্ট',
    signInLink: 'সাইন ইন',
    forgotPassword: 'পাসওয়ার্ড ভুলে গেছি',
    guest: 'গেস্ট',
    signOut: 'সাইন আউট',
    accountKeepsData:
        'অ্যাকাউন্ট খুললে আপনার পড়া ও প্ল্যান ফোন বদলালেও হারাবে না।',
    quotaUnlimitedAll:
        'গেস্ট হিসেবেও সব স্ক্যান ও প্রশ্ন ফ্রি। পরে যখন খুশি অ্যাকাউন্ট খুলতে পারবেন।',
    quotaUnlimitedScans: 'আনলিমিটেড পাতা',
    quotaUnlimitedDoubts: 'আনলিমিটেড প্রশ্ন',
    quotaNothingFree: 'অ্যাকাউন্ট খুললে সব ফিচার পাবেন।',
    accountToUse: 'অ্যাকাউন্ট খুললে সব ফিচার পাবেন।',
    appearance: 'দেখতে কেমন হবে',
    themeSystem: 'সিস্টেম',
    themeLight: 'লাইট',
    themeDark: 'ডার্ক',
    banglaLanguage: 'বাংলা ভাষা',
    myAccount: 'আমার অ্যাকাউন্ট',
    admin: 'অ্যাডমিন',
    adminConsole: 'অ্যাডমিন কনসোল',
    dataAndTools: 'ডেটা ও টুলস',
    backupRestore: 'ব্যাকআপ ও রিস্টোর',
    shareAppCard: 'অ্যাপ শেয়ার কার্ড',
    appTour: 'অ্যাপ পরিচিতি',
    appAndUpdates: 'অ্যাপ ও আপডেট',
    checkForUpdates: 'আপডেট চেক করুন',
    rateAndFeedback: 'রেটিং ও মতামত',
    privacyPolicy: 'গোপনীয়তা নীতি',
    privacyAndData: 'প্রাইভেসি ও ডেটা নিয়ন্ত্রণ',
    ready: 'রেডিমেড',
    copyShareCaption: 'ক্যাপশন কপি করুন',
    unlockAdmin: 'আনলক করুন',
    enterConsole: 'কনসোলে ঢুকুন',
    unlockDevPasscode: 'আনলক করুন',
    premiumActive: 'প্রিমিয়াম চালু',
    monthly: 'মাসিক',
    yearly: 'বার্ষিক',
    save33: '৩৩% সস্তা',
    continueLabel: 'প্রিমিয়াম নিন',
    restorePurchases: 'কেনা প্রিমিয়াম ফিরিয়ে আনুন',
    aiPausedTitle: 'AI এখন বন্ধ আছে',
    aiPausedBody: 'ম্যাডাম এখন একটু বিশ্রামে আছেন। একটু পরে আবার চেষ্টা করুন।',
    gotIt: 'ঠিক আছে',
    understood: 'বুঝেছি',
    freeLimitTitle: 'আজকের ফ্রি সীমা শেষ',
    freeLimitBody: 'আগামীকাল আবার ফ্রি স্ক্যান পাবেন।',
  );

  static const TeacherStrings en = TeacherStrings(
    isBangla: false,
    greeting: 'Hello, student',
    streakLabel: 'day streak',
    scanPage: 'Scan a page',
    openPdf: 'Open PDF',
    welcomeVideo: 'Welcome video',
    subjects: <String>['Science', 'English', 'Bengali', 'History'],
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
    aiTeacher: 'Deepa Sarkar',
    tryScanner: 'Scan a page',
    pageWise: 'Page-wise study',
    notes: 'Notes',
    videoSoon: 'The video has not been uploaded yet',
    navHome: 'Home',
    navMyStudy: 'My study',
    navPremium: 'Premium',
    navSettings: 'Settings',
    aiPaused: 'AI paused',
    seeAll: 'See all',
    heroPrompt: 'Let me make it easy!',
    welcome: 'Welcome',
    later: 'Later',
    madamWaiting: 'Madam is waiting for you',
    madamWaitingSub: 'Snap a textbook page, understand it in seconds',
    startNoLogin: 'Start now — no login',
    alreadyHaveAccount: 'Already have an account?',
    hideEmail: 'Hide email',
    continueWithGoogle: 'Continue with Google',
    orEmail: 'or email',
    email: 'Email',
    password: 'Password',
    passwordHelper: 'At least 6 characters',
    pleaseWait: 'Please wait…',
    signInVerb: 'Sign in',
    createAccount: 'Create account',
    newAccount: 'Create account',
    signInLink: 'Sign in',
    forgotPassword: 'Forgot password?',
    guest: 'Guest',
    signOut: 'Sign out',
    accountKeepsData:
        'An account keeps your pages and plan with you, even on a new phone.',
    quotaUnlimitedAll:
        'Guests get unlimited scans and questions for now. You can create an '
        'account whenever you like.',
    quotaUnlimitedScans: 'unlimited pages',
    quotaUnlimitedDoubts: 'unlimited questions',
    quotaNothingFree: 'Create an account to use the app.',
    accountToUse: 'Create an account to use the app.',
    appearance: 'Appearance',
    themeSystem: 'System',
    themeLight: 'Light',
    themeDark: 'Dark',
    banglaLanguage: 'Bangla Language (বাংলা)',
    myAccount: 'My account',
    admin: 'Admin',
    adminConsole: 'Admin console',
    dataAndTools: 'Data & Tools',
    backupRestore: 'Backup & Restore',
    shareAppCard: 'Share App Card',
    appTour: 'App Tour',
    appAndUpdates: 'App & Updates',
    checkForUpdates: 'Check for updates',
    rateAndFeedback: 'Rate & Feedback',
    privacyPolicy: 'Privacy Policy',
    privacyAndData: 'Privacy & Data Control',
    ready: 'READY',
    copyShareCaption: 'Copy Share Caption',
    unlockAdmin: 'Unlock admin',
    enterConsole: 'Enter console',
    unlockDevPasscode: 'Unlock with dev passcode',
    premiumActive: 'Premium active',
    monthly: 'Monthly',
    yearly: 'Yearly',
    save33: 'Save 33%',
    continueLabel: 'Continue',
    restorePurchases: 'Restore purchases',
    aiPausedTitle: 'AI is paused',
    aiPausedBody: 'Madam is resting for a moment. Please try again shortly.',
    gotIt: 'Got it',
    understood: 'Got it',
    freeLimitTitle: "That's today's free limit",
    freeLimitBody: 'You get a fresh set of free scans tomorrow.',
  );
}
