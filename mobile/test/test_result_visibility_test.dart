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
  });
}
