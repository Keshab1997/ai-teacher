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
