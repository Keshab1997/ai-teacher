import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The owner and the students are in West Bengal (India). Every prompt the
/// app sends must therefore carry the same regional rule: West Bengal Bangla
/// (`পানি`, never a bare `জল`) and an Indian context — unless the student's
/// profile says NCTB, in which case only the textbook content is Bangladeshi.
void main() {
  group('TeacherPrompts.regional', () {
    test('Bangla: West Bengal vocabulary and an Indian context', () {
      final String rule = TeacherPrompts.regional('bn');
      // The vocabulary the owner asked for — water is পানি, not জল.
      expect(rule, contains('পানি'));
      expect(rule, contains('"জল" নয়'));
      expect(rule, contains('তাড়াতাড়ি'));
      expect(rule, contains('জলদি নয়'));
      // Indian context.
      expect(rule, contains('পশ্চিমবঙ্গ'));
      expect(rule, contains('₹'));
      expect(rule, contains('মাধ্যমিক'));
    });

    test('Bangla: compound words that legitimately contain জল stay allowed',
        () {
      final String rule = TeacherPrompts.regional('bn');
      expect(rule, contains('জলচক্র'));
      expect(rule, contains('জলবায়ু'));
    });

    test('English and every other language: India context', () {
      for (final String code in <String>['en', '', 'hi', 'ta', 'es']) {
        final String rule = TeacherPrompts.regional(code);
        expect(rule, contains('India'), reason: code);
        expect(rule, contains('West Bengal'), reason: code);
        expect(rule, contains('₹'), reason: code);
        expect(rule, contains('Madhyamik'), reason: code);
      }
    });

    test('an NCTB profile keeps the textbook Bangladeshi, never the language',
        () {
      expect(TeacherPrompts.regional('bn'), contains('NCTB'));
      expect(TeacherPrompts.regional('en'), contains('NCTB'));
    });
  });

  group('every student-facing system prompt carries the regional rule', () {
    test('TeacherPrompts.system in Bangla, English and other languages', () {
      for (final String code in <String>['bn', 'en', '', 'hi']) {
        final String system = TeacherPrompts.system(code);
        expect(
          system,
          contains(TeacherPrompts.regional(code)),
          reason: 'system($code) must include the regional rule',
        );
      }
    });

    test('the Bangla persona still reads as Deepa Sarkar', () {
      final String system = TeacherPrompts.system('bn');
      expect(system, contains('দীপা সরকার'));
      expect(system, contains('পানি'));
    });
  });
}
