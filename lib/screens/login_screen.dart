import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_config.dart';
import '../services/email_auth_requirements.dart';
import '../utils/input_validators.dart';
import 'signup_screen.dart';
import 'forgot_password_screen.dart';
import '../widgets/responsive_layout.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final email = TextEditingController(), password = TextEditingController();
  StreamSubscription<AuthState>? _authSubscription;
  bool busy = false, hide = true;

  @override
  void initState() {
    super.initState();
    if (supabaseAvailable) {
      _authSubscription =
          Supabase.instance.client.auth.onAuthStateChange.listen(
        (state) {
          if (state.session != null &&
              mounted &&
              Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        },
      );
    }
  }

  void toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> login() async {
    if (!supabaseAvailable) {
      toast('Sign in is unavailable. You can continue using guest mode.');
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => busy = true);
    try {
      await EmailAuthRequirements.requireEmailConfirmation();
      await Supabase.instance.client.auth.signInWithPassword(
        email: email.text.trim(),
        password: password.text,
      );
    } on EmailAuthConfigurationException catch (e) {
      toast(e.message);
    } on AuthException catch (e) {
      toast(e.message);
    } catch (e) {
      toast('Login failed: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> google() async {
    if (!supabaseAvailable) {
      toast('Sign in is unavailable. You can continue using guest mode.');
      return;
    }
    try {
      await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'com.emuplayer.app://login-callback/',
      );
    } on AuthException catch (e) {
      toast(e.message);
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: responsivePagePadding(
                context,
                left: 24,
                top: 24,
                right: 24,
                bottom: 24,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/app_icon.png',
                        width: 76,
                        height: 76,
                        cacheWidth: 152,
                        cacheHeight: 152,
                        fit: BoxFit.cover,
                        semanticLabel: 'Emu Player app icon',
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Emu Player',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 34, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Feel the Music',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sign in to sync your account, or go back to keep listening.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 30),
                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          TextFormField(
                            controller: email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            validator: validateEmail,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: password,
                            obscureText: hide,
                            validator: (value) => (value ?? '').isEmpty
                                ? 'Enter your password.'
                                : null,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => hide = !hide),
                                icon: Icon(
                                  hide
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ForgotPasswordScreen(),
                          ),
                        ),
                        child: const Text('Forgot password?'),
                      ),
                    ),
                    FilledButton(
                      onPressed: busy || !supabaseAvailable ? null : login,
                      child: busy
                          ? const CircularProgressIndicator()
                          : const Text('Sign in'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: busy || !supabaseAvailable ? null : google,
                      icon: const Icon(Icons.g_mobiledata, size: 28),
                      label: const Text('Continue with Google'),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('New user?'),
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const SignupScreen()),
                          ),
                          child: const Text('Create account'),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Continue as guest'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
