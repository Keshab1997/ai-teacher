/// The ready-made pictures: textbook-style drawings, Bangla labels, bundled
/// with the app. Madam picks one by id when the topic matches; if she does
/// not, [HubDiagramLibrary.match] finds one from the student's own question.
/// A picture costs no tokens, works offline and is always anatomically right
/// — which a generated sketch is not.
class HubDiagramLibraryEntry {
  const HubDiagramLibraryEntry({
    required this.id,
    required this.titleBn,
    required this.titleEn,
    required this.keywords,
    this.aliases = const <String>[],
  });

  final String id;
  final String titleBn;
  final String titleEn;

  /// Lower-case phrases that mean "this picture helps" — Bangla and English.
  final List<String> keywords;

  /// Other ids a model might have written for the same picture.
  final List<String> aliases;

  String get asset => 'assets/diagrams/$id.svg';
}

class HubDiagramLibrary {
  const HubDiagramLibrary._();

  static const List<HubDiagramLibraryEntry> all = <HubDiagramLibraryEntry>[
    HubDiagramLibraryEntry(
      id: 'plant_cell',
      titleBn: 'উদ্ভিদ কোষের গঠন',
      titleEn: 'Plant cell',
      keywords: <String>[
        'উদ্ভিদ কোষ',
        'উদ্ভিদকোষ',
        'plant cell',
        'কোষপ্রাচীর',
        'cell wall'
      ],
      aliases: <String>['plantcell', 'cell_plant'],
    ),
    HubDiagramLibraryEntry(
      id: 'animal_cell',
      titleBn: 'প্রাণীকোষের গঠন',
      titleEn: 'Animal cell',
      keywords: <String>['প্রাণীকোষ', 'প্রাণী কোষ', 'animal cell'],
      aliases: <String>['animalcell', 'cell_animal'],
    ),
    HubDiagramLibraryEntry(
      id: 'photosynthesis_leaf',
      titleBn: 'পাতায় সালোকসংশ্লেষণ',
      titleEn: 'Photosynthesis in a leaf',
      keywords: <String>['সালোকসংশ্লেষ', 'photosynthesis'],
      aliases: <String>['photosynthesis', 'leaf'],
    ),
    HubDiagramLibraryEntry(
      id: 'human_heart',
      titleBn: 'মানব হৃদপিণ্ড',
      titleEn: 'Human heart',
      keywords: <String>['হৃদপিণ্ড', 'হৃৎপিণ্ড', 'heart'],
      aliases: <String>['heart'],
    ),
    HubDiagramLibraryEntry(
      id: 'flower_parts',
      titleBn: 'ফুলের অংশসমূহ',
      titleEn: 'Parts of a flower',
      keywords: <String>[
        'ফুলের গঠন',
        'ফুলের অংশ',
        'পুংকেশর',
        'স্ত্রীকেশর',
        'flower'
      ],
      aliases: <String>['flower'],
    ),
    HubDiagramLibraryEntry(
      id: 'water_cycle',
      titleBn: 'জলচক্র',
      titleEn: 'Water cycle',
      keywords: <String>['জলচক্র', 'water cycle', 'বৃষ্টিচক্র'],
      aliases: <String>['watercycle'],
    ),
    HubDiagramLibraryEntry(
      id: 'solar_system',
      titleBn: 'সৌরজগৎ',
      titleEn: 'The solar system',
      keywords: <String>[
        'সৌরজগৎ',
        'সৌর জগৎ',
        'solar system',
        'গ্রহের',
        'গ্রহগুলো',
        'planet',
      ],
      aliases: <String>['solarsystem', 'planets'],
    ),
    HubDiagramLibraryEntry(
      id: 'plant_parts',
      titleBn: 'উদ্ভিদের অংশসমূহ',
      titleEn: 'Parts of a plant',
      keywords: <String>[
        'উদ্ভিদের অংশ',
        'উদ্ভিদের গঠন',
        'parts of a plant',
        'plant parts'
      ],
      aliases: <String>['plant', 'plantparts'],
    ),
    HubDiagramLibraryEntry(
      id: 'human_eye',
      titleBn: 'মানব চক্ষু',
      titleEn: 'Human eye',
      keywords: <String>[
        'চক্ষু',
        'চোখের গঠন',
        'চোখ',
        'human eye',
        'রেটিনা',
        'retina'
      ],
      aliases: <String>['eye'],
    ),
    HubDiagramLibraryEntry(
      id: 'digestive_system',
      titleBn: 'মানব পাচনতন্ত্র',
      titleEn: 'Human digestive system',
      keywords: <String>[
        'পাচনতন্ত্র',
        'পাচন তন্ত্র',
        'digestive system',
        'পাকস্থলী',
        'অন্ত্র'
      ],
      aliases: <String>['digestion', 'digestive'],
    ),
    HubDiagramLibraryEntry(
      id: 'respiratory_system',
      titleBn: 'মানব শ্বসনতন্ত্র',
      titleEn: 'Human respiratory system',
      keywords: <String>[
        'শ্বসনতন্ত্র',
        'শ্বাসতন্ত্র',
        'respiratory system',
        'ফুসফুস',
        'শ্বাস'
      ],
      aliases: <String>['respiration', 'respiratory'],
    ),
    HubDiagramLibraryEntry(
      id: 'neuron',
      titleBn: 'স্নায়ুকোশ',
      titleEn: 'Neuron (nerve cell)',
      keywords: <String>['স্নায়ুকোষ', 'নিউরন', 'neuron', 'nerve cell'],
      aliases: <String>['nerve', 'nervecell'],
    ),
    HubDiagramLibraryEntry(
      id: 'electric_circuit',
      titleBn: 'বিদ্যুৎ বর্তনী',
      titleEn: 'Electric circuit',
      keywords: <String>[
        'বিদ্যুৎ বর্তনী',
        'বর্তনী',
        'electric circuit',
        'circuit diagram',
        'সার্কিট'
      ],
      aliases: <String>['circuit'],
    ),
    HubDiagramLibraryEntry(
      id: 'light_reflection',
      titleBn: 'আলোর পরাবর্তন',
      titleEn: 'Reflection of light',
      keywords: <String>[
        'পরাবর্তন',
        'reflection of light',
        'আয়না',
        'mirror',
        'আপতন কোণ'
      ],
      aliases: <String>['reflection', 'mirror'],
    ),
    HubDiagramLibraryEntry(
      id: 'earth_layers',
      titleBn: 'পৃথিবীর স্তরসমূহ',
      titleEn: 'Layers of the earth',
      keywords: <String>[
        'পৃথিবীর স্তর',
        'ভূমণ্ডলের গঠন',
        'layers of the earth',
        'ম্যান্টল',
        'ভূ-কেন্দ্র',
        'earth layers'
      ],
      aliases: <String>['earth', 'earthlayers'],
    ),
    HubDiagramLibraryEntry(
      id: 'dna',
      titleBn: 'ডিএনএ-র গঠন',
      titleEn: 'DNA double helix',
      keywords: <String>['ডিএনএ', 'dna', 'জিনের', 'genes'],
      aliases: <String>['dnahelix'],
    ),
    // ---- physics ----------------------------------------------------------
    HubDiagramLibraryEntry(
      id: 'lever',
      titleBn: 'দণ্ডক (সরল যন্ত্র)',
      titleEn: 'Lever',
      keywords: <String>[
        'দণ্ডক',
        'লিভার',
        'lever',
        'সরল যন্ত্র',
        'simple machine'
      ],
      aliases: <String>['class1lever', 'lever1'],
    ),
    HubDiagramLibraryEntry(
      id: 'fixed_pulley',
      titleBn: 'স্থির কপিকল',
      titleEn: 'Fixed pulley',
      keywords: <String>['কপিকল', 'pulley', 'চাকাযন্ত্র'],
      aliases: <String>['pulley', 'singlepulley'],
    ),
    HubDiagramLibraryEntry(
      id: 'convex_lens',
      titleBn: 'উত্তল লেন্সে আলোক রশ্মির পথ',
      titleEn: 'Convex lens ray diagram',
      keywords: <String>[
        'উত্তল লেন্স',
        'convex lens',
        'লেন্সে',
        'প্রতিবিম্ব',
        'ফোকাস',
        'lens'
      ],
      aliases: <String>['lens', 'convexlens', 'lensray'],
    ),
    HubDiagramLibraryEntry(
      id: 'bar_magnet',
      titleBn: 'দণ্ড চুম্বকের চুম্বক ক্ষেত্র',
      titleEn: 'Bar magnet field lines',
      keywords: <String>[
        'চুম্বক ক্ষেত্র',
        'দণ্ড চুম্বক',
        'bar magnet',
        'magnetic field',
        'magnet'
      ],
      aliases: <String>['magnet', 'barmagnet'],
    ),
    // ---- maths ------------------------------------------------------------
    HubDiagramLibraryEntry(
      id: 'triangle_types',
      titleBn: 'ত্রিভুজের প্রকার',
      titleEn: 'Types of triangles',
      keywords: <String>[
        'ত্রিভুজের প্রকার',
        'সমবাহু',
        'সমদ্বিবাহু',
        'বিষমবাহু',
        'triangle',
        'equilateral',
        'isosceles'
      ],
      aliases: <String>['triangles', 'trianglekind'],
    ),
    HubDiagramLibraryEntry(
      id: 'circle_parts',
      titleBn: 'বৃত্তের অংশসমূহ',
      titleEn: 'Parts of a circle',
      keywords: <String>[
        'বৃত্তের',
        'পরিধি',
        'ব্যাসার্ধ',
        'বৃত্তচাপ',
        'স্পর্শক',
        'circle',
        'radius',
        'diameter',
        'chord'
      ],
      aliases: <String>['circle', 'circleparts'],
    ),
    HubDiagramLibraryEntry(
      id: 'pythagoras_theorem',
      titleBn: 'পিথাগোরাসের উপপাদ্য',
      titleEn: 'Pythagoras theorem',
      keywords: <String>['পিথাগোরাস', 'pythagoras', 'অতিভুজ'],
      aliases: <String>['pythagoras', 'pythagorean'],
    ),
    HubDiagramLibraryEntry(
      id: 'cartesian_plane',
      titleBn: 'স্থানাঙ্ক ব্যবস্থা',
      titleEn: 'Cartesian plane',
      keywords: <String>[
        'স্থানাঙ্ক',
        'কার্তেসীয়',
        'cartesian',
        'coordinate',
        'graph paper',
      ],
      aliases: <String>['coordinates', 'plane', 'xyplane'],
    ),
    // ---- geography --------------------------------------------------------
    HubDiagramLibraryEntry(
      id: 'rock_cycle',
      titleBn: 'শিলা চক্র',
      titleEn: 'Rock cycle',
      keywords: <String>[
        'শিলা চক্র',
        'আগ্নেয় শিলা',
        'পাললিক শিলা',
        'রূপান্তরিত শিলা',
        'rock cycle',
        'igneous',
        'sedimentary'
      ],
      aliases: <String>['rocks', 'rockcycle'],
    ),
    HubDiagramLibraryEntry(
      id: 'atmosphere_layers',
      titleBn: 'বায়ুমণ্ডলের স্তর',
      titleEn: 'Layers of the atmosphere',
      keywords: <String>[
        'বায়ুমণ্ডল',
        'সমতাপমণ্ডল',
        'স্ট্রেটোমণ্ডল',
        'ওজোন স্তর',
        'atmosphere',
        'troposphere',
        'stratosphere'
      ],
      aliases: <String>['atmosphere', 'atmospherelayers'],
    ),
    HubDiagramLibraryEntry(
      id: 'volcano',
      titleBn: 'আগ্নেয় পর্বতের গঠন',
      titleEn: 'Volcano',
      keywords: <String>[
        'আগ্নেয় পর্বত',
        'আগ্নেয়',
        'volcano',
        'lava',
        'লাভা',
        'magma'
      ],
      aliases: <String>['volcano'],
    ),
    HubDiagramLibraryEntry(
      id: 'river_course',
      titleBn: 'নদীর গতিপথ',
      titleEn: 'River course',
      keywords: <String>[
        'নদীর গতিপথ',
        'নদী',
        'river',
        'ব-দ্বীপ',
        'বদ্বীপ',
        'মোহনা',
        'meander',
        'delta'
      ],
      aliases: <String>['river', 'rivercourse'],
    ),
  ];

  static HubDiagramLibraryEntry? byId(String id) {
    final key = id.trim().toLowerCase();
    for (final e in all) {
      if (e.id == key) return e;
    }
    return null;
  }

  /// An id a model wrote, in any of the spellings it tends to use
  /// ("plant-cell", "PlantCell", an alias) → the catalogue id, or null.
  static String? normaliseId(String raw) {
    final s = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    if (s.isEmpty) return null;
    for (final e in all) {
      if (e.id == s || e.aliases.contains(s)) return e.id;
    }
    final squashed = s.replaceAll('_', '');
    for (final e in all) {
      if (e.id.replaceAll('_', '') == squashed ||
          e.aliases.contains(squashed)) {
        return e.id;
      }
    }
    return null;
  }

  /// The one-line list the model chooses from, e.g. `plant_cell (উদ্ভিদ কোষ)`.
  static String catalogLine() =>
      all.map((e) => '${e.id} (${e.titleBn}; ${e.titleEn})').join(', ');

  /// The picture whose keyword appears in [text] (a student's question or
  /// Madam's answer), first catalogue entry wins; null when none does.
  static HubDiagramLibraryEntry? match(String text) {
    final t = text.toLowerCase();
    for (final e in all) {
      for (final k in e.keywords) {
        if (t.contains(k.toLowerCase())) return e;
      }
    }
    return null;
  }

  /// A picture for what Madam wrote rather than for what the student asked —
  /// for when she explained a topic without adding one herself. Only a word
  /// specific enough to be the topic (not a passing mention) counts, and only
  /// under a reply long enough to be an explanation.
  static HubDiagramLibraryEntry? matchAnswer(String text) {
    final t = text.toLowerCase();
    if (t.length < 120) return null;
    for (final e in all) {
      for (final k in e.keywords) {
        if (_specific(k) && t.contains(k.toLowerCase())) return e;
      }
    }
    return null;
  }

  /// Bangla words carry more per character: five of them (হৃদপিণ্ড) are as
  /// specific as eight Latin ones (photosynthesis).
  static bool _specific(String k) {
    if (k.isEmpty) return false;
    final bangla = k.runes.first >= 0x0900;
    return k.length >= (bangla ? 5 : 8);
  }
}
