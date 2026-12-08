import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();
  final SupabaseClient _client = Supabase.instance.client;

  User? get currentUser => _client.auth.currentUser;
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Future<void> signUp(String name, String email, String password) async {
    await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'full_name': name.trim()});
  }

  Future<void> signIn(String email, String password) async {
    await _client.auth
        .signInWithPassword(email: email.trim(), password: password);
  }

  Future<void> signInWithGoogle() async {
    await _client.auth.signInWithOAuth(OAuthProvider.google,
        redirectTo: 'com.emuplayer.app://login-callback/');
  }

  Future<void> resetPassword(String email) async {
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  Future<void> updateName(String name) async {
    await _client.auth
        .updateUser(UserAttributes(data: {'full_name': name.trim()}));
  }

  Future<void> updatePassword(String password) async {
    await _client.auth.updateUser(UserAttributes(password: password));
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  Future<void> deleteAccount() async {
    throw UnsupportedError(
        'Account deletion must be performed by a secure Supabase Edge Function.');
  }
}
