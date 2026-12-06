/// Editable starter suggestions, not an official or exhaustive syllabus.
/// Schools, language choices and senior-secondary streams differ.
///
/// The app teaches Bangla-medium students, so the Bangladeshi board (NCTB)
/// comes first; the West Bengal and all-India boards stay for students
/// across the border.
class SubjectCatalog {
  const SubjectCatalog._();

  static const boards = <String>[
    'NCTB',
    'WBBSE',
    'WBCHSE',
    'CBSE',
    'ICSE',
    'ISC',
  ];

  static int? gradeOf(String value) {
    var normalized = value.trim();
    for (int i = 0; i < 10; i++) {
      normalized = normalized.replaceAll('০১২৩৪৫৬৭৮৯'[i], '$i');
    }
    final grade = int.tryParse(normalized.replaceFirst(
        RegExp(r'^(class|grade)\s*', caseSensitive: false), ''));
    return grade != null && grade >= 1 && grade <= 12 ? grade : null;
  }

  static List<String> suggestions(String board, String grade) {
    final level = gradeOf(grade);
    if (level == null) return const <String>[];
    if (board.trim().toUpperCase() == 'NCTB') {
      // Classes 6–10 share one book set; 9–10 add the group subjects.
      if (level <= 5) {
        return const <String>[
          'Bengali',
          'English',
          'Mathematics',
          'Science',
          'Bangladesh & Global Studies',
          'Religion & Moral Education',
        ];
      }
      if (level <= 8) {
        return const <String>[
          'Bengali',
          'English',
          'Mathematics',
          'Science',
          'Bangladesh & Global Studies',
          'Digital Technology',
          'Religion & Moral Education',
          'Agriculture',
          'Home Science',
          'ICT',
        ];
      }
      if (level <= 10) {
        return const <String>[
          'Bengali',
          'English',
          'Mathematics',
          'Bangladesh & Global Studies',
          'Science',
          'Physics',
          'Chemistry',
          'Biology',
          'Higher Mathematics',
          'History',
          'Geography & Environment',
          'Civics',
          'Economics',
          'Accountancy',
          'Business Entrepreneurship',
          'ICT',
          'Religion & Moral Education',
        ];
      }
      return const <String>[
        'Bengali',
        'English',
        'ICT',
        'Physics',
        'Chemistry',
        'Higher Mathematics',
        'Biology',
        'Economics',
        'Accountancy',
        'Business Entrepreneurship',
        'History',
        'Geography & Environment',
        'Civics',
      ];
    }
    final key = board.trim().toUpperCase();
    if (!boards.contains(key)) return const <String>[];
    if (level >= 11) {
      return const <String>[
        'English',
        'Bengali',
        'Hindi',
        'Physics',
        'Chemistry',
        'Biology',
        'Computer Science',
        'Accountancy',
        'Business Studies',
        'Economics',
        'History',
        'Geography',
        'Political Science',
        'Education',
        'Psychology',
        'Sociology',
        'Physical Education'
      ];
    }
    if (key == 'WBCHSE' || key == 'ISC') return const <String>[];
    if (key == 'WBBSE') {
      if (level <= 5) {
        return const <String>[
          'Bengali',
          'English',
          'Mathematics',
          'Environmental Studies'
        ];
      }
      if (level <= 8) {
        return const <String>[
          'Bengali',
          'English',
          'Mathematics',
          'Science',
          'History',
          'Geography',
          'Health and Physical Education'
        ];
      }
      return const <String>[
        'Bengali',
        'English',
        'Mathematics',
        'Physical Science',
        'Life Science',
        'History',
        'Geography'
      ];
    }
    if (level <= 5) {
      return const <String>[
        'English',
        'Hindi',
        'Bengali',
        'Mathematics',
        'Environmental Studies',
        'Computer Studies',
        'Art'
      ];
    }
    if (key == 'ICSE') {
      return const <String>[
        'English',
        'Hindi',
        'Bengali',
        'Mathematics',
        'Physics',
        'Chemistry',
        'Biology',
        'History and Civics',
        'Geography',
        'Computer Applications',
        'Economics',
        'Commercial Studies',
        'Art',
        'Physical Education'
      ];
    }
    return const <String>[
      'English',
      'Hindi',
      'Bengali',
      'Mathematics',
      'Science',
      'Social Science',
      'Sanskrit',
      'Computer Studies',
      'Information Technology',
      'Art',
      'Physical Education'
    ];
  }

  static String canonical(String value) {
    final trimmed = value.trim();
    for (final entry in _bangla.entries) {
      if (entry.key.toLowerCase() == trimmed.toLowerCase() ||
          entry.value == trimmed) {
        return entry.key;
      }
    }
    return trimmed;
  }

  static String label(String subject, bool bn) =>
      bn ? (_bangla[subject] ?? subject) : subject;

  /// Every subject name the catalog knows (English keys) — the fallback chip
  /// list when the student has neither picked subjects nor a board yet.
  static List<String> get known => _bangla.keys.toList(growable: false);
  static const _bangla = <String, String>{
    'English': 'ইংরেজি',
    'Bengali': 'বাংলা',
    'Mathematics': 'গণিত',
    'Higher Mathematics': 'উচ্চতর গণিত',
    'Bangladesh & Global Studies': 'বাংলাদেশ ও বিশ্বপরিচয়',
    'Digital Technology': 'ডিজিটাল প্রযুক্তি',
    'ICT': 'তথ্য ও যোগাযোগ প্রযুক্তি',
    'Religion & Moral Education': 'ধর্ম ও নৈতিক শিক্ষা',
    'Agriculture': 'কৃষিশিক্ষা',
    'Home Science': 'গার্হস্থ্য বিজ্ঞান',
    'Geography & Environment': 'ভূগোল ও পরিবেশ',
    'Civics': 'পৌরনীতি',
    'Business Entrepreneurship': 'ব্যবসায় উদ্যোগ',
    'Finance & Banking': 'ফিন্যান্স ও ব্যাংকিং',
    'Hindi': 'হিন্দি',
    'Environmental Studies': 'পরিবেশবিদ্যা',
    'Science': 'বিজ্ঞান',
    'History': 'ইতিহাস',
    'Geography': 'ভূগোল',
    'Physical Science': 'ভৌতবিজ্ঞান',
    'Life Science': 'জীবনবিজ্ঞান',
    'Physics': 'পদার্থবিদ্যা',
    'Chemistry': 'রসায়ন',
    'Biology': 'জীববিদ্যা',
    'Computer Science': 'কম্পিউটার সায়েন্স',
    'Computer Studies': 'কম্পিউটার শিক্ষা',
    'Computer Applications': 'কম্পিউটার অ্যাপ্লিকেশন',
    'Accountancy': 'হিসাববিজ্ঞান',
    'Business Studies': 'ব্যবসায় শিক্ষা',
    'Economics': 'অর্থনীতি',
    'Political Science': 'রাষ্ট্রবিজ্ঞান',
    'Education': 'শিক্ষাবিজ্ঞান',
    'Psychology': 'মনোবিজ্ঞান',
    'Sociology': 'সমাজবিজ্ঞান',
    'Physical Education': 'শারীরশিক্ষা',
    'Health and Physical Education': 'স্বাস্থ্য ও শারীরশিক্ষা',
    'History and Civics': 'ইতিহাস ও নাগরিকবিদ্যা',
    'Commercial Studies': 'বাণিজ্য শিক্ষা',
    'Social Science': 'সমাজবিজ্ঞান',
    'Sanskrit': 'সংস্কৃত',
    'Information Technology': 'তথ্যপ্রযুক্তি',
    'Art': 'চারুকলা',
  };
}
