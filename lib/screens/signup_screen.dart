import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/email_auth_requirements.dart';
import '../utils/input_validators.dart';
import '../widgets/emu_brand_title.dart';
import '../widgets/responsive_layout.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      pass = TextEditingController();
  bool busy = false;
  Future<void> submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => busy = true);
    try {
      await EmailAuthRequirements.requireEmailConfirmation();
      await Supabase.instance.client.auth.signUp(
        email: email.text.trim(),
        password: pass.text,
        data: {'full_name': name.text.trim()},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Confirmation email sent. Open it before signing in.',
            ),
          ),
        );
        Navigator.pop(context);
      }
    } on EmailAuthConfigurationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const EmuBrandTitle(screenTitle: 'Create account'),
        ),
        body: ListView(
          padding: responsivePagePadding(
            context,
            left: 24,
            top: 24,
            right: 24,
            bottom: 24,
          ),
          children: [
            Form(
                key: _formKey,
                child: Column(children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Full name'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    validator: validateEmail,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: pass,
                    obscureText: true,
                    validator: (value) => (value ?? '').length < 6
                        ? 'Password must be at least 6 characters.'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Password (6+ characters)',
                    ),
                  ),
                ])),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: busy ? null : submit,
              child: busy
                  ? const CircularProgressIndicator()
                  : const Text('Create account'),
            ),
          ],
        ),
      );
}
