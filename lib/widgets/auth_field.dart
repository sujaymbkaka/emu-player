import 'package:flutter/material.dart';

class AuthField extends StatelessWidget {
  const AuthField({super.key, required this.controller, required this.label, this.validator, this.keyboardType, this.obscureText = false, this.suffix});
  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffix;
  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller, validator: validator, keyboardType: keyboardType,
    obscureText: obscureText,
    decoration: InputDecoration(labelText: label, suffixIcon: suffix),
  );
}
