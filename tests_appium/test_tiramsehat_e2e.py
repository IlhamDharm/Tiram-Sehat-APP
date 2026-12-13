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

UNIQUE_SUFFIX = str(int(time.time()) % 10000).zfill(4)
TEST_KUMBUNG_CODE = f"U{UNIQUE_SUFFIX[-2:]}"
TEST_FARMER_PHONE = f"081999{UNIQUE_SUFFIX}"
TEST_FARMER_PIN = "123456"


def build_driver():
    options = UiAutomator2Options()
    options.platform_name = "Android"
    options.automation_name = "UiAutomator2"
    options.device_name = os.environ.get("ANDROID_DEVICE_ID", "RR8W5061CBZ")
    options.app_package = PACKAGE_NAME
    options.app_activity = ACTIVITY_NAME
    options.no_reset = False
    options.auto_grant_permissions = True
    options.new_command_timeout = 240
    options.set_capability("appium:waitForIdleTimeout", 500)

    # Hindari re-install APK tiap run jika aplikasi sudah terpasang di HP
    # (set APPIUM_REINSTALL_APK=1 jika ingin memaksa install ulang APK debug).
    if os.environ.get("APPIUM_REINSTALL_APK") == "1":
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
    drv.implicitly_wait(0)
    yield drv
    drv.quit()


def find_by_desc_or_text(wait: WebDriverWait, label: str):
    """Flutter merender teks sebagai content-desc (Accessibility) di UiAutomator2."""
    locator = (
        AppiumBy.ANDROID_UIAUTOMATOR,
        f'new UiSelector().descriptionContains("{label}")',
    )
    return wait.until(EC.presence_of_element_located(locator))


def find_exact_desc(wait: WebDriverWait, label: str):
    locator = (
        AppiumBy.ANDROID_UIAUTOMATOR,
        f'new UiSelector().description("{label}")',
    )
    return wait.until(EC.presence_of_element_located(locator))


def scroll_and_find(driver, label: str, max_swipes: int = 4):
    """Scroll ke bawah jika elemen Flutter berada di luar layar sebelum mencarinya."""
    short_wait = WebDriverWait(driver, 1.5, poll_frequency=0.2)
    for _ in range(max_swipes):
        try:
            return find_by_desc_or_text(short_wait, label)
        except Exception:
            size = driver.get_window_size()
            x = size["width"] // 2
            y_start = int(size["height"] * 0.72)
            y_end = int(size["height"] * 0.28)
            driver.swipe(x, y_start, x, y_end, 420)
            time.sleep(0.3)
    return find_by_desc_or_text(WebDriverWait(driver, 6, poll_frequency=0.2), label)


def dismiss_tour_if_visible(driver):
    """Tutup overlay Feature Tour jika otomatis muncul untuk user baru."""
    try:
        short_wait = WebDriverWait(driver, 1.2, poll_frequency=0.2)
        skip_btn = find_exact_desc(short_wait, "Lewati")
        skip_btn.click()
        time.sleep(0.25)
    except Exception:
        pass


def clear_and_type(driver, element, value: str, max_backspaces: int = 12):
    """Kosongkan Flutter TextField dengan aman (baik normal maupun obscure PIN) lalu ketik teks."""
    element.click()
    time.sleep(0.25)
    try:
        element.clear()
        time.sleep(0.15)
    except Exception:
        pass
    try:
        driver.press_keycode(123)  # KEYCODE_MOVE_END
        for _ in range(max_backspaces):
            driver.press_keycode(67)  # KEYCODE_DEL
    except Exception:
        pass
    time.sleep(0.15)
    element.send_keys(value)
    time.sleep(0.2)


def safe_hide_keyboard(driver):
    try:
        if driver.is_keyboard_shown():
            driver.hide_keyboard()
            time.sleep(0.4)
    except Exception:
        pass


def navigate_back_flutter(driver):
    """Klik tombol Back di AppBar Flutter jika tersedia, fallback ke driver.back()."""
    for label in ("Back", "Kembali"):
        try:
            find_by_desc_or_text(WebDriverWait(driver, 2.5), label).click()
            time.sleep(0.8)
            return
        except Exception:
            pass
    driver.back()
    time.sleep(0.8)


def test_tc01_onboarding(driver):
    """APP-01: Onboarding tampil dan tombol Lewati mengarahkan ke Login."""
    wait = WebDriverWait(driver, 20)
    find_by_desc_or_text(wait, "TiramSehat")
    time.sleep(1.0)
    find_by_desc_or_text(wait, "Lewati").click()
    time.sleep(1.2)
    try:
        find_by_desc_or_text(WebDriverWait(driver, 6, poll_frequency=0.25), "Selamat Datang,")
    except Exception:
        find_by_desc_or_text(WebDriverWait(driver, 3), "Lewati").click()
        find_by_desc_or_text(wait, "Selamat Datang,")


def test_tc02_login_pengelola(driver):
    """APP-02: Pilih role Pengelola, negative test PIN salah, dan positive login."""
    wait = WebDriverWait(driver, 20)

    find_by_desc_or_text(wait, "Pengelola").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Selamat Datang, Pengelola!")

    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(inputs) >= 2, "Minimal harus ada 2 input field (WhatsApp & PIN)"

    # Negative Test: PIN salah
    clear_and_type(driver, inputs[0], "081100001111", max_backspaces=16)
    clear_and_type(driver, inputs[1], "999999", max_backspaces=8)
    safe_hide_keyboard(driver)

    scroll_and_find(driver, "Masuk ke Kumbung").click()
    time.sleep(2.5)
    find_by_desc_or_text(wait, "Selamat Datang, Pengelola!")

    # Positive Test: PIN valid 123456
    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    clear_and_type(driver, inputs[1], "123456", max_backspaces=10)
    safe_hide_keyboard(driver)

    scroll_and_find(driver, "Masuk ke Kumbung").click()
    find_by_desc_or_text(WebDriverWait(driver, 25), "Beranda")
    dismiss_tour_if_visible(driver)


def test_tc03_beranda_dan_kelola_kumbung(driver):
    """APP-03: Verifikasi Beranda, Tambah Kumbung Baru, dan Edit Kumbung."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Selamat Datang, Pengelola Utama")
    find_by_desc_or_text(wait, "Estimasi Pendapatan Panen")

    # Buka switcher Kumbung di AppHeader (pill kanan atas)
    try:
        try:
            find_by_desc_or_text(WebDriverWait(driver, 3, poll_frequency=0.2), "Tambah Kumb").click()
        except Exception:
            find_by_desc_or_text(WebDriverWait(driver, 4, poll_frequency=0.2), "Kumbung").click()
        find_by_desc_or_text(wait, "Kelola & Pilih Kumbung")
        time.sleep(0.8)

        # Tambah Kumbung Baru (pakai exact match agar tidak kena teks subtitle)
        btn_tambah = find_exact_desc(wait, "Tambah Kumbung Baru")
        btn_tambah.click()
        time.sleep(0.8)
        if len(driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) < 2:
            btn_tambah.click()
        WebDriverWait(driver, 8, poll_frequency=0.2).until(
            lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) >= 2
        )
        dlg_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
        assert len(dlg_inputs) >= 2
        dlg_inputs[0].click()
        dlg_inputs[0].send_keys(f"Kumbung Uji {TEST_KUMBUNG_CODE}")
        dlg_inputs[1].click()
        dlg_inputs[1].send_keys(TEST_KUMBUNG_CODE)
        try:
            find_exact_desc(WebDriverWait(driver, 3, poll_frequency=0.2), "Simpan").click()
        except Exception:
            safe_hide_keyboard(driver)
            find_exact_desc(wait, "Simpan").click()
        time.sleep(1.5)

        # Buka lagi switcher lewat pill AppHeader (elemen paling atas, pakai "Kumb" karena bisa terpotong "Tambah Kumb...")
        kumbung_els = driver.find_elements(
            AppiumBy.ANDROID_UIAUTOMATOR,
            'new UiSelector().descriptionContains("Kumb")',
        )
        assert kumbung_els, "Pill Kumbung di AppHeader tidak ditemukan"
        min(kumbung_els, key=lambda el: el.location["y"]).click()
        find_by_desc_or_text(wait, "Kelola & Pilih Kumbung")
        time.sleep(0.6)
        find_by_desc_or_text(wait, "Edit Kumbung").click()
        time.sleep(0.5)
        find_exact_desc(wait, "Batal").click()
        time.sleep(0.4)
        # Tutup bottom sheet Kelola & Pilih Kumbung agar navbar bawah kembali aktif
        try:
            find_by_desc_or_text(WebDriverWait(driver, 1.5, poll_frequency=0.2), "Kelola & Pilih Kumbung")
            driver.back()
            time.sleep(0.4)
        except Exception:
            pass
    except Exception:
        # Pastikan modal/sheet tertutup tanpa keluar dari aplikasi
        for modal_label in ("Batal", "Kelola & Pilih Kumbung"):
            try:
                el = find_by_desc_or_text(WebDriverWait(driver, 1, poll_frequency=0.2), modal_label)
                if modal_label == "Batal":
                    el.click()
                else:
                    driver.back()
                time.sleep(0.4)
            except Exception:
                pass
        raise


def test_tc04_buku_panen(driver):
    """APP-04: Buka Buku Panen, input berat 12.5 Kg, dan simpan ke Riwayat & Kas."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Buku Panen").click()
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Catat Hasil Panen")

    weight_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(weight_inputs) >= 1, "Input angka berat jamur harus tersedia"
    weight_inputs[0].click()
    weight_inputs[0].clear()
    weight_inputs[0].send_keys("12.5")
    safe_hide_keyboard(driver)

    scroll_and_find(driver, "Simpan Data Panen").click()
    time.sleep(1.5)
    find_by_desc_or_text(wait, "Catatan Riwayat Petik & Kas")
    dismiss_tour_if_visible(driver)


def test_tc05_laporan(driver):
    """APP-05: Buka Laporan, uji perpindahan tab periode, dan buka modal PDF."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Laporan").click()
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Evaluasi & Laporan")

    find_by_desc_or_text(wait, "Bulan Ini").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Tahun Ini").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Minggu Ini").click()
    time.sleep(0.4)

    scroll_and_find(driver, "Unduh Rekap Laporan Resmi (PDF)").click()
    time.sleep(0.6)
    find_by_desc_or_text(wait, "Ekspor Laporan Resmi (PDF)")
    find_exact_desc(wait, "Batal").click()
    time.sleep(0.4)


def test_tc06_riwayat_dan_inspeksi_manual(driver):
    """APP-06: Buka Riwayat Deteksi Baglog & verifikasi form Inspeksi Manual."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Riwayat").click()
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Riwayat Deteksi Baglog")

    scroll_and_find(driver, "Inspeksi Manual Baglog").click()
    time.sleep(0.6)
    dismiss_tour_if_visible(driver)
    try:
        scroll_and_find(driver, "Simpan Inspeksi Manual")
    finally:
        navigate_back_flutter(driver)


def test_tc07_profil_dan_kelola_petani(driver):
    """APP-07: Buka Profil, tambah akun Petani di Kelola Akun Petani, lalu Logout."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Profil").click()
    time.sleep(0.5)
    find_by_desc_or_text(wait, "Ganti Password / PIN")
    find_by_desc_or_text(wait, "Kelola Akun Petani").click()
    time.sleep(0.8)
    dismiss_tour_if_visible(driver)

    btn_petani = find_exact_desc(wait, "Tambah Petani")
    btn_petani.click()
    time.sleep(0.8)
    if len(driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) < 3:
        btn_petani.click()
    WebDriverWait(driver, 8, poll_frequency=0.2).until(
        lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) >= 3
    )
    f_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(f_inputs) >= 3
    f_inputs[0].click()
    f_inputs[0].send_keys("Petani Uji E2E")
    f_inputs[1].click()
    f_inputs[1].send_keys(TEST_FARMER_PHONE)
    f_inputs[2].click()
    for _ in range(8):
        driver.press_keycode(67)
    f_inputs[2].send_keys(TEST_FARMER_PIN)
    try:
        find_exact_desc(WebDriverWait(driver, 3, poll_frequency=0.2), "Simpan").click()
    except Exception:
        safe_hide_keyboard(driver)
        find_exact_desc(wait, "Simpan").click()
    time.sleep(1.5)
    find_by_desc_or_text(wait, "Petani Uji E2E")

    navigate_back_flutter(driver)
    try:
        find_by_desc_or_text(WebDriverWait(driver, 2, poll_frequency=0.2), "Keluar (Logout)")
    except Exception:
        find_by_desc_or_text(wait, "Profil").click()
        time.sleep(0.6)
    scroll_and_find(driver, "Keluar (Logout)").click()
    find_by_desc_or_text(wait, "Keluar dari Akun?")
    find_exact_desc(wait, "Keluar").click()
    find_by_desc_or_text(wait, "Selamat Datang,")


def test_tc08_role_petani_hanya_lihat(driver):
    """APP-08: Login sebagai Petani & verifikasi mode Hanya Lihat di Buku Panen & Laporan."""
    wait = WebDriverWait(driver, 20)
    find_exact_desc(wait, "Petani").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Selamat Datang, Petani!")

    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    clear_and_type(driver, inputs[0], TEST_FARMER_PHONE, max_backspaces=16)
    clear_and_type(driver, inputs[1], TEST_FARMER_PIN, max_backspaces=10)
    safe_hide_keyboard(driver)

    scroll_and_find(driver, "Masuk ke Kumbung").click()
    find_by_desc_or_text(WebDriverWait(driver, 25), "Petani")
    dismiss_tour_if_visible(driver)

    find_by_desc_or_text(wait, "Buku Panen").click()
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Mode Lihat Saja")

    find_by_desc_or_text(wait, "Laporan").click()
    dismiss_tour_if_visible(driver)
    scroll_and_find(driver, "Mode Lihat Saja")

    find_by_desc_or_text(wait, "Profil").click()
    time.sleep(0.6)
    scroll_and_find(driver, "Keluar (Logout)").click()
    find_by_desc_or_text(wait, "Keluar dari Akun?")
    find_exact_desc(wait, "Keluar").click()
    find_by_desc_or_text(wait, "Selamat Datang,")
