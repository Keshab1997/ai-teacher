import 'package:flutter/material.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

import '../app_config.dart';
import '../screens/premium_screen.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';

const List<ProPlanSpec> kProPlans = <ProPlanSpec>[
  ProPlanSpec(
    id: AppConfig.planMonthly,
    titleEn: 'Monthly',
    titleBn: 'মাসিক',
    priceText: AppConfig.priceMonthly,
  ),
  ProPlanSpec(
    id: AppConfig.planYearly,
    titleEn: 'Yearly',
    titleBn: 'বার্ষিক',
    priceText: AppConfig.priceYearly,
    badgeEn: 'Best value · save 33%',
    badgeBn: 'সেরা দাম · ৩৩% সস্তা',
  ),
];

const List<String> kProBenefitsEn = <String>[
  'Unlimited page scans',
  'Every subject, page-wise study',
  'Voice doubts with Madam',
  'Downloadable notes',
];

const List<String> kProBenefitsBn = <String>[
  'আনলিমিটেড পাতা স্ক্যান',
  'সব বিষয়, পৃষ্ঠা ধরে পড়া',
  'ম্যাডামের সাথে ভয়েসে প্রশ্ন',
  'নোট ডাউনলোড',
];

/// Opens the "AI is paused" sheet when an admin has flipped `ai_enabled` off.
///
/// Deliberately **not** an upgrade prompt: the student did not run out of quota,
/// so offering them a purchase would be a lie. It shows the admin's own notice
/// when one is written, and nothing that costs money.
Future<void> showAiPausedSheet(BuildContext context) async {
  final services = TeacherScope.of(context);
  final bool bn = services.isBangla;
  final String notice = services.remoteConfig.aiNotice;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.pause_circle_outline_rounded,
                    color: AppColors.coral, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    bn ? 'AI এখন বন্ধ আছে' : 'AI is paused',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              notice.isNotEmpty
                  ? notice
                  : (bn
                      ? 'ম্যাডাম এখন একটু বিশ্রামে আছেন। একটু পরে আবার চেষ্টা করুন।'
                      : 'Madam is resting for a moment. Please try again shortly.'),
              style: const TextStyle(
                fontSize: 15,
                height: 1.45,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: Text(bn ? 'ঠিক আছে' : 'Got it'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the full premium screen (the design-board paywall).
Future<void> openPremium(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (BuildContext _) => const PremiumScreen()),
  );
}

/// Quick bottom-sheet upgrade prompt used from feature locks.
Future<void> showUpgradeSheet(BuildContext context, {String? reason}) {
  final services = TeacherScope.of(context);
  final bool bn = services.isBangla;
  // Sheets launches free-first: `premium_enabled` and `paywall_enabled` are off
  // by default, so a student who hits a free limit is told what happened instead
  // of being sold something that is not for sale yet. Flip both in the console
  // and this becomes the real paywall again — no release needed.
  if (!services.remoteConfig.paywallEnabled) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                bn ? 'আজকের ফ্রি সীমা শেষ' : "That's today's free limit",
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                reason ??
                    (bn
                        ? 'আগামীকাল আবার ফ্রি স্ক্যান পাবেন।'
                        : 'You get a fresh set of free scans tomorrow.'),
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(bn ? 'বুঝেছি' : 'Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  return SmartPaywallSheet.show(
    context,
    controller: services.entitlement.paywall,
    plans: kProPlans,
    benefitsEn: kProBenefitsEn,
    benefitsBn: kProBenefitsBn,
    strings: bn ? const PaywallStrings.bn() : const PaywallStrings.en(),
  );
}

/// Small lock chip shown next to premium-only affordances.
class PremiumLockBadge extends StatelessWidget {
  const PremiumLockBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.marigold.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(30),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.lock_rounded, size: 12, color: AppColors.ink),
          SizedBox(width: 4),
          Text(
            'PRO',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}
