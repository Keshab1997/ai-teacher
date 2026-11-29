import 'dart:async';

import 'package:flutter/material.dart';

import '../app_config.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';

/// Studio-styled paywall screen featuring Madam with the golden key,
/// plan cards, benefit highlights, promo code redemption, Play Billing
/// purchase and restore.
class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key, this.embedded = false});

  /// True when shown as a tab inside [AppShell] (no back button).
  final bool embedded;

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends State<PremiumScreen> {
  static const List<({IconData icon, Color color})> _benefitIcons =
      <({IconData icon, Color color})>[
    (icon: Icons.document_scanner_rounded, color: AppColors.indigo),
    (icon: Icons.menu_book_rounded, color: AppColors.mint),
    (icon: Icons.record_voice_over_rounded, color: AppColors.plum),
    (icon: Icons.download_done_rounded, color: AppColors.marigoldDeep),
  ];

  final TextEditingController _promoCtrl = TextEditingController();
  bool _busy = false;
  bool _showPromo = false;
  String _selectedPlan = AppConfig.planYearly;

  @override
  void dispose() {
    _promoCtrl.dispose();
    super.dispose();
  }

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

  Future<void> _applyPromo() async {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final code = _promoCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() => _busy = true);
    final bool redeemed =
        await services.entitlement.paywall.redeemPromoCode(code);
    if (redeemed) {
      await services.entitlement.refreshServerGate();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final bool unlocked = redeemed && services.entitlement.isPremium;
    if (unlocked) {
      _promoCtrl.clear();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          unlocked
              ? (bn ? 'প্রোমো কোড চালু হয়েছে!' : 'Promo code unlocked!')
              : (bn
                  ? 'কোডটি সঠিক নয় বা সক্রিয় করা যায়নি।'
                  : 'Invalid or unavailable promo code.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final bool bn = services.isBangla;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final List<String> benefits = bn ? kProBenefitsBn : kProBenefitsEn;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(strings.premium),
      ),
      body: StudyPageBackground(
        child: ListenableBuilder(
          listenable: services.entitlement,
          builder: (BuildContext context, Widget? _) {
            final bool premium = services.entitlement.isPremium;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
              children: <Widget>[
                StudyHeroBanner(
                  gradientColors: const <Color>[
                    AppColors.indigoDeep,
                    AppColors.plum,
                  ],
                  badge: premium
                      ? (bn ? 'প্রিমিয়াম সক্রিয়' : 'PRO ACTIVE')
                      : (bn ? 'AI Teacher প্রো' : 'AI TEACHER PRO'),
                  badgeIcon: Icons.workspace_premium_rounded,
                  title: premium ? strings.premiumActive : strings.goPremium,
                  subtitle: strings.upgradeBody,
                  trailing: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          AppColors.marigold,
                          AppColors.marigoldDeep,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Color(0xFF1F1606),
                      size: 26,
                    ),
                  ),
                  bottom: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: const MadamImage(
                        pose: MadamPose.keys,
                        height: 164,
                      ),
                    ),
                  ),
                ),
                if (!premium) ...<Widget>[
                  const SizedBox(height: 20),
                  StudySectionHeader(
                    title: bn ? 'প্ল্যান বেছে নাও' : 'Choose your plan',
                    subtitle: bn
                        ? 'বার্ষিক প্ল্যানে ৩৩% সাশ্রয়'
                        : 'Save 33% with the yearly study pass',
                    icon: Icons.auto_awesome_rounded,
                    accentColor: AppColors.marigoldDeep,
                  ),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: _PlanCard(
                            title: strings.monthly,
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
                            title: strings.yearly,
                            price: AppConfig.priceYearly,
                            badge: strings.save33,
                            selected: _selectedPlan == AppConfig.planYearly,
                            onTap: () => setState(
                              () => _selectedPlan = AppConfig.planYearly,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                StudySectionHeader(
                  title: bn ? 'প্রিমিয়ামে যা থাকছে' : 'Everything included',
                  icon: Icons.verified_rounded,
                  accentColor: AppColors.mint,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    children: List<Widget>.generate(benefits.length, (int i) {
                      final meta = _benefitIcons[i % _benefitIcons.length];
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: i == benefits.length - 1 ? 0 : 12,
                        ),
                        child: Row(
                          children: <Widget>[
                            StudyIconBadge(
                              icon: meta.icon,
                              color: meta.color,
                              size: 38,
                              iconSize: 19,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                benefits[i],
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.mint,
                              size: 18,
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 18),
                StudySurfaceCard(
                  accentColor: premium ? AppColors.mint : AppColors.marigold,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (!premium) ...<Widget>[
                        FilledButton.icon(
                          onPressed: _busy ? null : () => unawaited(_buy()),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.marigold,
                            foregroundColor: const Color(0xFF1F1606),
                          ),
                          icon: Icon(
                            _busy
                                ? Icons.hourglass_top_rounded
                                : Icons.workspace_premium_rounded,
                          ),
                          label: Text(
                            _busy ? strings.pleaseWait : strings.continueLabel,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => unawaited(_restore()),
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: Text(strings.restorePurchases),
                      ),
                      if (!premium) ...<Widget>[
                        const SizedBox(height: 6),
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _showPromo = !_showPromo),
                          icon: Icon(
                            _showPromo
                                ? Icons.expand_less_rounded
                                : Icons.confirmation_number_outlined,
                            size: 18,
                          ),
                          label: Text(
                            bn ? 'প্রোমো কোড আছে?' : 'Have a promo code?',
                          ),
                        ),
                        if (_showPromo) ...<Widget>[
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: TextField(
                                  controller: _promoCtrl,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => unawaited(_applyPromo()),
                                  decoration: InputDecoration(
                                    hintText:
                                        bn ? 'কোড লিখুন' : 'Enter promo code',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _busy
                                    ? null
                                    : () => unawaited(_applyPromo()),
                                child: Text(bn ? 'চালু' : 'Apply'),
                              ),
                            ],
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? AppColors.darkElevated
                              : AppColors.paperTint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                bn
                                    ? 'Google Play Billing দিয়ে নিরাপদ পেমেন্ট। যেকোনো সময় বাতিল করা যাবে।'
                                    : 'Secure payment through Google Play Billing. Cancel anytime.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final Color selectedBg = dark
        ? AppColors.indigo.withValues(alpha: 0.24)
        : AppColors.indigo.withValues(alpha: 0.08);
    final Color idleBg = dark ? AppColors.darkSurface : AppColors.paper;
    final Color borderColor = selected
        ? (dark ? const Color(0xFF9EA8FF) : AppColors.indigo)
        : (dark ? AppColors.darkBorder : AppColors.borderWarm);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? selectedBg : idleBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: borderColor,
              width: selected ? 2 : 1,
            ),
            boxShadow: dark
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color: AppColors.ink.withValues(alpha: 0.05),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (badge != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.marigold,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF1F1606),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  price,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected
                    ? (dark ? const Color(0xFF9EA8FF) : AppColors.indigo)
                    : cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
