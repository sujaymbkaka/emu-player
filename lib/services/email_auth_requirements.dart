import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_config.dart';

class EmailAuthConfigurationException implements Exception {
  const EmailAuthConfigurationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class EmailAuthRequirements {
  EmailAuthRequirements._();

  static const _emailConfirmationDisabledMessage =
      'Email/password access is paused because this app is not requiring email '
      'confirmation. Enable Confirm email in Supabase Authentication settings '
      'to prevent unverified addresses from signing in.';

  static Future<void> requireEmailConfirmation() async {
    final baseUrl = supabaseUrl.replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.parse('$baseUrl/auth/v1/settings');

    late final http.Response response;
    try {
      response = await http.get(uri, headers: {
        'apikey': supabaseAnonKey
      }).timeout(const Duration(seconds: 8));
    } catch (_) {
      throw const EmailAuthConfigurationException(
        'Could not check email verification settings. Check your connection '
        'and try again.',
      );
    }

    if (response.statusCode != 200) {
      throw const EmailAuthConfigurationException(
        'Could not check email verification settings. Try again later.',
      );
    }

    try {
      final settings = jsonDecode(response.body) as Map<String, dynamic>;
      if (settings['mailer_autoconfirm'] != false) {
        throw const EmailAuthConfigurationException(
          _emailConfirmationDisabledMessage,
        );
      }
    } on EmailAuthConfigurationException {
      rethrow;
    } catch (_) {
      throw const EmailAuthConfigurationException(
        'Could not check email verification settings. Try again later.',
      );
    }
  }
}
