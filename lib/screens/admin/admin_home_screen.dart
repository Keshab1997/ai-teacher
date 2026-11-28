import 'dart:async';

import 'package:admin_api_key_manager/admin_api_key_manager.dart';
import 'admin_key_pool_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_config.dart';
import '../../models/remote_settings.dart';
import '../../services/admin_key_pool.dart';
import '../../services/admin_service.dart';
import '../../services/firebase_bootstrap.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_subscriptions_screen.dart';
import 'admin_usage_screen.dart';
import 'admin_users_screen.dart';

/// The admin console: everything Keshab needs in one place.
///
/// * **Overview** — live counters and key-pool health.
/// * **Students** — every profile with plan + AI usage, manual grant/revoke.
/// * **Plans** — active/historical subscriptions, one-tap revoke.
/// * **Usage** — server-side AI ledger: daily chart, tokens, heaviest users.
/// * **API keys** — the `admin_api_key_manager` screens (keys, groups, error
///   logs, free-model explorer) over a Firestore-backed pool.
/// * **App config** — welcome video, notice banner, free-tier meters,
///   maintenance mode (saved locally, pushed to Supabase when configured).
/// * **Promo codes** — generate `AIT-XXXX-XXXX` codes + SHA-256 hashes.
/// * **Server** — what is configured, and the exact steps still missing.
class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin console'),
          actions: <Widget>[
            IconButton(
              tooltip: 'Lock',
              onPressed: () {
                services.admin.lock();
                Navigator.of(context).pop();
              },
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
        body: const TabBarView(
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
        final keys = AdminKeyPool.health();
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
                  label: 'API keys',
                  value: '${snapshot.keysHealthy}/${snapshot.keysTotal}',
                  icon: Icons.vpn_key_rounded,
                  warn: snapshot.keysTotal > 0 && snapshot.keysHealthy == 0,
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (snapshot.keysTotal > 0 && snapshot.keysHealthy == 0)
              const _Banner(
                color: AppColors.coral,
                icon: Icons.warning_amber_rounded,
                title: 'Every API key is down',
                body: 'Students cannot get an explanation until a key is '
                    'healthy again. Open API keys → check cooldowns.',
              ),
            const SizedBox(height: 8),
            Text('Key pool health',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (keys.isEmpty)
              const _EmptyNote(
                'No keys loaded. Connect Firebase (Server tab) and add a key '
                'in the API keys tab. Until then the app falls back to the '
                'server-gated endpoint.',
              )
            else
              ...keys.map(
                  (Map<String, dynamic> row) => _KeyHealthRow(health: row)),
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

class _KeyHealthRow extends StatelessWidget {
  const _KeyHealthRow({required this.health});

  final Map<String, dynamic> health;

  @override
  Widget build(BuildContext context) {
    final bool healthy = health['isHealthy'] == true;
    final String cooldown = health['cooldownUntil'] as String? ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            healthy ? Icons.check_circle_rounded : Icons.timer_outlined,
            size: 18,
            color: healthy ? AppColors.mint : AppColors.marigold,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  (health['name'] as String?)?.isNotEmpty == true
                      ? health['name'] as String
                      : (health['id'] as String? ?? 'key'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13),
                ),
                Text(
                  '${health['provider'] ?? ''} · ${health['usageCount'] ?? 0} uses · '
                  '${health['errorCount'] ?? 0} errors'
                  '${cooldown.isEmpty ? '' : ' · cooling until ${cooldown.substring(11, 16)}'}',
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ],
            ),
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
    final bool ready = AdminKeyPool.canUse;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: <Widget>[
        _AdminTile(
          icon: Icons.vpn_key_rounded,
          title: 'API key pool',
          subtitle: 'Add, test, disable — the app uses these right away',
          enabled: true,
          onTap: () => _push(context, const AdminKeyPoolScreen()),
        ),
        if (!ready)
          const _Banner(
            color: AppColors.marigold,
            icon: Icons.cloud_off_rounded,
            title: 'Optional: Firestore pool',
            body: 'The tiles below need Firebase + an admin claim. '
                'The Supabase pool above works without them — you can ignore '
                'these and the app is fully functional.',
          ),
        _AdminTile(
          icon: Icons.vpn_key_outlined,
          title: 'Firestore key pool (optional)',
          subtitle: 'admin_api_key_manager — needs Firebase admin claim',
          enabled: ready,
          onTap: () => _push(context, const AdminApiKeysScreen()),
        ),
        _AdminTile(
          icon: Icons.tune_rounded,
          title: 'Provider groups & cooldowns',
          subtitle: 'Priority, model, cooldown durations per provider',
          enabled: ready,
          onTap: () => _push(context, const AdminKeyGroupsScreen()),
        ),
        _AdminTile(
          icon: Icons.receipt_long_rounded,
          title: 'Error logs',
          subtitle: 'Rate limits, auth failures, 5xx — last 200 rows',
          enabled: ready,
          onTap: () => _push(context, const AdminErrorLogsScreen()),
        ),
        _AdminTile(
          icon: Icons.explore_rounded,
          title: 'Free model explorer',
          subtitle: 'Live free models from OpenRouter, copy id in one tap',
          enabled: ready,
          onTap: () => _push(context, const AdminFreeModelsScreen()),
        ),
        const SizedBox(height: 12),
        const _EmptyNote(
          'The pool is Firestore-backed, so every device picks up a new key '
          'within seconds. The same pool is bound to smart_ocr_ai_bridge, which '
          'is what lets the on-device scan → explain path call a model.',
        ),
      ],
    );
  }

  void _push(BuildContext context, Widget screen) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (BuildContext _) => screen),
      ),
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
  late bool _maintenance;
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
    _maintenance = settings.maintenanceMode;
    _initialised = true;
  }

  @override
  void dispose() {
    _video.dispose();
    _noticeEn.dispose();
    _noticeBn.dispose();
    _scans.dispose();
    _doubts.dispose();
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
    );
    final ok = await services.admin.saveSettings(settings);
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
                label: 'Free scans / day',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Field(
                controller: _doubts,
                label: 'Free doubts / day',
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
        Row(
          children: <Widget>[
            const Text('How many codes?'),
            const SizedBox(width: 12),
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
            const Spacer(),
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
    final bool firebaseReady = FirebaseBootstrap.isReady;
    final List<(String, bool, String)> rows = <(String, bool, String)>[
      (
        'Firebase (key pool)',
        firebaseReady,
        firebaseReady
            ? (FirebaseBootstrap.anonymousSignedIn
                ? 'Connected — Firestore pool syncing.'
                : 'Connected, but anonymous sign-in failed. Enable '
                    'Authentication → Anonymous, or Firestore will reject the '
                    'key reads.')
            : FirebaseBootstrap.setupHint,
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
        AppConfig.aiExplainEndpoint.trim().isNotEmpty,
        'Ship with AI_EXPLAIN_ENDPOINT so a patched APK cannot mint free calls '
            '(see SECURITY.md).',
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
          'Deploy steps: supabase db push · functions deploy explain, '
          'verify-purchase, admin-config · secrets set GEMINI_API_KEY, '
          'PLAY_SERVICE_ACCOUNT_JSON. The full checklist is in SECURITY.md.',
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
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
        ),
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
