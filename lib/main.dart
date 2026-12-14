import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/auth/auth_session_storage.dart';
import 'core/config/active_kumbung.dart';
import 'core/config/app_env.dart';
import 'core/network/api_providers.dart';
import 'core/theme/app_theme.dart';
import 'core/tour/tour_controller.dart';
import 'core/tour/tour_storage.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/auth/startup_splash_overlay.dart';
import 'features/shell/app_shell.dart';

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
  final authStorage = SharedPreferencesAuthSessionStorage(prefs);
  final savedSession = authStorage.loadSession();
  final onboardingSeen = authStorage.isOnboardingSeen();
  runApp(
    ProviderScope(
      overrides: [
        tourStorageProvider.overrideWithValue(tourStorage),
        tourAutoTriggerEnabledProvider.overrideWithValue(true),
        authSessionStorageProvider.overrideWithValue(authStorage),
        if (savedSession != null) ...[
          authTokenProvider.overrideWith((ref) => savedSession.accessToken),
          refreshTokenProvider.overrideWith((ref) => savedSession.refreshToken),
          currentUserProvider.overrideWith((ref) => savedSession.user),
          activeKumbungIdProvider.overrideWith(
            (ref) => savedSession.activeKumbungId,
          ),
          activeKumbungProvider.overrideWith(
            (ref) => ActiveKumbung.fromAuthUser(
              savedSession.user,
              activeKumbungId: savedSession.activeKumbungId,
            ),
          ),
        ],
      ],
      child: TiramSehatApp(
        hasSavedSession: savedSession != null,
        onboardingSeen: onboardingSeen,
      ),
    ),
  );
}

class TiramSehatApp extends StatelessWidget {
  const TiramSehatApp({
    super.key,
    this.hasSavedSession = false,
    this.onboardingSeen = false,
  });

  final bool hasSavedSession;
  final bool onboardingSeen;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TiramSehat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: hasSavedSession
          ? const AppShell()
          : StartupSplashOverlay(
              child: onboardingSeen
                  ? const LoginScreen()
                  : const OnboardingScreen(),
            ),
    );
  }
}

