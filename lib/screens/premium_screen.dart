import 'dart:async';

import 'package:flutter/material.dart';

import '../app_config.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';

/// The paywall from the design board: 3D madam with the golden key, two plans,
/// benefit list, Play Billing purchase and restore.
class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key, this.embedded = false});

  /// True when shown as a tab inside [AppShell] (no back button).
  final bool embedded;

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends State<PremiumScreen> {
  bool _busy = false;
  String _selectedPlan = AppConfig.planYearly;

  Future<void> _buy() async {
    final services = TeacherScope.of(context);
    setState(() => _busy = true);
    final bool ok = await services.entitlement.purchase(_selectedPlan);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (services.isBangla
                  ? 'প্রিমিয়াম চালু হয়েছে!'
                  : 'Premium unlocked!')
              : (services.isBangla
                  ? 'পেমেন্ট সম্পন্ন হয়নি। আবার চেষ্টা করুন।'
                  : 'Purchase did not complete. Please retry.'),
        ),
      ),
    );
  }

  Future<void> _restore() async {
    final services = TeacherScope.of(context);
    setState(() => _busy = true);
    final bool ok = await services.entitlement.restore();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (services.isBangla
                  ? 'কেনা প্রিমিয়াম ফিরে এসেছে'
                  : 'Purchases restored')
              : (services.isBangla
                  ? 'কোনো সক্রিয় কেনাকাটা পাওয়া যায়নি'
                  : 'No active purchase found'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final bool bn = services.isBangla;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(strings.premium),
      ),
      body: ListenableBuilder(
        listenable: services.entitlement,
        builder: (BuildContext context, Widget? _) {
          final bool premium = services.entitlement.isPremium;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 110),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(
                    colors: <Color>[AppColors.indigoDeep, AppColors.plum],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    Text(
                      premium
                          ? (bn ? 'প্রিমিয়াম চালু' : 'Premium active')
                          : strings.goPremium,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const MadamImage(pose: MadamPose.keys, height: 190),
                    Text(
                      strings.upgradeBody,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.86),
                        height: 1.45,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (!premium)
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _PlanCard(
                        title: bn ? 'মাসিক' : 'Monthly',
                        price: AppConfig.priceMonthly,
                        selected: _selectedPlan == AppConfig.planMonthly,
                        onTap: () => setState(
                          () => _selectedPlan = AppConfig.planMonthly,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _PlanCard(
                        title: bn ? 'বার্ষিক' : 'Yearly',
                        price: AppConfig.priceYearly,
                        badge: bn ? '৩৩% সস্তা' : 'Save 33%',
                        selected: _selectedPlan == AppConfig.planYearly,
                        onTap: () => setState(
                          () => _selectedPlan = AppConfig.planYearly,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 18),
              for (final String benefit in bn ? kProBenefitsBn : kProBenefitsEn)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.check_circle_rounded,
                          color: AppColors.mint, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          benefit,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              if (!premium)
                FilledButton(
                  onPressed: _busy ? null : () => unawaited(_buy()),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.marigold,
                    foregroundColor: AppColors.ink,
                  ),
                  child: Text(
                    _busy
                        ? (bn ? 'অপেক্ষা করুন…' : 'Please wait…')
                        : (bn ? 'প্রিমিয়াম নিন' : 'Continue'),
                  ),
                ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _busy ? null : () => unawaited(_restore()),
                child: Text(
                    bn ? 'কেনা প্রিমিয়াম ফিরিয়ে আনুন' : 'Restore purchases'),
              ),
              const SizedBox(height: 12),
              Text(
                bn
                    ? 'Google Play Billing দিয়ে নিরাপদ পেমেন্ট। যেকোনো সময় বাতিল করা যাবে।'
                    : 'Secure payment through Google Play Billing. Cancel anytime.',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.title,
    required this.price,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String price;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.indigo.withValues(alpha: 0.08)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? AppColors.indigo
                : Colors.black.withValues(alpha: 0.08),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: <Widget>[
            if (badge != null)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.marigold,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badge!,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            Text(title, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            Text(
              price,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      ),
    );
  }
}
