import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService service;
  bool loading = false;
  String? errorMessage;
  AuthProvider(this.service);
  User? get user => service.currentUser;
  Stream<AuthState> get authStateChanges => service.authStateChanges;

  Future<bool> _run(Future<void> Function() action) async {
    loading = true; errorMessage = null; notifyListeners();
    try { await action(); return true; }
    catch (e) { errorMessage = e.toString().replaceFirst('Exception: ', ''); return false; }
    finally { loading = false; notifyListeners(); }
  }
  Future<bool> login(String email, String password) => _run(() => service.signIn(email, password));
  Future<bool> register(String name, String email, String password) => _run(() => service.signUp(name, email, password));
  Future<bool> googleLogin() => _run(service.signInWithGoogle);
  Future<bool> resetPassword(String email) => _run(() => service.resetPassword(email));
  Future<bool> logout() => _run(service.signOut);
  Future<bool> updateName(String name) => _run(() => service.updateName(name));
  Future<bool> changePassword() async { errorMessage = 'Use the password reset email flow to change your password.'; notifyListeners(); return false; }
  Future<bool> deleteAccount({String? password}) => _run(service.deleteAccount);
  void clearError() { errorMessage = null; notifyListeners(); }
}
