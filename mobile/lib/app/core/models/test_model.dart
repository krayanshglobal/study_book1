class TestModel {
  final String id;
  final String title;
  final String description;
  final String testType; // "practice" or "final"
  final String classLevel;
  final String subject;
  final String scheduledDate;
  final String dedicationDate;
  final String startTime;
  final String endDate;
  final String endTime;
  final int durationMinutes;
  final bool negativeMarking;
  final List<String> questionIds;
  final bool isPublished;
  final double? unlockScoreRequired;
  final String? prerequisiteTestId;
  final bool premiumOnly;

  // Student specific flags attached by API
  final double? myScore;
  final String? myAttemptId;
  final String? mySubmittedAt;
  final bool locked;
  final bool premiumLocked;

  TestModel({
    required this.id,
    required this.title,
    this.description = '',
    this.testType = 'practice',
    required this.classLevel,
    this.subject = 'maths',
    required this.scheduledDate,
    this.dedicationDate = '',
    this.startTime = '',
    this.endDate = '',
    this.endTime = '',
    this.durationMinutes = 60,
    this.negativeMarking = true,
    this.questionIds = const [],
    this.isPublished = false,
    this.unlockScoreRequired,
    this.prerequisiteTestId,
    this.premiumOnly = false,
    this.myScore,
    this.myAttemptId,
    this.mySubmittedAt,
    this.locked = false,
    this.premiumLocked = false,
  });

  factory TestModel.fromJson(Map<String, dynamic> json) {
    return TestModel(
      id: json['_id']?.toString() ?? json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      testType: ['mock', 'dedication'].contains(json['test_type']?.toString())
          ? 'practice'
          : (json['test_type']?.toString() ?? 'practice'),
      classLevel: json['class_level']?.toString() ?? '10',
      subject: json['subject']?.toString() ?? 'maths',
      scheduledDate: json['start_date']?.toString() ??
          json['scheduled_date']?.toString() ??
          json['dedication_date']?.toString() ??
          '',
      dedicationDate: json['dedication_date']?.toString() ?? '',
      startTime: json['start_time']?.toString() ??
          (json['dedication_date'] == null ? '' : '00:00'),
      endDate: json['end_date']?.toString() ??
          json['dedication_date']?.toString() ??
          '',
      endTime: json['end_time']?.toString() ??
          (json['dedication_date'] == null ? '' : '23:59'),
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 60,
      negativeMarking: json['negative_marking'] != false,
      questionIds:
          (json['question_ids'] as List?)?.map((e) => e.toString()).toList() ??
              [],
      isPublished: json['is_published'] == true,
      unlockScoreRequired: (json['unlock_score_required'] as num?)?.toDouble(),
      prerequisiteTestId: json['prerequisite_test_id']?.toString(),
      premiumOnly: json['premium_only'] == true,
      myScore: (json['my_score'] as num?)?.toDouble(),
      myAttemptId: json['my_attempt_id']?.toString(),
      mySubmittedAt: json['my_submitted_at']?.toString(),
      locked: json['locked'] == true,
      premiumLocked: json['premium_locked'] == true,
    );
  }
}

DateTime? _testIstDateTime(String date, String time) {
  if (date.isEmpty || time.isEmpty) return null;
  try {
    return DateTime.parse('${date}T$time:00+05:30');
  } catch (_) {
    return null;
  }
}

/// Practice and final tests use their configured normal scheduling window.
bool isTestAvailableAt(TestModel test, DateTime now) {
  if (!test.isPublished) return false;

  final start = _testIstDateTime(test.scheduledDate, test.startTime);
  final end = _testIstDateTime(
    test.endDate.isNotEmpty ? test.endDate : test.scheduledDate,
    test.endTime,
  );
  if (start == null || end == null) return false;
  return !now.isBefore(start) && !now.isAfter(end);
}

bool hasTestWindowEndedAt(TestModel test, DateTime now) {
  final end = _testIstDateTime(
    test.endDate.isNotEmpty ? test.endDate : test.scheduledDate,
    test.endTime,
  );
  return end != null && now.isAfter(end);
}

/// Combines the current test catalogue with the student's permanent result
/// history. This keeps completed tests visible even after they are unpublished
/// or after the app is restarted.
List<Map<String, dynamic>> mergeTestCatalogueWithResults(
  List<dynamic> catalogue,
  List<dynamic> results,
) {
  final merged = <String, Map<String, dynamic>>{};

  for (final raw in catalogue) {
    if (raw is! Map) continue;
    final item = Map<String, dynamic>.from(raw);
    final id = (item['_id'] ?? item['id'])?.toString() ?? '';
    if (id.isNotEmpty) merged[id] = item;
  }

  for (final raw in results) {
    if (raw is! Map) continue;
    final result = Map<String, dynamic>.from(raw);
    final id = result['test_id']?.toString() ?? '';
    if (id.isEmpty) continue;

    final nestedRaw = result['test'];
    final nested = nestedRaw is Map
        ? Map<String, dynamic>.from(nestedRaw)
        : <String, dynamic>{};
    final hasCatalogueEntry = merged.containsKey(id);

    // A submitted attempt can outlive a test that an admin permanently
    // deleted. Without any catalogue or nested test data there is no valid
    // test/result screen to open, so do not render an "Unknown Test" card.
    // Unpublished tests still remain visible because the API returns either
    // their catalogue entry or the nested test snapshot.
    if (!hasCatalogueEntry && nested.isEmpty) continue;

    final current = merged[id] ?? const <String, dynamic>{};
    final item = <String, dynamic>{...nested, ...current};

    item['_id'] = id;
    item['title'] = item['title']?.toString().isNotEmpty == true
        ? item['title']
        : (result['test_title'] ?? 'Completed test');
    item['class_level'] = item['class_level'] ?? result['test_class'] ?? '';
    item['my_score'] = result['score'];
    item['my_attempt_id'] =
        result['_id']?.toString() ?? result['attempt_id']?.toString();
    item['my_submitted_at'] = result['submitted_at']?.toString();
    merged[id] = item;
  }

  return merged.values.toList();
}

class TestAttemptResult {
  final String attemptId;
  final String testId;
  final double score;
  final double percent;
  final int totalQuestions;
  final int correctCount;
  final int incorrectCount;
  final int unansweredCount;
  final String? submittedAt;

  TestAttemptResult({
    required this.attemptId,
    required this.testId,
    required this.score,
    required this.percent,
    required this.totalQuestions,
    required this.correctCount,
    required this.incorrectCount,
    required this.unansweredCount,
    this.submittedAt,
  });

  factory TestAttemptResult.fromJson(Map<String, dynamic> json) {
    return TestAttemptResult(
      attemptId:
          json['attempt_id']?.toString() ?? json['_id']?.toString() ?? '',
      testId: json['test_id']?.toString() ?? '',
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
      percent: (json['percent'] as num?)?.toDouble() ?? 0.0,
      totalQuestions: (json['total_questions'] as num?)?.toInt() ?? 0,
      correctCount: (json['correct_count'] as num?)?.toInt() ?? 0,
      incorrectCount: (json['incorrect_count'] as num?)?.toInt() ?? 0,
      unansweredCount: (json['unanswered'] as num?)?.toInt() ?? 0,
      submittedAt: json['submitted_at']?.toString(),
    );
  }
}
