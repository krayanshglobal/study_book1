import 'package:cmaths_mobile/app/core/models/test_model.dart';
import 'package:flutter_test/flutter_test.dart';

TestModel testModel({
  String type = 'mock',
  bool published = true,
  String startDate = '',
  String startTime = '',
  String endDate = '',
  String endTime = '',
}) {
  return TestModel(
    id: 'test-1',
    title: 'Test',
    testType: type,
    classLevel: '10',
    scheduledDate: startDate,
    startTime: startTime,
    endDate: endDate,
    endTime: endTime,
    isPublished: published,
  );
}

void main() {
  group('test availability', () {
    test('published mock test is available without scheduling fields', () {
      final mock = testModel();
      final now = DateTime.parse('2030-02-01T10:00:00Z');

      expect(isTestAvailableAt(mock, now), isTrue);
      expect(hasTestWindowEndedAt(mock, now), isFalse);
    });

    test('unpublished mock test is unavailable', () {
      final mock = testModel(published: false);

      expect(
        isTestAvailableAt(mock, DateTime.parse('2030-02-01T10:00:00Z')),
        isFalse,
      );
    });

    test('final test is available only inside its multi-day window', () {
      final finalTest = testModel(
        type: 'final',
        startDate: '2030-02-01',
        startTime: '10:00',
        endDate: '2030-02-02',
        endTime: '11:00',
      );

      expect(
        isTestAvailableAt(finalTest, DateTime.parse('2030-02-01T03:00:00Z')),
        isFalse,
      );
      expect(
        isTestAvailableAt(finalTest, DateTime.parse('2030-02-01T10:00:00Z')),
        isTrue,
      );
      expect(
        isTestAvailableAt(finalTest, DateTime.parse('2030-02-02T06:00:01Z')),
        isFalse,
      );
      expect(
        hasTestWindowEndedAt(finalTest, DateTime.parse('2030-02-02T06:00:01Z')),
        isTrue,
      );
    });
  });
}
