import 'dart:io';

import 'package:ai_teacher/services/syllabus_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final String asset = File(SyllabusCatalog.nctbAssetPath).readAsStringSync();

  group('bundled NCTB contents', () {
    test(
        'every book is well formed and its chapters are numbered 1..n in order',
        () {
      final catalog = SyllabusCatalog.parse(asset);
      expect(catalog.source, 'asset');
      expect(catalog.books, isNotEmpty);
      int withChapters = 0;
      for (final book in catalog.books) {
        expect(book.id, startsWith('nctb-'), reason: book.id);
        expect(book.titleBn, isNotEmpty, reason: book.id);
        expect(book.subject, isNotEmpty, reason: book.id);
        expect(book.classLevels, isNotEmpty, reason: book.id);
        if (book.chapters.isEmpty) continue;
        withChapters++;
        for (var i = 0; i < book.chapters.length; i++) {
          final chapter = book.chapters[i];
          expect(chapter.no, i + 1, reason: '${book.id} #${chapter.no}');
          expect(chapter.nameBn.trim(), isNotEmpty,
              reason: '${book.id} #${chapter.no}');
        }
      }
      expect(withChapters, greaterThanOrEqualTo(14));
    });

    test('the 2026 class 9-10 set carries the full chapter lists', () {
      final catalog = SyllabusCatalog.parse(asset);
      SyllabusBook byId(String id) =>
          catalog.books.firstWhere((SyllabusBook b) => b.id == id);
      expect(byId('nctb-9-10-math').chapters.length, 17);
      expect(byId('nctb-9-10-math').chapters[0].nameBn, 'বাস্তব সংখ্যা');
      expect(byId('nctb-9-10-higher-math').chapters.length, 14);
      expect(byId('nctb-9-10-physics').chapters.length, 14);
      expect(byId('nctb-9-10-chemistry').chapters.length, 14);
      expect(byId('nctb-9-10-biology').chapters.length, 14);
      expect(byId('nctb-9-10-bgs').chapters.length, 15);
      expect(byId('nctb-9-10-history').chapters.length, 13);
      expect(byId('nctb-9-10-geography').chapters.length, 10);
      expect(byId('nctb-9-10-ict').chapters.length, 4);
      expect(byId('nctb-9-10-bangla-goddo').chapters.length, 26);
      expect(byId('nctb-9-10-bangla-pody').chapters.length, 28);
      expect(byId('nctb-9-10-bangla-grammar').chapters.length, 16);
      expect(byId('nctb-9-10-eft').chapters.length, 16);
      expect(byId('nctb-9-10-eft').chapterWord, 'Unit');
      expect(byId('nctb-9-10-bangla-goddo').chapterWord, 'গদ্য');
    });

    test('books for a class year and subject are found however they were typed',
        () {
      final catalog = SyllabusCatalog.parse(asset);
      List<String> ids(List<SyllabusBook> books) =>
          books.map((SyllabusBook b) => b.id).toList();

      expect(
        ids(catalog.forClassSubject(classLevel: '৯ম দশম', subject: 'গণিত')),
        ['nctb-9-10-math'],
      );
      expect(
        ids(catalog.forClassSubject(
            classLevel: 'Class 10', subject: 'General Math')),
        ['nctb-9-10-math'],
      );
      expect(
        ids(catalog.forClassSubject(classLevel: '৯', subject: 'পদার্থবিজ্ঞান')),
        ['nctb-9-10-physics'],
      );
      expect(
        ids(catalog.forClassSubject(
            classLevel: '৭', subject: 'Digital Technology')),
        ['nctb-7-ict'],
      );
      expect(
        ids(catalog.forClassSubject(classLevel: '৮ম', subject: 'বাংলা')),
        [
          'nctb-8-bangla-sahitya-konika',
          'nctb-8-bangla-anandapath',
          'nctb-8-bangla-grammar'
        ],
      );
      expect(catalog.forClassSubject(classLevel: '১১', subject: 'Physics'),
          isEmpty);
      expect(
          catalog.forClassSubject(classLevel: '', subject: 'Physics'), isEmpty);
      expect(
          catalog.forClassSubject(classLevel: '৯', subject: 'ধর্ম').length, 4);
    });

    test('subject and class spellings resolve to catalog keys', () {
      expect(SyllabusCatalog.resolveSubject('পদার্থবিজ্ঞান'), 'Physics');
      expect(SyllabusCatalog.resolveSubject('জীব বিজ্ঞান'), 'Biology');
      expect(SyllabusCatalog.resolveSubject('General Math'), 'Mathematics');
      expect(SyllabusCatalog.resolveSubject('Bangla'), 'Bengali');
      expect(SyllabusCatalog.resolveSubject('ইতিহাস ও বিশ্বসভ্যতা'), 'History');
      expect(
          SyllabusCatalog.resolveSubject('ভূগোল'), 'Geography & Environment');
      expect(
          SyllabusCatalog.resolveSubject('ধর্ম'), 'Religion & Moral Education');
      expect(SyllabusCatalog.resolveSubject('Physics'), 'Physics');
      expect(SyllabusCatalog.resolveSubject(''), '');
      expect(SyllabusCatalog.classLevelOf('৯'), 9);
      expect(SyllabusCatalog.classLevelOf('Class 7'), 7);
      expect(SyllabusCatalog.classLevelOf('৯ম দশম শ্রেণি'), 9);
      expect(SyllabusCatalog.classLevelOf('10'), 10);
      expect(SyllabusCatalog.classLevelOf('কোনো শ্রেণি নেই'), isNull);
      expect(SyllabusCatalog.classLevelOf('13'), isNull);
    });

    test('higher mathematics and Bangla are subjects of their own', () {
      final catalog = SyllabusCatalog.parse(asset);
      expect(
        catalog
            .forClassSubject(classLevel: '৯', subject: 'উচ্চতর গণিত')
            .map((SyllabusBook b) => b.id),
        ['nctb-9-10-higher-math'],
      );
      expect(
          catalog.forClassSubject(classLevel: '৯', subject: 'বাংলা').length, 4);
      expect(
          catalog.forClassSubject(classLevel: '৯', subject: 'English').length,
          2);
    });

    test('digits convert both ways', () {
      expect(SyllabusCatalog.bnDigits(17), '১৭');
      expect(SyllabusCatalog.bnDigits('0/12'), '০/১২');
      expect(SyllabusCatalog.asciiDigits('১২'), '12');
      expect(SyllabusCatalog.asciiDigits('abc'), 'abc');
    });

    test('class labels read as the student expects', () {
      final catalog = SyllabusCatalog.parse(asset);
      SyllabusBook byId(String id) =>
          catalog.books.firstWhere((SyllabusBook b) => b.id == id);
      expect(byId('nctb-9-10-math').classLevelsLabel(true), '৯ম–১০ম');
      expect(byId('nctb-9-10-math').classLevelsLabel(false), 'Class 9–10');
      expect(byId('nctb-6-math').classLevelsLabel(true), '৬ষ্ঠ');
      expect(byId('nctb-8-math').classLevelsLabel(false), 'Class 8');
    });
  });

  group('bundled WBBSE contents', () {
    final String wbbse = File(SyllabusCatalog.assetPath).readAsStringSync();
    final SyllabusCatalog catalog = SyllabusCatalog.parse(wbbse);

    test('is the default asset; NCTB is chosen only by an NCTB board', () {
      expect(SyllabusCatalog.assetPath, SyllabusCatalog.wbbseAssetPath);
      expect(
          SyllabusCatalog.assetPathFor(null), SyllabusCatalog.wbbseAssetPath);
      expect(SyllabusCatalog.assetPathFor('WBBSE'),
          SyllabusCatalog.wbbseAssetPath);
      expect(SyllabusCatalog.assetPathFor(''), SyllabusCatalog.wbbseAssetPath);
      expect(SyllabusCatalog.assetPathFor(' nctb '),
          SyllabusCatalog.nctbAssetPath);
      expect(SyllabusCatalog.boardKey('NCTB'), 'NCTB');
      expect(SyllabusCatalog.boardKey('CBSE'), 'WBBSE');
      expect(SyllabusCatalog.boardNameBn('WBBSE'),
          'পশ্চিমবঙ্গ মধ্যশিক্ষা পর্ষদের');
      expect(SyllabusCatalog.boardNameBn('NCTB'), 'এনসিটিবি');
    });

    test('every book is well formed and numbered 1..n', () {
      expect(catalog.books.length, greaterThanOrEqualTo(40));
      for (final book in catalog.books) {
        expect(book.id, startsWith('wbbse-'), reason: book.id);
        expect(book.titleBn, isNotEmpty, reason: book.id);
        expect(book.classLevels, isNotEmpty, reason: book.id);
        for (var i = 0; i < book.chapters.length; i++) {
          expect(book.chapters[i].no, i + 1, reason: '${book.id} #${i + 1}');
          expect(book.chapters[i].nameBn.trim(), isNotEmpty,
              reason: '${book.id} #${i + 1}');
        }
      }
    });

    test('classes 6-8 carry the WBBSE reader, grammar, math and science books',
        () {
      List<String> ids(int level, String subject) => catalog
          .forClassSubject(classLevel: '$level', subject: subject)
          .map((SyllabusBook b) => b.id)
          .toList();
      expect(ids(6, 'বাংলা'), [
        'wbbse-6-sahityamela',
        'wbbse-6-hajabarala',
        'wbbse-6-bhashacharcha',
      ]);
      expect(ids(7, 'Bengali'), [
        'wbbse-7-sahityamela',
        'wbbse-7-maku',
        'wbbse-7-bhashacharcha',
      ]);
      expect(ids(8, 'Bengali'), contains('wbbse-8-potherpanchali'));
      expect(ids(6, 'English'), ['wbbse-6-blossoms']);
      expect(ids(8, 'গণিত'), ['wbbse-8-ganitprabha']);
      expect(ids(8, 'গণিতপ্রভা'), ['wbbse-8-ganitprabha']);
      expect(ids(6, 'পরিবেশ ও বিজ্ঞান'), ['wbbse-6-paribesh']);
      expect(ids(7, 'Science'), ['wbbse-7-paribesh']);
      expect(ids(6, 'অতীত ও ঐতিহ্য'), ['wbbse-6-atit']);
      expect(ids(6, 'History'), ['wbbse-6-atit']);
      expect(ids(6, 'আমাদের পৃথিবী'), ['wbbse-6-prithibi']);
      expect(ids(6, 'Geography'), ['wbbse-6-prithibi']);
      expect(ids(6, 'Geography & Environment'), ['wbbse-6-prithibi']);
    });

    test('chapter counts match the printed সূচিপত্র', () {
      SyllabusBook byId(String id) =>
          catalog.books.firstWhere((SyllabusBook b) => b.id == id);
      expect(byId('wbbse-6-sahityamela').chapters.length, 29);
      expect(byId('wbbse-6-sahityamela').chapters.first.nameBn,
          'ভরদুপুরে — নীরেন্দ্রনাথ চক্রবর্তী');
      expect(byId('wbbse-6-ganitprabha').chapters.length, 28);
      expect(byId('wbbse-6-blossoms').chapters.length, 13);
      expect(byId('wbbse-7-sahityamela').chapters.length, 35);
      expect(byId('wbbse-7-ganitprabha').chapters.length, 24);
      expect(byId('wbbse-8-sahityamela').chapters.length, 31);
      expect(byId('wbbse-8-ganitprabha').chapters.length, 24);
      expect(byId('wbbse-8-bhashacharcha').chapters.length, 11);
      expect(byId('wbbse-9-sahityasanchayan').chapters.length, 26);
      expect(byId('wbbse-9-bliss').chapters.length, 13);
      expect(byId('wbbse-9-ganitprakash').chapters.length, 23);
      expect(byId('wbbse-10-sahityasanchayan').chapters.length, 27);
      expect(byId('wbbse-10-bliss').chapters.length, 8);
      expect(byId('wbbse-10-ganitprakash').chapters.length, 18);
      expect(byId('wbbse-9-physical-science').chapters.length, 7);
      expect(byId('wbbse-10-physical-science').chapters.length, 8);
      expect(byId('wbbse-9-life-science').chapters.length, 5);
      expect(byId('wbbse-10-life-science').chapters.length, 5);
      expect(byId('wbbse-9-geography').chapters.length, 8);
      expect(byId('wbbse-10-geography').chapters.length, 6);
      expect(byId('wbbse-9-history').chapters.length, 7);
      expect(byId('wbbse-10-history').chapters.length, 8);
    });

    test('9-10 science and social books are labelled as web-sourced', () {
      for (final book in catalog.books.where((SyllabusBook b) =>
          b.classLevels.contains(9) || b.classLevels.contains(10))) {
        final webSourced = <String>{
          'Physical Science',
          'Life Science',
          'History',
          'Geography & Environment',
        }.contains(book.subject);
        expect(book.edition.contains('ওয়েব-উৎস'), webSourced, reason: book.id);
      }
    });

    test('the বাংলা chip lists every reader of the class, as typed', () {
      expect(
        catalog
            .forClassSubject(classLevel: '৯ম', subject: 'বাংলা')
            .map((SyllabusBook b) => b.id),
        ['wbbse-9-sahityasanchayan', 'wbbse-9-shonku'],
      );
      expect(
        catalog
            .forClassSubject(classLevel: '10', subject: 'Bangla')
            .map((SyllabusBook b) => b.id),
        ['wbbse-10-sahityasanchayan', 'wbbse-10-koni'],
      );
      expect(
        catalog
            .forClassSubject(classLevel: '৯', subject: 'ভৌতবিজ্ঞান')
            .single
            .id,
        'wbbse-9-physical-science',
      );
      expect(
        catalog
            .forClassSubject(classLevel: '১০', subject: 'জীবনবিজ্ঞান')
            .single
            .id,
        'wbbse-10-life-science',
      );
      expect(
        catalog.forClassSubject(classLevel: '৯', subject: 'ভূগোল').single.id,
        'wbbse-9-geography',
      );
      expect(
          catalog.forClassSubject(classLevel: '৯', subject: 'Physics'), isEmpty,
          reason:
              'WBBSE calls it Physical Science; Physics stays an NCTB word');
      expect(
          catalog.forClassSubject(classLevel: '১১', subject: 'বাংলা'), isEmpty);
    });

    test('whole-book readers carry one row instead of invented chapters', () {
      SyllabusBook byId(String id) =>
          catalog.books.firstWhere((SyllabusBook b) => b.id == id);
      for (final id in <String>[
        'wbbse-6-hajabarala',
        'wbbse-7-maku',
        'wbbse-8-potherpanchali',
        'wbbse-9-shonku',
        'wbbse-10-koni',
      ]) {
        expect(byId(id).chapters.length, 1, reason: id);
        expect(byId(id).chapters.single.nameBn, 'পূর্ণাঙ্গ গ্রন্থ');
        expect(byId(id).edition, contains('—'), reason: '$id names its author');
      }
    });
  });

  group('admin override', () {
    const String override = '''
      {"books":[
        {"id":"nctb-9-10-math","classLevels":[9,10],"subject":"Mathematics",
         "titleBn":"গণিত","chapters":[
           {"no":2,"nameBn":"খ"},
           {"no":"১","nameBn":"ক","nameEn":"Ka"},
           {"no":3,"nameBn":"   "},
           {"no":0,"nameBn":"শূন্য"}]},
        {"id":"nctb-9-10-extra","classLevels":9,"subject":"Mathematics",
         "titleBn":"বাড়তি বই","chapters":[{"no":1,"nameBn":"এক"}]},
        {"id":"","titleBn":"পরিচয়হীন"}
       ],"remove":["nctb-9-10-ict"]}
    ''';

    test(
        'a known id replaces the bundled book, a new id is added, remove drops one',
        () {
      final catalog = SyllabusCatalog.parse(asset, overrideJson: override);
      expect(catalog.source, 'asset+override');
      final ids = catalog.books.map((SyllabusBook b) => b.id).toList();
      expect(ids, contains('nctb-9-10-extra'));
      expect(ids, isNot(contains('nctb-9-10-ict')));
      expect(ids.where((String id) => id.isEmpty), isEmpty);

      final math = catalog.books
          .firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-math');
      expect(math.chapters.length, 2);
      expect(math.chapters[0].no, 1);
      expect(math.chapters[0].nameBn, 'ক');
      expect(math.chapters[0].nameEn, 'Ka');
      expect(math.chapters[1].nameBn, 'খ');

      final listed = catalog
          .forClassSubject(classLevel: '৯', subject: 'Mathematics')
          .map((SyllabusBook b) => b.id)
          .toList();
      expect(listed, ['nctb-9-10-math', 'nctb-9-10-extra']);
    });

    test('a broken override changes nothing', () {
      final catalog = SyllabusCatalog.parse(asset, overrideJson: '{"books": [');
      expect(catalog.source, 'asset');
      final math = catalog.books
          .firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-math');
      expect(math.chapters.length, 17);
      expect(SyllabusCatalog.parse(asset, overrideJson: '   ').source, 'asset');
    });

    test('a bare list of books is accepted too', () {
      final catalog = SyllabusCatalog.parse(
        asset,
        overrideJson:
            '[{"id":"nctb-9-10-eft","classLevels":[9,10],"subject":"English","titleBn":"English For Today","chapters":[{"no":1,"nameBn":"Only unit"}]}]',
      );
      final eft =
          catalog.books.firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-eft');
      expect(eft.chapters.length, 1);
      expect(eft.chapterWord, 'অধ্যায়',
          reason: 'a replacement carries its own chapterWord');
    });

    test('settings round-trip the override', () async {
      final prefs = await _prefs();
      await prefs.setString('x', override);
      expect(prefs.getString('x'), override);
    });
  });

  group('read marks', () {
    test('toggle marks and unmarks a chapter and counts per book', () async {
      final store = SyllabusReadStore();
      final book = SyllabusCatalog.parse(asset)
          .books
          .firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-math');
      expect(store.countFor(book), 0);
      await store.toggle(book.id, 3, prefs: await _prefs());
      expect(store.isRead(book.id, 3), isTrue);
      expect(store.countFor(book), 1);
      await store.toggle(book.id, 3, prefs: await _prefs());
      expect(store.isRead(book.id, 3), isFalse);
      expect(store.countFor(book), 0);
      expect(SyllabusReadStore.keyFor('b', 2), 'b/2');
    });
  });
}

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return SharedPreferences.getInstance();
}
