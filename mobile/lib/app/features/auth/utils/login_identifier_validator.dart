String? validateLoginIdentifier(String? value) {
  final input = value?.trim() ?? '';
  if (input.isEmpty) {
    return 'Enter your email address or mobile number';
  }

  if (input.contains('@')) {
    final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    if (!emailPattern.hasMatch(input)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  final allowedPhoneCharacters = RegExp(r'^\+?[0-9 ()-]+$');
  if (!allowedPhoneCharacters.hasMatch(input)) {
    return 'Enter a valid email address or 10-digit mobile number';
  }

  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  }
  if (digits.length != 10) {
    return 'Enter a valid 10-digit mobile number';
  }
  return null;
}
