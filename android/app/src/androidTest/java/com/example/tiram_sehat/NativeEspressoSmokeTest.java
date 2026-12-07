package com.example.tiram_sehat;

import static androidx.test.espresso.Espresso.onView;
import static androidx.test.espresso.assertion.ViewAssertions.matches;
import static androidx.test.espresso.matcher.ViewMatchers.isDisplayed;
import static androidx.test.espresso.matcher.ViewMatchers.withId;

import androidx.test.ext.junit.rules.ActivityScenarioRule;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.filters.LargeTest;
import org.junit.Rule;
import org.junit.Test;
import org.junit.runner.RunWith;

/**
 * Espresso Native Smoke Test untuk memastikan MainActivity Android,
 * FlutterView container, dan lifecycle aplikasi berjalan normal di perangkat.
 */
@RunWith(AndroidJUnit4.class)
@LargeTest
public class NativeEspressoSmokeTest {

    @Rule
    public ActivityScenarioRule<MainActivity> activityRule =
            new ActivityScenarioRule<>(MainActivity.class);

    @Test
    public void mainActivity_launchesAndDisplaysFlutterContent() throws InterruptedException {
        // Beri waktu Flutter engine & OnboardingScreen merender frame awal
        Thread.sleep(2000);

        // Verifikasi root content view Android tampil & tidak crash saat startup
        onView(withId(android.R.id.content)).check(matches(isDisplayed()));
    }
}
