import 'dart:convert';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:ai_teacher/models/teacher_answer.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/server_ai_transport.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  SupabaseSessionService session() => SupabaseSessionService(
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'public-anon',
      client: MockClient((_) async => http.Response(
          jsonEncode({
            'access_token': 'user-jwt',
            'refresh_token': 'refresh',
            'expires_in': 3600,
            'user': {'id': 'verified-user', 'is_anonymous': true}
          }),
          200)));
  test('server admin quota display is unlimited and clears on sign-out',
      () async {
    final auth = session();
    await auth.ensureSession();
    final entitlement = await EntitlementService.init(
        billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true));
    entitlement.bindServerGate(auth,
        client: MockClient((_) async => http.Response(
            jsonEncode({
              'admin': true,
              'premium': false,
              'scans_used': 20,
              'doubts_used': 30,
              'scan_limit': -1,
              'doubt_limit': -1
            }),
            200)));
    await entitlement.refreshServerGate();
    expect(entitlement.isServerAdmin, isTrue);
    expect(entitlement.hasUnlimitedScans, isTrue);
    expect(await entitlement.consume(MeteredFeature.scan), isTrue);
    expect(entitlement.scansUsedToday, 20);
    await auth.signOut();
    expect(entitlement.isServerAdmin, isFalse);
    expect(entitlement.hasAiAccess, isFalse);
    expect(entitlement.hasUnlimitedScans, isFalse);
    expect(entitlement.scansUsedToday, 0);
    entitlement.dispose();
    auth.dispose();
  });
  test('production default is server gated with no direct fallback', () {
    final service = AiTeacherService(session: session());
    expect(service.isServerGated, isTrue);
    expect(service.backend, isA<HubTeacherBackend>());
    expect((service.backend as HubTeacherBackend).transport, isNotNull);
    expect(HubTeacherBackend().isConfigured, isFalse);
  });
  test(
      'transport sends JWT and server metering identifiers, never Hub credentials',
      () async {
    var usage = 0;
    final transport = ServerAiTransport(
        session: session(),
        client: MockClient((req) async {
          expect(req.url.path, '/functions/v1/teacher-ai');
          expect(req.headers['Authorization'], 'Bearer user-jwt');
          expect(req.headers.containsKey('x-app-token'), isFalse);
          final row = jsonDecode(req.body) as Map<String, dynamic>;
          expect(row['action'], 'inspect');
          expect(row['study_id'], 'study-id');
          expect(row['request_id'], isNotEmpty);
          expect(row.containsKey('user_id'), isFalse);
          return http.Response(
              jsonEncode({
                'text': 'Plants',
                'usage': {},
                'provider': 'hub',
                'model': 'test'
              }),
              200);
        }))
      ..onUsage = () async {
        usage++;
      };
    expect(
        (await transport.complete(
                messages: [const AiMessage.user('plants')],
                action: 'inspect',
                studyId: 'study-id'))
            .text,
        'Plants');
    expect(usage, 1);
  });
  test('quota rejection is terminal and does not dispatch another request',
      () async {
    var calls = 0;
    final transport = ServerAiTransport(
        session: session(),
        client: MockClient((_) async {
          calls++;
          return http.Response('{"error":"premium_required"}', 402);
        }));
    await expectLater(
        transport
            .complete(messages: [const AiMessage.user('q')], action: 'doubt'),
        throwsA(isA<AiTeacherException>()
            .having((e) => e.stopFallback, 'terminal', true)));
    expect(calls, 1);
  });
  test('unconfigured transport fails without attempting direct Hub access',
      () async {
    final transport = ServerAiTransport(session: null);
    await expectLater(
        transport
            .complete(messages: [const AiMessage.user('q')], action: 'doubt'),
        throwsA(isA<AiTeacherException>()
            .having((e) => e.needsConfiguration, 'configuration', true)));
  });
  test(
      'SSE stream reassembles fragmented multi-byte Bangla chunks and emits done cleanly',
      () async {
    const rawSse =
        'event: meta\ndata: {"provider":"google","model":"gemini-3-flash-preview","attempts":1}\n\n'
        'event: delta\ndata: {"text":"নমস্কার! আমি দীপা সরকার। "}\n\n'
        'event: delta\ndata: {"text":"ওহমের সূত্র হলো V = IR।"}\n\n'
        'event: done\ndata: {"text":"নমস্কার! আমি দীপা সরকার। ওহমের সূত্র হলো V = IR।","provider":"google","model":"gemini-3-flash-preview","usage":{"total_tokens":38}}';
    final bytes = utf8.encode(rawSse);
    final chunks = <List<int>>[
      for (var i = 0; i < bytes.length; i += 17)
        bytes.sublist(i, i + 17 > bytes.length ? bytes.length : i + 17),
    ];
    final transport = ServerAiTransport(
      session: session(),
      client: MockClient.streaming((req, _) async {
        expect(req.url.path, '/functions/v1/teacher-ai');
        expect(req.headers['Accept'], 'text/event-stream');
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable(chunks),
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      }),
    );

    final events = await transport.stream(
      messages: const <AiMessage>[AiMessage.user('ওহমের সূত্র বুঝিয়ে দাও')],
      action: 'doubt',
    ).toList();

    expect(events.first.isMeta, isTrue);
    expect(events.last.isDone, isTrue);
    expect(
      events.last.accumulatedText,
      'নমস্কার! আমি দীপা সরকার। ওহমের সূত্র হলো V = IR।',
    );
  });
}
