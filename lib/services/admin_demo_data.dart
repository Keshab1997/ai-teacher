import 'dart:math' as math;

/// Sample data behind the admin console preview.
///
/// [AdminConsoleService.demo] answers every RPC from here, so the whole console
/// — Overview, Students, Plans, Usage, Promos — can be opened and reviewed
/// without a Supabase project, an admin account or a single real row of student
/// data. Nothing in this file is real and nothing here leaves the device: the
/// preview never performs a network call. Grant / revoke inside the preview
/// only flips a flag in memory.
///
/// Every value is derived from a fixed seed and "now", so two previews on the
/// same day render the same picture (screenshots stay comparable) while the
/// dates still read as fresh.
class AdminDemoData {
  /// Memory-only changes made inside the preview.
  final Set<String> _premiumOverrides = <String>{};
  final Set<String> _revokedPremium = <String>{};
  final Set<String> _revokedPromos = <String>{};
  final List<Map<String, dynamic>> _createdPromos = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _audit = <Map<String, dynamic>>[];

  /// One demo student. `id` is a UUID-shaped string so every client path that
  /// expects a real id (copy, search, sheets) behaves exactly as in production.
  static const List<Map<String, Object>> people = <Map<String, Object>>[
    <String, Object>{
      'id': '3f9c1e2a-7b4d-4c8e-9a10-2e5b8c1d4a01',
      'name': 'Riya Das',
      'email': 'riya.das@example.com',
      'class': 'Class 9',
      'board': 'WBBSE',
      'plan': 'ai_teacher_premium_yearly',
      'platform': 'play',
      'days_ago': 210,
    },
    <String, Object>{
      'id': '8a2e6f1c-0d9b-4a7e-8c3f-1b6d2e9f7a02',
      'name': 'Arnab Mukherjee',
      'email': 'arnab.m@example.com',
      'class': 'Class 10',
      'board': 'CBSE',
      'plan': 'ai_teacher_premium_monthly',
      'platform': 'play',
      'days_ago': 95,
    },
    <String, Object>{
      'id': 'c47d0b58-3e2a-4f19-b6c7-9d8e0f1a2b03',
      'name': 'Sadia Islam',
      'email': 'sadia.islam@example.com',
      'class': 'Class 8',
      'board': 'WBBSE',
      'plan': 'promo_30d',
      'platform': 'promo',
      'days_ago': 44,
    },
    <String, Object>{
      'id': 'e15c9a73-6f8d-4b2e-a094-7c3d5e6f8b04',
      'name': 'Tanvir Ahmed',
      'email': '',
      'class': 'Class 7',
      'board': 'WBBSE',
      'plan': '',
      'platform': '',
      'days_ago': 61,
    },
    <String, Object>{
      'id': '9b7f4e2d-1c3a-4d8b-95e6-0a2c4e6d8b05',
      'name': 'Mimi Sen',
      'email': 'mimi.sen@example.com',
      'class': 'Class 12',
      'board': 'WBCHSE',
      'plan': '',
      'platform': '',
      'days_ago': 150,
    },
    <String, Object>{
      'id': '5d3a8c16-2e9f-4b7d-8a05-c1e3f5a7b905',
      'name': 'Rohan Ghosh',
      'email': 'rohan.ghosh@example.com',
      'class': 'Class 9',
      'board': 'ICSE',
      'plan': '',
      'platform': '',
      'days_ago': 23,
    },
    <String, Object>{
      'id': 'f0e6d2b9-4a1c-4f3e-9d87-2b4c6e8a0d06',
      'name': 'Nusrat Jahan',
      'email': 'nusrat.j@example.com',
      'class': 'Class 10',
      'board': 'WBBSE',
      'plan': 'ai_teacher_premium_yearly',
      'platform': 'play',
      'days_ago': 320,
    },
    <String, Object>{
      'id': '2c8b5e4f-7d6a-4c1b-b2e9-5f7a9c1d3e07',
      'name': 'Dev Saha',
      'email': '',
      'class': 'Class 6',
      'board': 'WBBSE',
      'plan': '',
      'platform': '',
      'days_ago': 9,
    },
    <String, Object>{
      'id': '7a1d0c6e-3f9b-4e5a-8d7c-0b2f4a6c8d09',
      'name': 'Priya Chatterjee',
      'email': 'priya.c@example.com',
      'class': 'Class 11',
      'board': 'WBCHSE',
      'plan': 'promo_30d',
      'platform': 'promo',
      'days_ago': 17,
    },
    <String, Object>{
      'id': 'b6e9f3a2-5c7d-4a8e-9f0b-3d5e7c9a1d08',
      'name': 'Imran Hossain',
      'email': 'imran.h@example.com',
      'class': 'Class 8',
      'board': 'WBBSE',
      'plan': '',
      'platform': '',
      'days_ago': 38,
    },
    <String, Object>{
      'id': 'd2f5a7b3-8c1e-4b6f-a7d8-0e3c5b7d9f10',
      'name': 'Sneha Roy',
      'email': 'sneha.roy@example.com',
      'class': 'Class 9',
      'board': 'CBSE',
      'plan': '',
      'platform': '',
      'days_ago': 2,
    },
    <String, Object>{
      'id': '4e8c1f6a-9b3d-4d2c-b5f9-6a0d2e4b6a11',
      'name': 'Ankit Das',
      'email': '',
      'class': 'Class 5',
      'board': 'WBBSE',
      'plan': '',
      'platform': '',
      'days_ago': 5,
    },
  ];

  static const List<String> subjects = <String>[
    'Maths',
    'Science',
    'Bengali',
    'English',
  ];

  // ── helpers ────────────────────────────────────────────────────────────────

  DateTime _daysAgo(int days, {int hour = 10}) =>
      DateTime.now().toUtc().subtract(Duration(days: days, hours: hour));

  /// A UTC calendar day `days` before today — the `ai_usage.day` key. Unlike
  /// [_daysAgo] it keeps the time of day, so the date never slips to
  /// yesterday in the early UTC hours.
  DateTime _utcDay(int days) =>
      DateTime.now().toUtc().subtract(Duration(days: days));

  String _iso(DateTime value) => value.toIso8601String();

  /// Deterministic integer in `[min, max]` for a given key.
  int _stable(String key, int min, int max) {
    int hash = 7;
    for (int i = 0; i < key.length; i++) {
      hash = (hash * 31 + key.codeUnitAt(i)) & 0x7fffffff;
    }
    return min + (hash % (max - min + 1));
  }

  /// A promo plan from six weeks ago has lapsed; everything else is live.
  bool _lapsed(Map<String, Object> person) {
    if (person['platform'] != 'promo') return false;
    final int daysAgo = person['days_ago']! as int;
    return daysAgo > 30 && daysAgo < 60;
  }

  bool isPremium(String userId) {
    for (final Map<String, Object> person in people) {
      if (person['id'] != userId) continue;
      if (_revokedPremium.contains(userId)) return false;
      if (_premiumOverrides.contains(userId)) return true;
      return (person['plan']! as String).isNotEmpty && !_lapsed(person);
    }
    return false;
  }

  /// Per-student usage counters, stable for the lifetime of the preview.
  Map<String, int> _usage(Map<String, Object> person) {
    final String id = person['id']! as String;
    final bool premium = isPremium(id);
    final int scans = _stable('$id-s', premium ? 18 : 2, premium ? 120 : 24);
    final int doubts = _stable('$id-d', premium ? 6 : 0, premium ? 70 : 14);
    final int tokens = scans * _stable('$id-t', 900, 2400) +
        doubts * _stable('$id-u', 500, 1500);
    final int pages = _stable('$id-p', 3, premium ? 140 : 40);
    return <String, int>{
      'scans': scans,
      'doubts': doubts,
      'tokens': tokens,
      'pages': pages,
    };
  }

  Map<String, dynamic> _userRow(Map<String, Object> person) {
    final String id = person['id']! as String;
    final Map<String, int> usage = _usage(person);
    final bool premium = isPremium(id);
    final DateTime joined = _daysAgo(person['days_ago']! as int);
    return <String, dynamic>{
      'id': id,
      'display_name': person['name']! as String,
      'email': person['email']! as String,
      'role': 'student',
      'class_level': person['class']! as String,
      'board': person['board']! as String,
      'language': 'bn',
      'created_at': _iso(joined),
      'is_premium': premium,
      'plan_id': premium ? (person['plan']! as String) : '',
      'plan_platform': premium ? (person['platform']! as String) : '',
      'expires_at': premium ? _iso(_daysAgo(-200)) : null,
      'pages_count': usage['pages'],
      'scans_30d': usage['scans'],
      'doubts_30d': usage['doubts'],
      'tokens_30d': usage['tokens'],
      'last_active': _iso(_daysAgo(_stable('$id-l', 0, 6), hour: 3)),
    };
  }

  String _nameOf(String userId) {
    for (final Map<String, Object> person in people) {
      if (person['id'] == userId) return person['name']! as String;
    }
    return '';
  }

  // ── RPC payloads ───────────────────────────────────────────────────────────

  Map<String, dynamic> dashboard() {
    int users = 0;
    int premium = 0;
    int pages = 0;
    int new7 = 0;
    int promo = 0;
    for (final Map<String, Object> person in people) {
      users++;
      final bool isPro = isPremium(person['id']! as String);
      if (isPro) premium++;
      if (isPro && person['platform'] == 'promo') promo++;
      pages += _usage(person)['pages']!;
      if ((person['days_ago']! as int) < 7) new7++;
    }
    final List<Map<String, dynamic>> today = usageDaily(days: 1);
    final List<Map<String, dynamic>> week = usageDaily(days: 7);
    int tokens7d = 0;
    for (final Map<String, dynamic> day in week) {
      tokens7d +=
          (day['tokens_prompt']! as int) + (day['tokens_output']! as int);
    }
    return <String, dynamic>{
      'users_total': users,
      'users_new_7d': new7,
      'premium_total': premium,
      'promo_total': promo,
      'pages_total': pages,
      'scans_today': today.last['scans'],
      'doubts_today': today.last['doubts'],
      'tokens_today': (today.last['tokens_prompt']! as int) +
          (today.last['tokens_output']! as int),
      'tokens_7d': tokens7d,
      'active_users_7d': 9,
    };
  }

  List<Map<String, dynamic>> usersPage({
    String query = '',
    int limit = 100,
    int offset = 0,
    String sort = 'newest',
  }) {
    final String needle = query.trim().toLowerCase();
    List<Map<String, dynamic>> rows =
        people.map(_userRow).toList(growable: false);
    if (needle.isNotEmpty) {
      final String compact = needle.replaceAll('-', '');
      rows = rows.where((Map<String, dynamic> row) {
        final String id =
            (row['id']! as String).replaceAll('-', '').toLowerCase();
        return (row['display_name']! as String)
                .toLowerCase()
                .contains(needle) ||
            (row['email']! as String).toLowerCase().contains(needle) ||
            (row['class_level']! as String).toLowerCase().contains(needle) ||
            id.startsWith(compact);
      }).toList(growable: false);
    }
    switch (sort) {
      case 'ai30d':
        rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            (b['tokens_30d']! as int).compareTo(a['tokens_30d']! as int));
      case 'name':
        rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            (a['display_name']! as String)
                .compareTo(b['display_name']! as String));
      default:
        rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            (b['created_at']! as String).compareTo(a['created_at']! as String));
    }
    final int start = math.min(math.max(0, offset), rows.length);
    final int end = math.min(start + math.max(1, limit), rows.length);
    return rows.sublist(start, end);
  }

  List<Map<String, dynamic>> subscriptions({
    bool onlyActive = false,
    int limit = 200,
  }) {
    final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[];
    for (final Map<String, Object> person in people) {
      final String id = person['id']! as String;
      final String platform = person['platform']! as String;
      if (platform.isEmpty) continue;
      final bool premium = isPremium(id);
      final int daysAgo = person['days_ago']! as int;
      final DateTime updated = _daysAgo(math.max(0, daysAgo - 1), hour: 2);
      final DateTime expires =
          premium ? _daysAgo(-200) : _daysAgo(math.max(1, daysAgo - 30));
      if (onlyActive && !premium) continue;
      rows.add(<String, dynamic>{
        'user_id': id,
        'display_name': person['name']! as String,
        'email': person['email']! as String,
        'plan_id': person['plan']! as String,
        'platform': platform,
        'is_active': premium,
        'still_valid': premium,
        'expires_at': _iso(expires),
        'updated_at': _iso(updated),
        'has_purchase_token': platform == 'play',
      });
    }
    rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
        (b['updated_at']! as String).compareTo(a['updated_at']! as String));
    return rows.take(math.max(1, limit)).toList(growable: false);
  }

  List<Map<String, dynamic>> usageDaily({int days = 14}) {
    final int n = math.max(1, math.min(days, 180));
    final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[];
    for (int i = n - 1; i >= 0; i--) {
      final DateTime day = _utcDay(i);
      final String key = day.toIso8601String().substring(0, 10);
      // Weekends dip; the last few days trend up — the shape a real study app
      // shows around exams, which is what a dashboard should be judged on.
      final bool weekend =
          day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
      final int scans = _stable('$key-s', 18, 46) ~/ (weekend ? 2 : 1) +
          math.max(0, 6 - i) * 2;
      final int doubts = _stable('$key-d', 4, 19) ~/ (weekend ? 2 : 1);
      rows.add(<String, dynamic>{
        'day': key,
        'scans': scans,
        'doubts': doubts,
        'tokens_prompt': scans * 1400 + doubts * 900,
        'tokens_output': scans * 700 + doubts * 1100,
        'users': math.max(3, _stable('$key-u', 5, 14) ~/ (weekend ? 2 : 1)),
      });
    }
    return rows;
  }

  List<Map<String, dynamic>> usageTopUsers({int days = 7, int limit = 10}) {
    final double share = math.max(1, math.min(days, 180)) / 30;
    final List<Map<String, dynamic>> rows =
        people.map(_userRow).toList(growable: false);
    rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
        (b['tokens_30d']! as int).compareTo(a['tokens_30d']! as int));
    return rows.take(math.max(1, limit)).map((Map<String, dynamic> row) {
      return <String, dynamic>{
        'user_id': row['id'],
        'display_name': row['display_name'],
        'email': row['email'],
        'class_level': row['class_level'],
        'is_premium': row['is_premium'],
        'scans': ((row['scans_30d']! as int) * share).round(),
        'doubts': ((row['doubts_30d']! as int) * share).round(),
        'tokens': ((row['tokens_30d']! as int) * share).round(),
      };
    }).toList(growable: false);
  }

  /// Deepa answers for the Config tab: newest first, a mix of grounded (real
  /// date / calendar / news) and plain answers so both row kinds can be designed.
  List<Map<String, dynamic>> recentAiRequests({int limit = 20}) {
    final int max = math.max(1, limit);
    final DateTime now = DateTime.now().toUtc();
    final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[];
    const List<Map<String, Object?>> pattern = <Map<String, Object?>>[
      <String, Object?>{
        'action': 'doubt',
        'status': 'succeeded',
        'grounded': true,
        'sources': 6,
        'latency_ms': 6120,
      },
      <String, Object?>{'action': 'doubt', 'status': 'succeeded'},
      <String, Object?>{
        'action': 'scan',
        'status': 'succeeded',
        'latency_ms': 8400,
      },
      <String, Object?>{'action': 'doubt', 'status': 'failed'},
      <String, Object?>{
        'action': 'doubt',
        'status': 'succeeded',
        'grounded': true,
        'sources': 4,
        'latency_ms': 2980,
      },
      <String, Object?>{'action': 'inspect', 'status': 'succeeded'},
    ];
    int step = 0;
    for (final Map<String, Object> person in people) {
      if (rows.length >= max) break;
      final Map<String, Object?> shape = pattern[step % pattern.length];
      rows.add(<String, dynamic>{
        'user_id': person['id']! as String,
        'display_name': person['name']! as String,
        'created_at':
            _iso(now.subtract(Duration(minutes: 3 * step * step + 2))),
        'action': shape['action'],
        'status': shape['status'],
        if (shape['grounded'] != null) 'grounded': shape['grounded'],
        if (shape['sources'] != null) 'sources': shape['sources'],
        'provider': 'google',
        if (shape['latency_ms'] != null) 'latency_ms': shape['latency_ms'],
      });
      step++;
    }
    return rows;
  }

  List<Map<String, dynamic>> recentActivity({int limit = 20}) {
    final int max = math.max(1, limit);
    final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[];
    final DateTime now = DateTime.now().toUtc();
    int step = 0;
    for (final Map<String, Object> person in people) {
      if (rows.length >= max) break;
      final String id = person['id']! as String;
      final String kind = step % 3 == 2 ? 'doubt' : 'scan';
      rows.add(<String, dynamic>{
        'user_id': id,
        'display_name': person['name']! as String,
        'email': person['email']! as String,
        'kind': kind,
        'subject': subjects[step % subjects.length],
        'tokens': _stable('$id-act', 600, 3200),
        'is_premium': isPremium(id),
        'created_at': _iso(now.subtract(Duration(minutes: 9 * step + 4))),
      });
      step++;
    }
    // The newest sign-up shows up as its own event, like the real feed would.
    final Map<String, Object> newest = people[10];
    if (rows.length < max) {
      rows.add(<String, dynamic>{
        'user_id': newest['id'],
        'display_name': newest['name'],
        'email': newest['email'],
        'kind': 'signup',
        'subject': '',
        'tokens': 0,
        'is_premium': false,
        'created_at': _iso(_daysAgo(2, hour: 6)),
      });
    }
    return rows;
  }

  List<Map<String, dynamic>> promoCodes({int limit = 50}) {
    final Map<String, Object> sadia = people[2];
    final Map<String, Object> priya = people[8];
    final Map<String, Object> mimi = people[4];
    final List<Map<String, dynamic>> seeded = <Map<String, dynamic>>[
      _promo('AIT-7K2M-9QXA', 'Facebook study group — 20 codes', 12,
          redeemedBy: sadia, redeemedDaysAgo: 11),
      _promo('AIT-3P8D-6LWQ', 'Facebook study group — 20 codes', 12),
      _promo('AIT-9R4T-2MNB', 'Durga Puja offer', 40,
          redeemedBy: priya, redeemedDaysAgo: 17),
      _promo('AIT-5H6C-8VZK', 'Durga Puja offer', 40),
      _promo('AIT-2W1E-7YJS', 'School teacher — free access', 75,
          redeemedBy: mimi, redeemedDaysAgo: 74),
    ];
    final List<Map<String, dynamic>> all = <Map<String, dynamic>>[
      ..._createdPromos,
      ...seeded.where((Map<String, dynamic> row) =>
          !_revokedPromos.contains(row['sha256'])),
    ];
    return all.take(math.max(1, limit)).toList(growable: false);
  }

  Map<String, dynamic> _promo(
    String code,
    String note,
    int createdDaysAgo, {
    Map<String, Object>? redeemedBy,
    int redeemedDaysAgo = 0,
  }) {
    return <String, dynamic>{
      'sha256': hash(code),
      'code': code,
      'note': note,
      'created_by': 'keshabsarkar2018@gmail.com',
      'created_at': _iso(_daysAgo(createdDaysAgo)),
      'redeemed_by': redeemedBy?['id'],
      'redeemed_by_name': redeemedBy?['name'] ?? '',
      'redeemed_at':
          redeemedBy == null ? null : _iso(_daysAgo(redeemedDaysAgo)),
    };
  }

  List<Map<String, dynamic>> auditLog({int limit = 30}) {
    final List<Map<String, dynamic>> seeded = <Map<String, dynamic>>[
      _auditRow('keshabsarkar2018@gmail.com', 'premium.grant', people[0],
          'Granted 1 year premium (Play renewal failed)', 3),
      _auditRow('keshabsarkar2018@gmail.com', 'promo.create', null,
          'Created 20 codes — Facebook study group', 12),
      _auditRow('keshabsarkar2018@gmail.com', 'config.update', null,
          'free_doubts_per_day 2 → 3', 15),
      _auditRow('keshabsarkar2018@gmail.com', 'premium.revoke', people[2],
          'Promo expired', 31),
    ];
    return <Map<String, dynamic>>[..._audit.reversed, ...seeded]
        .take(math.max(1, limit))
        .toList(growable: false);
  }

  Map<String, dynamic> _auditRow(
    String actor,
    String action,
    Map<String, Object>? target,
    String detail,
    int daysAgo,
  ) {
    return <String, dynamic>{
      'id': hash('$action-${target?['id']}-$daysAgo').substring(0, 12),
      'actor': actor,
      'action': action,
      'target_user_id': target?['id'],
      'target_name': target?['name'] ?? '',
      'detail': detail,
      'created_at': _iso(_daysAgo(daysAgo, hour: 4)),
    };
  }

  // ── mutations (memory only) ────────────────────────────────────────────────

  void setSubscription({required String userId, required bool active}) {
    if (active) {
      _revokedPremium.remove(userId);
      _premiumOverrides.add(userId);
    } else {
      _premiumOverrides.remove(userId);
      _revokedPremium.add(userId);
    }
    _audit.add(_auditRow(
      'demo-preview',
      active ? 'premium.grant' : 'premium.revoke',
      <String, Object>{'id': userId, 'name': _nameOf(userId)},
      active ? 'Granted premium (preview)' : 'Revoked premium (preview)',
      0,
    ));
  }

  void createPromoCodes({required List<String> codes, String note = ''}) {
    for (final String code in codes) {
      _createdPromos.insert(
        0,
        <String, dynamic>{
          'sha256': hash(code),
          'code': code,
          'note': note,
          'created_by': 'demo-preview',
          'created_at': _iso(DateTime.now().toUtc()),
          'redeemed_by': null,
          'redeemed_by_name': '',
          'redeemed_at': null,
        },
      );
    }
    _audit.add(_auditRow('demo-preview', 'promo.create', null,
        'Created ${codes.length} code(s) (preview)', 0));
  }

  void revokePromoCode({required String sha256}) {
    _revokedPromos.add(sha256);
    _createdPromos
        .removeWhere((Map<String, dynamic> row) => row['sha256'] == sha256);
  }

  /// Stand-in for SHA-256: a stable 64-char hex digest. The preview never
  /// validates a code, so only the shape matters.
  static String hash(String input) {
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < input.length; i++) {
      h1 = ((h1 ^ input.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
      h2 = ((h2 + input.codeUnitAt(i)) * 31 + h1) & 0xffffffff;
    }
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 8; i++) {
      buffer.write(((h1 >> (i * 4)) & 0xf).toRadixString(16));
      buffer.write(((h2 >> (i * 4)) & 0xf).toRadixString(16));
    }
    final String block = buffer.toString(); // 16 chars
    return block * 4; // 64 chars, like a real digest
  }

  /// Dispatch by RPC name, mirroring what PostgREST would route to.
  Object? call(String fn, Map<String, dynamic> args) {
    switch (fn) {
      case 'admin_dashboard':
        return dashboard();
      case 'admin_users_page':
        return usersPage(
          query: '${args['p_query'] ?? ''}',
          limit: _int(args['p_limit'], 100),
          offset: _int(args['p_offset'], 0),
          sort: '${args['p_sort'] ?? 'newest'}',
        );
      case 'admin_list_subscriptions':
        return subscriptions(
          onlyActive: args['p_only_active'] == true,
          limit: _int(args['p_limit'], 200),
        );
      case 'admin_usage_daily':
        return usageDaily(days: _int(args['p_days'], 14));
      case 'admin_usage_top_users':
        return usageTopUsers(
          days: _int(args['p_days'], 7),
          limit: _int(args['p_limit'], 10),
        );
      case 'admin_recent_activity':
        return recentActivity(limit: _int(args['p_limit'], 20));
      case 'admin_promo_list':
        return promoCodes(limit: _int(args['p_limit'], 50));
      case 'admin_audit_list':
        return auditLog(limit: _int(args['p_limit'], 30));
      case 'admin_set_subscription':
        setSubscription(
          userId: '${args['p_user'] ?? ''}',
          active: args['p_active'] == true,
        );
        return null;
      case 'admin_promo_create':
        createPromoCodes(
          codes: (args['p_codes'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic code) => '$code')
              .toList(growable: false),
          note: '${args['p_note'] ?? ''}',
        );
        return null;
      case 'admin_promo_revoke':
        revokePromoCode(sha256: '${args['p_sha256'] ?? ''}');
        return null;
      case 'admin_ping':
        return <String, dynamic>{
          'ok': true,
          'server_time': _iso(DateTime.now().toUtc()),
        };
      case 'admin_recent_ai_requests':
        return recentAiRequests(limit: _int(args['p_limit'], 20));
      case 'admin_server_info':
        // The preview pretends every console migration is applied — the same
        // answer a healthy live project gives after 0025.
        return <String, dynamic>{
          'server_time': _iso(DateTime.now().toUtc()),
          'latest_migration_version': '20261201120000',
          'latest_migration_name': 'admin_recent_ai_requests',
          'migrations_applied': 25,
          'postgres_major': 17,
          'console_bundle': 'v2',
        };
      default:
        throw StateError('Unknown demo RPC $fn');
    }
  }

  static int _int(Object? value, int fallback) =>
      value is int ? value : (value is num ? value.round() : fallback);
}
