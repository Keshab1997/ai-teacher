import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';

import '../app_config.dart';

/// Domain-specific bilingual FAQs for AI Teacher combined with universal
/// offline-first items from `smart_help_faq_kit`.
List<FaqItem> buildTeacherFaqItems() => <FaqItem>[
      const FaqItem(
        id: 'scan_page_tips',
        categoryId: 'study',
        categoryEn: 'Studying',
        categoryBn: 'পড়াশোনা',
        questionEn: 'How do I get the clearest explanation from a book photo?',
        questionBn: 'বইয়ের পাতার ছবি থেকে সবচেয়ে ভালো ব্যাখ্যা কীভাবে পাব?',
        answerEn:
            'Hold the phone steady in good light so the full paragraph or math problem is sharp. On the Scan screen, switch to Document B&W mode when photographing dim or shadowed textbook pages before tapping Explain.',
        answerBn:
            'ভালো আলোতে ফোন স্থির রেখে পুরো অনুচ্ছেদ বা অঙ্ক পরিষ্কারভাবে তুলুন। পাতায় ছায়া বা কম আলো থাকলে Scan স্ক্রিনে Document B&W মোড বেছে নিয়ে তারপর বুঝে নাও চাপুন।',
        keywords: <String>[
          'scan',
          'camera',
          'photo',
          'document',
          'স্ক্যান',
          'ছবি'
        ],
      ),
      const FaqItem(
        id: 'pdf_page_wise',
        categoryId: 'study',
        categoryEn: 'Studying',
        categoryBn: 'পড়াশোনা',
        questionEn: 'Does importing a PDF upload the whole book?',
        questionBn: 'PDF খুললে কি পুরো বই সার্ভারে আপলোড হয়ে যায়?',
        answerEn:
            'No. PDFs open locally on your device. Only the single page you explicitly select and tap Explain on is sent to Deepa Madam.',
        answerBn:
            'না। PDF ফাইল আপনার ফোনেই খোলে। আপনি যে নির্দিষ্ট পাতাটি বেছে নিয়ে ব্যাখ্যা চান, শুধুমাত্র সেই পাতাটিই দীপা ম্যাডামের কাছে পাঠানো হয়।',
        keywords: <String>['pdf', 'upload', 'page', 'privacy', 'পাতা'],
      ),
      const FaqItem(
        id: 'save_vs_memory',
        categoryId: 'memory',
        categoryEn: 'Saved & Memory',
        categoryBn: 'সেভ ও মেমোরি',
        questionEn:
            'What is the difference between Saved Lessons and Deepa Memory?',
        questionBn: 'সেভ করা পাঠ আর Deepa Memory-এর পার্থক্য কী?',
        answerEn:
            'Saved Lessons keep only the conversations where you explicitly tap "Save lesson". Deepa Memory automatically logs short study summaries and homework attempts so you can ask recall questions later under Profile → Deepa Memory, and you can delete any memory item anytime.',
        answerBn:
            'চ্যাটে আপনি নিজে “পাঠ সেভ করো” চাপলে সেটি সেভ করা পাঠে থাকে। আর Deepa Memory স্বয়ংক্রিয়ভাবে পড়া ও হোমওয়ার্কের সংক্ষিপ্ত নোট রাখে যাতে পরে Profile → Deepa Memory থেকে প্রশ্ন করতে পারেন—চাইলে যেকোনো মেমোরি মুছেও ফেলতে পারবেন।',
        keywords: <String>['save', 'saved', 'memory', 'deepa', 'মেমোরি', 'সেভ'],
      ),
      const FaqItem(
        id: 'free_limits_premium',
        categoryId: 'account',
        categoryEn: 'Account & Plan',
        categoryBn: 'অ্যাকাউন্ট ও প্ল্যান',
        questionEn: 'How do daily free limits and Premium work?',
        questionBn: 'প্রতিদিনের ফ্রি সীমা এবং Premium কীভাবে কাজ করে?',
        answerEn:
            'Every student gets free daily page scans and follow-up doubts that reset each day, while browsing saved lessons and reading previews are always free. Upgrading to AI Teacher Premium (or redeeming a promo code) unlocks unlimited scans, doubts, and homework.',
        answerBn:
            'প্রতিদিন নির্দিষ্ট সংখ্যক পাতা স্ক্যান ও প্রশ্ন ফ্রি পাওয়া যায় এবং পরের দিন তা আবার রিসেট হয়; সেভ করা পাঠ পড়া সবসময় ফ্রি। Premium নিলে আনলিমিটেড স্ক্যান, প্রশ্ন ও হোমওয়ার্ক পাওয়া যায়।',
        keywords: <String>[
          'free',
          'limit',
          'quota',
          'premium',
          'ফ্রি',
          'প্রিমিয়াম'
        ],
      ),
      const FaqItem(
        id: 'vault_backup_restore',
        categoryId: 'account',
        categoryEn: 'Account & Plan',
        categoryBn: 'অ্যাকাউন্ট ও প্ল্যান',
        questionEn: 'What is included in Encrypted Backup & Restore?',
        questionBn: 'এনক্রিপ্টেড ব্যাকআপ ও রিস্টোরে কী কী থাকে?',
        answerEn:
            'Settings → Backup & Restore exports your saved lessons, homework, Deepa Memory, and app preferences into a password-encrypted JSON payload for the current account or device.',
        answerBn:
            'Settings → Backup & Restore থেকে বর্তমান অ্যাকাউন্ট বা ডিভাইসের সেভ করা পাঠ, হোমওয়ার্ক, Deepa Memory ও সেটিংস পাসওয়ার্ড-এনক্রিপ্টেড JSON হিসেবে ব্যাকআপ ও রিস্টোর করা যায়।',
        keywords: <String>['backup', 'restore', 'json', 'ব্যাকআপ', 'রিস্টোর'],
      ),
      const FaqItem(
        id: 'delete_account_data',
        categoryId: 'account',
        categoryEn: 'Account & Plan',
        categoryBn: 'অ্যাকাউন্ট ও প্ল্যান',
        questionEn: 'How do I delete my account or clear local device data?',
        questionBn: 'কীভাবে অ্যাকাউন্ট বা ফোনের লোকাল ডেটা মুছে ফেলব?',
        answerEn:
            'Open Settings → My Account to either clear only this device cache or permanently delete your cloud account and synced study records (type DELETE to confirm). Active Google Play subscriptions must be cancelled separately in Google Play.',
        answerBn:
            'Settings → My Account থেকে শুধু ফোনের লোকাল ডেটা মুছতে পারেন অথবা DELETE লিখে ক্লাউড অ্যাকাউন্ট ও সিঙ্ক হওয়া সব ডেটা স্থায়ীভাবে মুছে ফেলতে পারেন। Google Play সাবস্ক্রিপশন থাকলে তা Google Play থেকে আলাদাভাবে বাতিল করতে হবে।',
        keywords: <String>[
          'delete',
          'account',
          'privacy',
          'ডিলিট',
          'অ্যাকাউন্ট'
        ],
      ),
      ...FaqPresets.universalItems(),
    ];

/// Builds the support contact configuration wired to [AppConfig.supportEmail].
SupportContactConfig buildTeacherSupportConfig({
  String appVersion = '1.0.0',
  Future<bool> Function(Uri uri)? onLaunchUri,
}) =>
    SupportContactConfig(
      appName: AppConfig.appName,
      appVersion: appVersion,
      supportEmail: AppConfig.supportEmail,
      onLaunchUri: onLaunchUri ?? (Uri uri) => launchPulseUrl(uri.toString()),
    );
