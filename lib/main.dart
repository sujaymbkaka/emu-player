import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';
import 'app_theme.dart';
import 'screens/auth_gate.dart';
import 'screens/home_screen.dart';
import 'services/audio_playback_service.dart';
import 'services/library_service.dart';
import 'services/music_library_service.dart';
import 'services/interstitial_ad_service.dart';
import 'services/app_open_ad_service.dart';
import 'services/ad_mob_initialization.dart';
import 'services/user_activity_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  unawaited(_initializeAds());

  runApp(const EmuPlayerBootstrap());
}

Future<void> _initializeAds() async {
  try {
    await AdMobInitialization.initialize();
    await Future.wait<void>([
      InterstitialAdService.load(),
      AppOpenAdService.load(),
    ]);
  } catch (error, stackTrace) {
    debugPrint('Google Mobile Ads initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

class EmuPlayerBootstrap extends StatefulWidget {
  const EmuPlayerBootstrap({super.key});

  @override
  State<EmuPlayerBootstrap> createState() => _EmuPlayerBootstrapState();
}

class _EmuPlayerBootstrapState extends State<EmuPlayerBootstrap>
    with WidgetsBindingObserver {
  static const _startupTimeout = Duration(seconds: 20);
  bool _initializing = true;
  String? _initializationError;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initialize());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      AppOpenAdService.onAppResumed(
        canShow: () => !AudioPlaybackService.instance.isPlaybackActive,
      );
      if (supabaseAvailable &&
          Supabase.instance.client.auth.currentSession != null) {
        UserActivityService.start();
      }
    } else {
      AppOpenAdService.onAppPaused();
      UserActivityService.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    UserActivityService.stop();
    AppOpenAdService.dispose();
    InterstitialAdService.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      await _initializeServices().timeout(_startupTimeout);
      _configureActivityTracking();
      await _initializeLocalMusic();
    } on TimeoutException catch (error, stackTrace) {
      debugPrint('App startup timed out: $error\n$stackTrace');
      _initializationError =
          'Startup took longer than expected. Tap Retry to try again.';
    } catch (error, stackTrace) {
      debugPrint('App startup failed: $error\n$stackTrace');
      _initializationError =
          'Emu Player could not initialize playback. Tap Retry to try again.';
    }

    if (!mounted) return;
    setState(() => _initializing = false);
  }

  void _configureActivityTracking() {
    if (!supabaseAvailable) return;

    _authSubscription?.cancel();
    final auth = Supabase.instance.client.auth;
    _authSubscription = auth.onAuthStateChange.listen((state) {
      if (_lifecycleState == AppLifecycleState.resumed &&
          state.session != null) {
        UserActivityService.start();
      } else {
        UserActivityService.stop();
      }
    });

    if (_lifecycleState == AppLifecycleState.resumed &&
        auth.currentSession != null) {
      UserActivityService.start();
    }
  }

  Future<void> _initializeServices() async {
    try {
      await AppThemeController.instance.load().timeout(
            const Duration(seconds: 5),
          );
    } catch (error) {
      debugPrint('Theme preferences could not be loaded: $error');
    }

    await LibraryService.instance.init().timeout(const Duration(seconds: 5));

    await AudioPlaybackService.instance.initialize().timeout(
          const Duration(seconds: 12),
        );

    if (!isSupabaseConfigured) return;

    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      ).timeout(const Duration(seconds: 12));
      supabaseAvailable = true;
    } catch (error, stackTrace) {
      debugPrint('Supabase is unavailable; starting in offline mode: $error');
      debugPrintStack(stackTrace: stackTrace);
      supabaseAvailable = false;
    }
  }

  Future<void> _initializeLocalMusic() async {
    final homeWillOpen = !supabaseAvailable ||
        Supabase.instance.client.auth.currentSession != null;
    if (!homeWillOpen) return;

    try {
      await MusicLibraryService.instance.prepareForStartup();
    } catch (error, stackTrace) {
      debugPrint('Music library permission setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  void _retryInitialization() {
    if (_initializing) return;
    setState(() {
      _initializing = true;
      _initializationError = null;
    });
    unawaited(_initialize());
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final controller = AppThemeController.instance;
        return MaterialApp(
          title: 'Emu Player',
          debugShowCheckedModeBanner: false,
          theme: controller.lightTheme,
          darkTheme: controller.darkTheme,
          themeMode: controller.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeInOutCubic,
          home: _initializing || _initializationError != null
              ? Scaffold(
                  backgroundColor: controller.darkTheme.scaffoldBackgroundColor,
                  body: _initializationError == null
                      ? const SizedBox.expand()
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _initializationError!,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: _retryInitialization,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                )
              : supabaseAvailable
                  ? const AuthGate()
                  : const HomeScreen(),
        );
      },
    );
  }
}
