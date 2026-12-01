import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AdminAiRequest', () {
    test('reads what admin_recent_ai_requests returns', () {
      final AdminAiRequest row = AdminAiRequest.fromJson(<String, dynamic>{
        'user_id': '3f9c1e2a-7b1d-4c2e-9f0a-1b2c3d4e5f60',
        'display_name': 'Riya Das',
        'created_at': '2026-12-01T12:26:39.782+00:00',
        'action': 'doubt',
        'status': 'succeeded',
        'grounded': true,
        'sources': 6,
        'provider': 'google',
        'latency_ms': 6120,
      });
      expect(row.label, 'Riya Das');
      expect(row.studentId, isNotEmpty);
      expect(row.isDoubt, isTrue);
      expect(row.grounded, isTrue);
      expect(row.sources, 6);
      expect(row.latencyMs, 6120);
      expect(row.createdAt.year, 2026);
      // readDate() normalises to local time; compare the instant, not the zone.
      expect(
        row.createdAt.millisecondsSinceEpoch,
        DateTime.utc(2026, 12, 1, 12, 26, 39, 782).millisecondsSinceEpoch,
      );
    });

    test('a plain answer has no grounding fields and still parses', () {
      final AdminAiRequest row = AdminAiRequest.fromJson(<String, dynamic>{
        'user_id': '3f9c1e2a-7b1d-4c2e-9f0a-1b2c3d4e5f60',
        'display_name': '',
        'created_at': '2026-12-01T12:26:39.782+00:00',
        'action': 'scan',
        'status': 'succeeded',
        'provider': 'google',
      });
      expect(row.grounded, isNull);
      expect(row.sources, isNull);
      expect(row.latencyMs, isNull);
      expect(row.isDoubt, isFalse);
      expect(row.label, startsWith('Student '));
    });
  });

  group('AdminDemoConsole.recentAiRequests', () {
    test('answers newest first, honours the limit and mixes grounded rows',
        () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final List<AdminAiRequest> rows = await console.recentAiRequests();
      expect(rows.length, greaterThan(3));
      for (int i = 1; i < rows.length; i++) {
        expect(rows[i - 1].createdAt.isAfter(rows[i].createdAt), isTrue,
            reason: 'row $i must be older than the one before it');
      }
      expect(rows.where((AdminAiRequest r) => r.grounded == true), isNotEmpty);
      expect(rows.where((AdminAiRequest r) => r.grounded == null), isNotEmpty);
      expect(rows.every((AdminAiRequest r) => r.label.isNotEmpty), isTrue);
      expect((await console.recentAiRequests(limit: 2)).length, 2);
    });

    test('serverInfo keeps the preview in step with the new migration name',
        () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final AdminServerInfo info = await console.serverInfo();
      expect(info.latestMigrationName, 'admin_recent_ai_requests');
      expect(info.isInStep, isTrue);
    });
  });
}
