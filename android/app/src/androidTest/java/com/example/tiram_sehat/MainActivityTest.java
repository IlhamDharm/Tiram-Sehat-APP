package com.example.tiram_sehat;

import androidx.test.rule.ActivityTestRule;
import dev.flutter.plugins.integration_test.FlutterTestRunner;
import org.junit.Rule;
import org.junit.runner.RunWith;

/**
 * Android Instrumentation Test Runner yang menghubungkan Espresso / AndroidJUnit4
 * dengan Flutter integration_test (`integration_test/app_e2e_test.dart`).
 *
 * Jalankan dengan:
 * `flutter test integration_test/app_e2e_test.dart`
 * atau via Gradle Espresso:
 * `.\gradlew.bat app:connectedAndroidTest -Ptarget=`pwd`/../integration_test/app_e2e_test.dart`
 */
@RunWith(FlutterTestRunner.class)
public class MainActivityTest {
    @Rule
    public ActivityTestRule<MainActivity> rule =
            new ActivityTestRule<>(MainActivity.class, true, false);
}
