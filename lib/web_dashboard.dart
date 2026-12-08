import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';
import 'screens/admin_analytics_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String? startupError;
  if (!isSupabaseConfigured) {
    startupError = 'Supabase is not configured for this website.';
  } else {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      );
    } catch (error) {
      startupError = 'Could not connect to Supabase: $error';
    }
  }

  runApp(AdminAnalyticsApp(startupError: startupError));
}

class AdminAnalyticsApp extends StatelessWidget {
  const AdminAnalyticsApp({super.key, this.startupError});

  final String? startupError;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Emu Player Analytics',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xff7b78ff),
            brightness: Brightness.dark,
          ),
          scaffoldBackgroundColor: Colors.transparent,
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.transparent,
            foregroundColor: Color(0xfff4f6ff),
            elevation: 0,
          ),
          cardTheme: CardThemeData(
            color: const Color(0xff121b2d),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: Color(0x333f5272)),
            ),
          ),
          useMaterial3: true,
        ),
        home: startupError == null
            ? const AdminAnalyticsScreen()
            : _StartupErrorScreen(message: startupError!),
      );
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(message, textAlign: TextAlign.center),
            ),
          ),
        ),
      );
}
