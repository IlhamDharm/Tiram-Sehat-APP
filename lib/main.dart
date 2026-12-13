import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/config/app_env.dart';
import 'core/theme/app_theme.dart';
import 'core/tour/tour_controller.dart';
import 'core/tour/tour_storage.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/auth/startup_splash_overlay.dart';

SemanticsHandle? _appSemanticsHandle;

void disposeAppSemanticsHandle() {
  _appSemanticsHandle?.dispose();
  _appSemanticsHandle = null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _appSemanticsHandle ??= SemanticsBinding.instance.ensureSemantics();
  await AppEnv.load();
  final prefs = await SharedPreferences.getInstance();
  final tourStorage = SharedPreferencesTourStorage(prefs);
  runApp(
    ProviderScope(
      overrides: [
        tourStorageProvider.overrideWithValue(tourStorage),
        tourAutoTriggerEnabledProvider.overrideWithValue(true),
      ],
      child: const TiramSehatApp(),
    ),
  );
}

class TiramSehatApp extends StatelessWidget {
  const TiramSehatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TiramSehat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Onboarding tampil sebelum login (lihat docs/CHANGE_REQUESTS.md CR-001).
      home: const StartupSplashOverlay(
        child: OnboardingScreen(),
      ),
    );
  }
}

