final RegExp _emailPattern = RegExp(
  r"^[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@"
  r'[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?'
  r'(?:\.[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?)+$',
  caseSensitive: false,
);

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Enter your email address.';

  final parts = email.split('@');
  if (parts.length != 2 ||
      parts.first.isEmpty ||
      parts.last.isEmpty ||
      !_emailPattern.hasMatch(email) ||
      parts.first.length > 64 ||
      parts.last.length > 253 ||
      parts.first.startsWith('.') ||
      parts.first.endsWith('.') ||
      parts.first.contains('..')) {
    return 'Email is not valid.';
  }
  if (parts.last.toLowerCase() != 'gmail.com') {
    return 'Email must end with @gmail.com.';
  }
  return null;
}
