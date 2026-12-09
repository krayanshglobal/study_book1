import 'package:cmaths_mobile/app/core/models/test_model.dart';
import 'package:cmaths_mobile/app/features/tests/providers/test_provider.dart';
import 'package:flutter_test/flutter_test.dart';

TestModel _test({double? score}) {
  return TestModel(
    id: 'test-1',
    title: 'Scheduled practice test',
    classLevel: '10',
    scheduledDate: '2030-02-01',
    myScore: score,
  );
}

void main() {
  group('test result visibility', () {
    test('server-side score marks a test as submitted', () {
      expect(hasSubmittedTestResult(_test(score: 8), const {}), isTrue);
    });

    test('a just-submitted cached test exposes its result immediately', () {
      expect(
        hasSubmittedTestResult(_test(), const {'test-1'}),
        isTrue,
      );
    });

    test('an unsubmitted test does not expose a result', () {
      expect(hasSubmittedTestResult(_test(), const {}), isFalse);
    });

    test('a result for a deleted test does not create an unknown card', () {
      final merged = mergeTestCatalogueWithResults(const [], const [
        {
          '_id': 'attempt-1',
          'test_id': 'deleted-test',
          'test_title': 'Unknown Test',
          'test': null,
          'score': 8,
        },
      ]);

      expect(merged, isEmpty);
    });

    test('an unpublished existing completed test remains visible', () {
      final merged = mergeTestCatalogueWithResults(const [], const [
        {
          '_id': 'attempt-2',
          'test_id': 'unpublished-test',
          'test': {
            '_id': 'unpublished-test',
            'title': 'Previous mock test',
            'class_level': '10',
            'is_published': false,
            'question_ids': ['question-1'],
          },
          'score': 9,
        },
      ]);

      expect(merged, hasLength(1));
      expect(merged.single['title'], 'Previous mock test');
      expect(merged.single['my_score'], 9);
    });
  });
}
