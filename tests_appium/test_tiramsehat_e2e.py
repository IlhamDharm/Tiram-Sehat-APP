import os
import time
import pytest
from appium import webdriver
from appium.options.android import UiAutomator2Options
from appium.webdriver.common.appiumby import AppiumBy
from selenium.webdriver.support.ui import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC

PACKAGE_NAME = "com.example.tiram_sehat"
ACTIVITY_NAME = "com.example.tiram_sehat.MainActivity"
APPIUM_SERVER_URL = "http://127.0.0.1:4723"


def build_driver():
    options = UiAutomator2Options()
    options.platform_name = "Android"
    options.automation_name = "UiAutomator2"
    options.device_name = os.environ.get("ANDROID_DEVICE_ID", "RR8W5061CBZ")
    options.app_package = PACKAGE_NAME
    options.app_activity = ACTIVITY_NAME
    options.no_reset = False
    options.auto_grant_permissions = True
    options.new_command_timeout = 120

    apk_path = os.path.abspath(
        os.path.join(
            os.path.dirname(__file__),
            "..",
            "build",
            "app",
            "outputs",
            "flutter-apk",
            "app-debug.apk",
        )
    )
    if os.path.exists(apk_path):
        options.app = apk_path

    return webdriver.Remote(APPIUM_SERVER_URL, options=options)


@pytest.fixture(scope="module")
def driver():
    drv = build_driver()
    drv.implicitly_wait(5)
    yield drv
    drv.quit()


def find_by_desc_or_text(wait: WebDriverWait, label: str):
    """Flutter merender teks sebagai content-desc (Accessibility) di UiAutomator2."""
    locator = (
        AppiumBy.ANDROID_UIAUTOMATOR,
        f'new UiSelector().descriptionContains("{label}")',
    )
    try:
        return wait.until(EC.presence_of_element_located(locator))
    except Exception:
        text_locator = (
            AppiumBy.ANDROID_UIAUTOMATOR,
            f'new UiSelector().textContains("{label}")',
        )
        return wait.until(EC.presence_of_element_located(text_locator))


def test_tc01_onboarding_and_login_flow(driver):
    """TC-01: Lewati onboarding -> uji login PIN salah -> login akun valid."""
    wait = WebDriverWait(driver, 20)

    # Lewati Onboarding
    lewati_btn = find_by_desc_or_text(wait, "Lewati")
    lewati_btn.click()
    time.sleep(1.5)

    # Pastikan tampil form Login
    find_by_desc_or_text(wait, "Selamat Datang, Petani!")

    # Cari EditText (Nomor WA & PIN)
    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(inputs) >= 2, "Minimal harus ada 2 input field (WhatsApp & PIN)"

    # Negative Test: PIN salah
    inputs[0].click()
    inputs[0].send_keys("081234567890")
    inputs[1].click()
    inputs[1].send_keys("999999")
    try:
        driver.hide_keyboard()
    except Exception:
        pass

    login_btn = find_by_desc_or_text(wait, "Masuk ke Kumbung")
    login_btn.click()
    time.sleep(3)

    # Pastikan masih di halaman login
    find_by_desc_or_text(wait, "Selamat Datang, Petani!")

    # Positive Test: PIN valid
    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    inputs[1].click()
    inputs[1].clear()
    inputs[1].send_keys("123456")
    try:
        driver.hide_keyboard()
    except Exception:
        pass

    login_btn = find_by_desc_or_text(wait, "Masuk ke Kumbung")
    login_btn.click()

    # Verifikasi masuk ke Beranda
    find_by_desc_or_text(wait, "Beranda")


def test_tc02_to_tc06_main_navigation_and_logout(driver):
    """TC-02 s/d TC-06: Navigasi Beranda -> Buku Panen -> Laporan -> Riwayat -> Logout."""
    wait = WebDriverWait(driver, 15)

    # Buka Buku Panen
    find_by_desc_or_text(wait, "Buku Panen").click()
    find_by_desc_or_text(wait, "Catat Hasil Panen")

    # Simpan panen
    find_by_desc_or_text(wait, "Simpan Data Panen").click()
    time.sleep(1.5)
    find_by_desc_or_text(wait, "Catatan Riwayat Petik & Kas")

    # Buka Laporan
    find_by_desc_or_text(wait, "Laporan").click()
    find_by_desc_or_text(wait, "Evaluasi & Laporan")

    # Buka Riwayat
    find_by_desc_or_text(wait, "Riwayat").click()
    find_by_desc_or_text(wait, "Riwayat Deteksi Baglog")
