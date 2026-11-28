import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/supabase_key_pool.dart';
import '../../services/supabase_session.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';

/// The admin key pool that actually works — Supabase-backed.
///
/// The Firestore copy (`admin_api_key_manager`) needs a Firebase custom claim
/// before it will accept a write, which is why "add key" used to fail. This
/// screen writes to `public.api_keys`, where the server itself decides: if
/// `profiles.role = 'admin'` the row is saved, otherwise RLS refuses it.
class AdminKeyPoolScreen extends StatefulWidget {
  const AdminKeyPoolScreen({super.key});

  @override
  State<AdminKeyPoolScreen> createState() => _AdminKeyPoolScreenState();
}

class _AdminKeyPoolScreenState extends State<AdminKeyPoolScreen> {
  List<PoolKey> _keys = const <PoolKey>[];
  bool _loading = true;
  String? _error;
  final Map<String, String> _testResults = <String, String>{};
  final Set<String> _busy = <String>{};

  SupabaseKeyPool? get _pool {
    final SupabaseSessionService? session = TeacherScope.of(context).supabase;
    if (session == null || !session.isConfigured) return null;
    return SupabaseKeyPool(session: session);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final SupabaseKeyPool? pool = _pool;
    if (pool == null) {
      setState(() {
        _loading = false;
        _error = 'Supabase is not configured in this build.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<PoolKey> keys = await pool.adminList();
      if (!mounted) return;
      setState(() {
        _keys = keys;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _addKey() async {
    final _KeyDraft? draft = await showModalBottomSheet<_KeyDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext _) => const _AddKeySheet(),
    );
    if (draft == null || !mounted) return;
    final SupabaseKeyPool? pool = _pool;
    if (pool == null) return;
    setState(() => _loading = true);
    try {
      await pool.add(
        name: draft.name,
        apiKey: draft.apiKey,
        provider: draft.provider,
        baseUrl: draft.baseUrl,
        model: draft.model,
        priority: draft.priority,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Added "${draft.name}" — students can use it now.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add the key: $error')),
      );
    }
  }

  Future<void> _run(String id, Future<void> Function() action) async {
    setState(() => _busy.add(id));
    try {
      await action();
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _test(PoolKey key) async {
    final SupabaseKeyPool? pool = _pool;
    if (pool == null) return;
    setState(() => _busy.add(key.id));
    String message;
    try {
      message = await pool.test(key);
    } catch (error) {
      message = '$error';
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(key.id);
      _testResults[key.id] = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final SupabaseSessionService? session = TeacherScope.of(context).supabase;
    final bool signedIn = session?.isSignedIn ?? false;
    final int healthy = _keys.where((PoolKey k) => k.isHealthy).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('API key pool'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Reload',
            onPressed: _loading ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : () => unawaited(_addKey()),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add key'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.indigo.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(Icons.vpn_key_rounded,
                      size: 18, color: AppColors.indigo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      signedIn
                          ? 'Keys live in Supabase (public.api_keys). The app '
                              'tries them in priority order and cools a key down '
                              'for 2 minutes after a failure. $healthy of '
                              '${_keys.length} healthy.'
                          : 'Sign in as the admin first — the server only lets '
                              'profiles.role = admin write here.',
                      style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: AppColors.inkSoft),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _ErrorCard(message: _error!, onRetry: _load)
            else if (_keys.isEmpty)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.marigold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('No keys yet',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    SizedBox(height: 6),
                    Text(
                      'Add a Gemini key from https://aistudio.google.com/apikey '
                      '(free tier is enough to start). Paste it here, tap Add — '
                      'the next scan explains pages with it, no rebuild needed.',
                      style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: AppColors.inkSoft),
                    ),
                  ],
                ),
              )
            else
              ..._keys.map((PoolKey key) => _KeyCard(
                    entry: key,
                    busy: _busy.contains(key.id),
                    testResult: _testResults[key.id],
                    onTest: () => unawaited(_test(key)),
                    onToggle: () => unawaited(_run(
                      key.id,
                      () => _pool!.setActive(key.id, !key.isActive),
                    )),
                    onDelete: () => unawaited(_run(
                      key.id,
                      () => _pool!.remove(key.id),
                    )),
                  )),
          ],
        ),
      ),
    );
  }
}

class _KeyCard extends StatelessWidget {
  const _KeyCard({
    required this.entry,
    required this.busy,
    required this.onTest,
    required this.onToggle,
    required this.onDelete,
    this.testResult,
  });

  final PoolKey entry;
  final bool busy;
  final String? testResult;
  final VoidCallback onTest;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final Color status = !entry.isActive
        ? AppColors.inkSoft
        : entry.isCoolingDown
            ? AppColors.marigold
            : AppColors.mint;
    return Card(
      elevation: 0,
      color: Colors.white.withValues(alpha: 0.9),
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: status, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Switch(
                  value: entry.isActive,
                  onChanged: busy ? null : (bool _) => onToggle(),
                ),
              ],
            ),
            Text(
              '${entry.provider} · ${entry.model} · ${entry.maskedKey} · '
              'priority ${entry.priority}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
            ),
            const SizedBox(height: 4),
            Text(
              entry.isCoolingDown
                  ? 'Cooling down (${entry.cooldownLabel}) — last error: ${entry.lastError ?? 'unknown'}'
                  : 'Used ${entry.usageCount}× · ${entry.errorCount} error(s)'
                      '${entry.lastError == null ? '' : ' · last: ${entry.lastError}'}',
              style: const TextStyle(fontSize: 11, color: AppColors.inkSoft),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (testResult != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                testResult!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: testResult!.startsWith('Key works')
                      ? AppColors.mint
                      : AppColors.coral,
                ),
              ),
            ],
            Row(
              children: <Widget>[
                TextButton.icon(
                  onPressed: busy ? null : onTest,
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.science_outlined, size: 16),
                  label: const Text('Test'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.coral),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.coral.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Could not load the pool',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            message,
            style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _KeyDraft {
  const _KeyDraft({
    required this.name,
    required this.apiKey,
    required this.provider,
    required this.baseUrl,
    required this.model,
    required this.priority,
  });

  final String name;
  final String apiKey;
  final String provider;
  final String baseUrl;
  final String model;
  final int priority;
}

class _AddKeySheet extends StatefulWidget {
  const _AddKeySheet();

  @override
  State<_AddKeySheet> createState() => _AddKeySheetState();
}

class _AddKeySheetState extends State<_AddKeySheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _key = TextEditingController();
  final TextEditingController _model = TextEditingController(
    text: SupabaseKeyPool.defaultModel('google'),
  );
  String _provider = 'google';
  int _priority = 100;

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  void _setProvider(String provider) {
    setState(() {
      _provider = provider;
      _model.text = SupabaseKeyPool.defaultModel(provider);
    });
  }

  void _submit() {
    final String name = _name.text.trim().isEmpty
        ? '${_provider == 'google' ? 'Gemini' : _provider} key'
        : _name.text.trim();
    if (_key.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That does not look like an API key.')),
      );
      return;
    }
    Navigator.of(context).pop(
      _KeyDraft(
        name: name,
        apiKey: _key.text.trim(),
        provider: _provider,
        baseUrl: SupabaseKeyPool.defaultBaseUrl(_provider),
        model: _model.text.trim(),
        priority: _priority,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Add an API key',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
              'Free Gemini keys: aistudio.google.com/apikey — create one, then '
              'paste it here. Nothing is rebuilt; the app picks it up at once.',
              style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
            ),
            const SizedBox(height: 14),
            SegmentedButton<String>(
              segments: SupabaseKeyPool.providers
                  .map((String p) => ButtonSegment<String>(
                        value: p,
                        label: Text(p == 'google' ? 'Gemini' : p),
                      ))
                  .toList(growable: false),
              selected: <String>{_provider},
              onSelectionChanged: (Set<String> next) =>
                  _setProvider(next.first),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Label (optional)',
                hintText: 'Gemini key 1',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              obscureText: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'API key',
                hintText: 'AIza…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: const InputDecoration(
                labelText: 'Model',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _priority,
              decoration: const InputDecoration(
                labelText: 'Priority (lower = tried first)',
                border: OutlineInputBorder(),
              ),
              items: const <DropdownMenuItem<int>>[
                DropdownMenuItem<int>(value: 10, child: Text('10 — first')),
                DropdownMenuItem<int>(value: 100, child: Text('100 — normal')),
                DropdownMenuItem<int>(value: 500, child: Text('500 — backup')),
              ],
              onChanged: (int? value) =>
                  setState(() => _priority = value ?? 100),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.save_rounded),
                label: const Text('Save key'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
