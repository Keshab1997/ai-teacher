import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_config.dart';
import '../../models/remote_settings.dart';
import '../../services/admin_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_console_widgets.dart';
import 'admin_subscriptions_screen.dart';
import 'admin_usage_screen.dart';
import 'admin_users_screen.dart';

/// The admin console: everything Keshab needs in one place.
///
/// * **Overview** — live counters and AI Key Hub setup status.
/// * **Students** — every profile with plan + AI usage, manual grant/revoke.
/// * **Plans** — active/historical subscriptions, one-tap revoke.
/// * **Usage** — server-side AI ledger: daily chart, tokens, heaviest users.
/// * **API keys** — manage provider keys in the central AI Key Hub dashboard.
/// * **App config** — welcome video, notice banner, free-tier meters,
///   maintenance mode (saved locally, pushed to Supabase when configured).
/// * **Promo codes** — generate `AIT-XXXX-XXXX` codes + SHA-256 hashes.
/// * **Server** — what is configured, and the exact steps still missing.
class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key, this.initialTabIndex = 0, this.onLocked});

  /// Which tab is open first (0 Overview … 7 Server) — used by the screenshot
  /// harness and the `?admin=demo` link to land on a given tab.
  final int initialTabIndex;

  /// Called instead of `pop()` when this screen is the app's root route (the
  /// `?admin=demo` entry), so the owner can put the student app back.
  final VoidCallback? onLocked;

  void _lock(BuildContext context) {
    TeacherScope.of(context).admin.lock();
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      onLocked?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return DefaultTabController(
      length: 8,
      initialIndex: initialTabIndex.clamp(0, 7),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin console'),
          actions: <Widget>[
            IconButton(
              tooltip: 'Lock',
              onPressed: () => _lock(context),
              icon: const Icon(Icons.lock_outline_rounded),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: <Widget>[
              Tab(text: 'Overview'),
              Tab(text: 'Students'),
              Tab(text: 'Plans'),
              Tab(text: 'Usage'),
              Tab(text: 'API keys'),
              Tab(text: 'App config'),
              Tab(text: 'Promos'),
              Tab(text: 'Server'),
            ],
          ),
        ),
        body: Column(
          children: <Widget>[
            if (services.admin.isDemo)
              AdminDemoBanner(onExit: () => _lock(context)),
            const Expanded(
              child: TabBarView(
                children: <Widget>[
                  _OverviewTab(),
                  AdminUsersScreen(),
                  AdminSubscriptionsScreen(),
                  AdminUsageScreen(),
                  _KeysTab(),
                  _ConfigTab(),
                  _PromosTab(),
                  _ServerTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────────────────── Overview ────────────────────────────────────

class _OverviewTab extends StatelessWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.admin,
        services.entitlement,
        services.scans,
      ]),
      builder: (BuildContext context, Widget? _) {
        final snapshot = services.admin.snapshot(
          savedPages: services.scans.records.length,
          scansUsedToday: services.entitlement.scansUsedToday,
          doubtsUsedToday: services.entitlement.doubtsUsedToday,
          premiumActive: services.entitlement.isPremium,
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: <Widget>[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                _StatCard(
                  label: 'Saved pages',
                  value: '${snapshot.savedPages}',
                  icon: Icons.menu_book_rounded,
                ),
                _StatCard(
                  label: 'Scans today',
                  value: '${snapshot.scansUsedToday}',
                  icon: Icons.photo_camera_rounded,
                ),
                _StatCard(
                  label: 'Doubts today',
                  value: '${snapshot.doubtsUsedToday}',
                  icon: Icons.help_outline_rounded,
                ),
                _StatCard(
                  label: 'Plan',
                  value: snapshot.premiumActive ? 'Premium' : 'Free',
                  icon: Icons.workspace_premium_rounded,
                ),
                _StatCard(
                  label: 'AI Key Hub',
                  value: snapshot.aiHubConfigured ? 'Configured' : 'Setup',
                  icon: Icons.hub_rounded,
                  warn: !snapshot.aiHubConfigured,
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (!snapshot.aiHubConfigured)
              const _Banner(
                color: AppColors.marigold,
                icon: Icons.hub_outlined,
                title: 'AI Key Hub needs setup',
                body: 'Register AI Teacher in the Hub dashboard, then build '
                    'with AI_HUB_TOKEN. The app will use its server fallback '
                    'until the Hub token is configured.',
              ),
            const SizedBox(height: 8),
            Text('Central provider routing',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            const _EmptyNote(
              'Provider keys, failover, quotas and health are managed in the '
              'AI Key Hub dashboard. The app never stores provider API keys.',
            ),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.warn = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: warn ? AppColors.coral : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon,
              size: 18, color: warn ? AppColors.coral : AppColors.indigo),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

// ────────────────────────────── API keys ────────────────────────────────────

class _KeysTab extends StatelessWidget {
  const _KeysTab();

  @override
  Widget build(BuildContext context) {
    final bool configured = AppConfig.aiHubConfigured;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        _Banner(
          color: configured ? AppColors.mint : AppColors.marigold,
          icon: configured ? Icons.hub_rounded : Icons.hub_outlined,
          title: configured ? 'AI proxy configured' : 'Configure AI proxy',
          body: configured
              ? 'Requests use the authenticated teacher-ai server gate. Hub '
                  'credentials stay in Supabase secrets; check server health separately.'
              : 'Configure SUPABASE_URL and SUPABASE_ANON_KEY. Set '
                  'TEACHER_HUB_APP_ID and TEACHER_HUB_TOKEN only in Supabase secrets.',
        ),
        const SizedBox(height: 12),
        _AdminTile(
          icon: Icons.open_in_new_rounded,
          title: 'Open AI Key Hub dashboard',
          subtitle: 'Manage provider keys, failover, app quota and usage there',
          enabled: true,
          onTap: () async {
            await launchUrl(
              Uri.parse(AppConfig.aiHubDashboardUrl),
              mode: LaunchMode.externalApplication,
            );
          },
        ),
        const SizedBox(height: 12),
        const _EmptyNote(
          'For a new key, add it in the AI Key Hub dashboard under API Keys. '
          'Then add the connected app id “ai-teacher” and use its revocable '
          'app token as the AI_HUB_TOKEN build define. Never paste provider '
          'API keys into this app or commit the app token.',
        ),
      ],
    );
  }
}

// ────────────────────────────── App config ──────────────────────────────────

class _ConfigTab extends StatefulWidget {
  const _ConfigTab();

  @override
  State<_ConfigTab> createState() => _ConfigTabState();
}

class _ConfigTabState extends State<_ConfigTab> {
  late final TextEditingController _video;
  late final TextEditingController _noticeEn;
  late final TextEditingController _noticeBn;
  late final TextEditingController _scans;
  late final TextEditingController _doubts;
  late final TextEditingController _aiNoticeEn;
  late final TextEditingController _aiNoticeBn;
  late final TextEditingController _homeTitleEn;
  late final TextEditingController _homeTitleBn;
  late final TextEditingController _homeTaglineEn;
  late final TextEditingController _homeTaglineBn;
  late final TextEditingController _authTitleEn;
  late final TextEditingController _authTitleBn;
  late final TextEditingController _authSubtitleEn;
  late final TextEditingController _authSubtitleBn;
  late bool _maintenance;
  late bool _aiEnabled;
  late bool _premiumEnabled;
  late bool _paywallEnabled;
  late bool _guestLogin;
  bool _initialised = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    final settings = TeacherScope.of(context).admin.settings;
    _video = TextEditingController(text: settings.welcomeVideoUrl);
    _noticeEn = TextEditingController(text: settings.noticeEn);
    _noticeBn = TextEditingController(text: settings.noticeBn);
    _scans = TextEditingController(text: '${settings.freeScansPerDay}');
    _doubts = TextEditingController(text: '${settings.freeDoubtsPerDay}');
    _aiNoticeEn = TextEditingController(text: settings.aiEnabledNoticeEn);
    _aiNoticeBn = TextEditingController(text: settings.aiEnabledNoticeBn);
    _homeTitleEn = TextEditingController(text: settings.homeTitleEn);
    _homeTitleBn = TextEditingController(text: settings.homeTitleBn);
    _homeTaglineEn = TextEditingController(text: settings.homeTaglineEn);
    _homeTaglineBn = TextEditingController(text: settings.homeTaglineBn);
    _authTitleEn = TextEditingController(text: settings.authTitleEn);
    _authTitleBn = TextEditingController(text: settings.authTitleBn);
    _authSubtitleEn = TextEditingController(text: settings.authSubtitleEn);
    _authSubtitleBn = TextEditingController(text: settings.authSubtitleBn);
    _maintenance = settings.maintenanceMode;
    _aiEnabled = settings.aiEnabled;
    _premiumEnabled = settings.premiumEnabled;
    _paywallEnabled = settings.paywallEnabled;
    _guestLogin = settings.guestLoginEnabled;
    _initialised = true;
  }

  @override
  void dispose() {
    _video.dispose();
    _noticeEn.dispose();
    _noticeBn.dispose();
    _scans.dispose();
    _doubts.dispose();
    _aiNoticeEn.dispose();
    _aiNoticeBn.dispose();
    _homeTitleEn.dispose();
    _homeTitleBn.dispose();
    _homeTaglineEn.dispose();
    _homeTaglineBn.dispose();
    _authTitleEn.dispose();
    _authTitleBn.dispose();
    _authSubtitleEn.dispose();
    _authSubtitleBn.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final services = TeacherScope.of(context);
    setState(() => _saving = true);
    final settings = RemoteAppSettings(
      welcomeVideoUrl: _video.text.trim(),
      noticeEn: _noticeEn.text.trim(),
      noticeBn: _noticeBn.text.trim(),
      freeScansPerDay: int.tryParse(_scans.text.trim()) ?? 3,
      freeDoubtsPerDay: int.tryParse(_doubts.text.trim()) ?? 2,
      maintenanceMode: _maintenance,
      aiEnabled: _aiEnabled,
      aiEnabledNoticeEn: _aiNoticeEn.text.trim(),
      aiEnabledNoticeBn: _aiNoticeBn.text.trim(),
      premiumEnabled: _premiumEnabled,
      paywallEnabled: _paywallEnabled,
      homeTitleEn: _homeTitleEn.text.trim(),
      homeTitleBn: _homeTitleBn.text.trim(),
      homeTaglineEn: _homeTaglineEn.text.trim(),
      homeTaglineBn: _homeTaglineBn.text.trim(),
      authTitleEn: _authTitleEn.text.trim(),
      authTitleBn: _authTitleBn.text.trim(),
      authSubtitleEn: _authSubtitleEn.text.trim(),
      authSubtitleBn: _authSubtitleBn.text.trim(),
      guestLoginEnabled: _guestLogin,
    );
    final ok = await services.admin.saveSettings(settings);
    // Mirror the admin's own change into the live control plane so the app they
    // are holding updates immediately, not on the next launch.
    services.remoteConfig.adopt(services.admin.settings);
    if (!mounted) return;
    setState(() => _saving = false);
    final String? error = services.admin.lastSyncError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Saved on device${services.admin.supabaseConfigured ? ' and pushed to Supabase' : ''}'
              : 'Saved locally — server push failed: $error',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        _Field(
          controller: _video,
          label: 'Welcome video URL',
          hint:
              'https://<project>.supabase.co/storage/v1/object/public/videos/welcome.mp4',
        ),
        _Field(
          controller: _noticeEn,
          label: 'Notice banner (English)',
          hint: 'Exam week: new Science chapters added.',
          maxLines: 2,
        ),
        _Field(
          controller: _noticeBn,
          label: 'Notice banner (বাংলা)',
          hint: 'পরীক্ষার সপ্তাহ: নতুন বিজ্ঞান অধ্যায় যোগ হয়েছে।',
          maxLines: 2,
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: _Field(
                controller: _scans,
                label: 'Free scans / day (-1 = ∞)',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Field(
                controller: _doubts,
                label: 'Free doubts / day (-1 = ∞)',
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _maintenance,
          onChanged: (bool value) => setState(() => _maintenance = value),
          title: const Text('Maintenance mode'),
          subtitle: const Text(
            'Shows the maintenance screen instead of the home page.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('AI & cost'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _aiEnabled,
          onChanged: (bool value) => setState(() => _aiEnabled = value),
          title: const Text('AI enabled'),
          subtitle: const Text(
            'Off closes every scan and doubt app-wide and stops all AI spend.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        _Field(
          controller: _aiNoticeEn,
          label: 'When AI is off — message (English)',
          hint: 'e.g. Madam is back at 6pm today.',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _aiNoticeBn,
          label: 'When AI is off — message (বাংলা)',
          maxLines: 2,
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Monetisation'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _premiumEnabled,
          onChanged: (bool value) => setState(() => _premiumEnabled = value),
          title: const Text('Premium tab enabled'),
          subtitle: const Text(
            'Off hides the Premium tab entirely — the free-first launch.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _paywallEnabled,
          onChanged: _premiumEnabled
              ? (bool value) => setState(() => _paywallEnabled = value)
              : null,
          title: const Text('Paywall purchase buttons'),
          subtitle: const Text(
            'Off shows a friendly limit message instead of asking for money.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Home screen copy'),
        _Field(controller: _homeTitleEn, label: 'Home title (English)'),
        const SizedBox(height: 10),
        _Field(controller: _homeTitleBn, label: 'Home title (বাংলা)'),
        const SizedBox(height: 10),
        _Field(
          controller: _homeTaglineEn,
          label: 'Home tagline (English)',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _homeTaglineBn,
          label: 'Home tagline (বাংলা)',
          maxLines: 2,
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Login screen'),
        _Field(controller: _authTitleEn, label: 'Login title (English)'),
        const SizedBox(height: 10),
        _Field(controller: _authTitleBn, label: 'Login title (বাংলা)'),
        const SizedBox(height: 10),
        _Field(
          controller: _authSubtitleEn,
          label: 'Login subtitle (English)',
          maxLines: 2,
        ),
        const SizedBox(height: 10),
        _Field(
          controller: _authSubtitleBn,
          label: 'Login subtitle (বাংলা)',
          maxLines: 2,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _guestLogin,
          onChanged: (bool value) => setState(() => _guestLogin = value),
          title: const Text('Allow “continue as guest”'),
          subtitle: const Text(
            'Off forces a real account before the app opens.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : () => unawaited(_save()),
          child: Text(_saving ? 'Saving…' : 'Save configuration'),
        ),
        const SizedBox(height: 14),
        _EmptyNote(
          services.admin.supabaseConfigured
              ? 'Pushes to the admin-config Edge Function, which re-checks '
                  'is_admin() before writing app_config.'
              : 'Supabase URL is not set in this build, so changes stay on this '
                  'device. Add SUPABASE_URL / SUPABASE_ANON_KEY dart-defines and '
                  'deploy the admin-config function to sync to every student.',
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            letterSpacing: 0.9,
            fontWeight: FontWeight.w700,
            color: AppColors.inkSoft,
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final int maxLines;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          hintMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

// ────────────────────────────── Promos ──────────────────────────────────────

class _PromosTab extends StatefulWidget {
  const _PromosTab();

  @override
  State<_PromosTab> createState() => _PromosTabState();
}

class _PromosTabState extends State<_PromosTab> {
  int _count = 5;
  List<PromoCode> _codes = const <PromoCode>[];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        // Wrap, not Row: on a 360 px phone at 1.3× text the Generate button
        // drops to a second line instead of overflowing.
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            const Text('How many codes?'),
            DropdownButton<int>(
              value: _count,
              items: const <int>[1, 5, 10, 25]
                  .map((int n) => DropdownMenuItem<int>(
                        value: n,
                        child: Text('$n'),
                      ))
                  .toList(),
              onChanged: (int? value) =>
                  setState(() => _count = value ?? _count),
            ),
            FilledButton(
              onPressed: () => setState(() {
                _codes = AdminService.generatePromoCodes(count: _count);
              }),
              child: const Text('Generate'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_codes.isEmpty)
          const _EmptyNote(
            'Codes are shown once. Only the SHA-256 hash needs to ship — paste '
            'the hashes into SmartPaywallController(validPromoSha256Hashes: …) '
            'or the promo_codes table.',
          )
        else ...<Widget>[
          FilledButton.tonalIcon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: _codes.map((PromoCode c) => c.csvLine).join('\n'),
                ),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('code,hash copied to clipboard')),
              );
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy code,hash list'),
          ),
          const SizedBox(height: 12),
          ..._codes.map(
            (PromoCode code) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SelectableText(
                    code.code,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    code.sha256,
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.inkSoft,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ────────────────────────────── Server ──────────────────────────────────────

class _ServerTab extends StatelessWidget {
  const _ServerTab();

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final List<(String, bool, String)> rows = <(String, bool, String)>[
      (
        'AI Key Hub',
        AppConfig.aiHubConfigured,
        AppConfig.aiHubConfigured
            ? 'Proxy configured — server credentials must be checked separately.'
            : 'Configure Supabase and the teacher-ai server secrets.',
      ),
      (
        'Supabase (app backend)',
        services.admin.supabaseConfigured,
        services.admin.supabaseConfigured
            ? 'URL set — entitlement, usage ledger and app_config live there.'
            : 'Add SUPABASE_URL + SUPABASE_ANON_KEY dart-defines.',
      ),
      (
        'Server-gated AI',
        AppConfig.aiHubConfigured,
        'Authenticated teacher-ai proxy; no client fallback. '
            'Verified admins have unlimited app quota, not unlimited provider budget.',
      ),
      (
        'Play Billing products',
        true,
        'ai_teacher_premium_monthly / ai_teacher_premium_yearly — must exist in '
            'the Play Console with the same ids.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        for (final (String label, bool ok, String detail) in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  ok ? Icons.check_circle_rounded : Icons.pending_outlined,
                  color: ok ? AppColors.mint : AppColors.marigold,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const _EmptyNote(
          'Add provider keys, connected-app quotas and the AI Teacher app token '
          'in the AI Key Hub dashboard. The per-app token is supplied to the '
          'approved build workflow as AI_HUB_TOKEN. See docs/AI_KEY_HUB_SETUP.md.',
        ),
      ],
    );
  }
}

// ────────────────────────────── Shared bits ─────────────────────────────────

class _AdminTile extends StatelessWidget {
  const _AdminTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        // Material (not a coloured Container) so the ListTile's ink splash
        // has a surface to paint on — Flutter 3.50 asserts on the other.
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            onTap: enabled ? onTap : null,
            leading: CircleAvatar(
              backgroundColor: AppColors.indigo.withValues(alpha: 0.1),
              child: Icon(icon, color: AppColors.indigo, size: 20),
            ),
            title: Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5)),
            trailing: const Icon(Icons.chevron_right_rounded),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(body,
                    style: const TextStyle(fontSize: 11.5, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          height: 1.5,
          color: AppColors.inkSoft,
        ),
      ),
    );
  }
}
