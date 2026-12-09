import 'package:flutter_test/flutter_test.dart';
import 'package:cmaths_mobile/app/features/auth/utils/login_identifier_validator.dart';

void main() {
  group('validateLoginIdentifier', () {
    test('accepts valid email addresses', () {
      expect(validateLoginIdentifier('student@example.com'), isNull);
    });

    test('rejects malformed email addresses', () {
      expect(validateLoginIdentifier('student@gmail'), isNotNull);
      expect(validateLoginIdentifier('studentexample.com'), isNotNull);
    });

    test('accepts local and +91 mobile numbers', () {
      expect(validateLoginIdentifier('9876543210'), isNull);
      expect(validateLoginIdentifier('+91 98765 43210'), isNull);
    });

    test('rejects malformed mobile numbers', () {
      expect(validateLoginIdentifier('98765'), isNotNull);
      expect(validateLoginIdentifier('98765abc10'), isNotNull);
    });
  });
}
