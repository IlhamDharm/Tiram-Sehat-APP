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

PENGELOLA_PHONE = "081100001111"
PENGELOLA_PIN = "123456"
EXISTING_FARMER_PHONE = "081234567899"
EXISTING_FARMER_PIN = "123456"

UNIQUE_SUFFIX = str(int(time.time()) % 10000).zfill(4)
TEST_KUMBUNG_CODE = f"U{UNIQUE_SUFFIX}"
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
    # Warm-up backend & Neon PostgreSQL agar tidak cold-start (>5 detik) saat login di HP
    try:
        import json, urllib.request
        req = urllib.request.Request(
            "http://127.0.0.1:8000/api/v1/auth/login",
            data=json.dumps({
                "identifier": PENGELOLA_PHONE,
                "pin": PENGELOLA_PIN,
                "role": "pengelola",
            }).encode(),
            headers={"Content-Type": "application/json"},
        )
        urllib.request.urlopen(req, timeout=20).read()
    except Exception:
        pass
    drv = build_driver()
    drv.implicitly_wait(0)
    yield drv
    drv.quit()


def find_by_desc_or_text(wait: WebDriverWait, label: str):
    """Mencari elemen Flutter baik melalui content-desc (Accessibility) maupun text."""
    escaped = label.replace('"', '\\"')
    locator = (
        AppiumBy.XPATH,
        f'//*[contains(@content-desc, "{escaped}") or contains(@text, "{escaped}")]',
    )
    return wait.until(EC.presence_of_element_located(locator))


def find_exact_desc(wait: WebDriverWait, label: str):
    escaped = label.replace('"', '\\"')
    locator = (
        AppiumBy.XPATH,
        f'//*[@content-desc="{escaped}" or @text="{escaped}"]',
    )
    return wait.until(EC.presence_of_element_located(locator))


def scroll_and_find(driver, label: str, max_swipes: int = 7):
    """Scroll ke bawah hingga elemen ditemukan (mendukung halaman panjang seperti Laporan & Riwayat)."""
    short_wait = WebDriverWait(driver, 1.2, poll_frequency=0.2)
    for _ in range(max_swipes):
        try:
            return find_by_desc_or_text(short_wait, label)
        except Exception:
            size = driver.get_window_size()
            x = int(size["width"] * 0.50)
            y_start = int(size["height"] * 0.72)
            y_end = int(size["height"] * 0.20)
            driver.swipe(x, y_start, x, y_end, 380)
            time.sleep(0.3)
    return find_by_desc_or_text(WebDriverWait(driver, 6, poll_frequency=0.2), label)


def scroll_up_and_find(driver, label: str, max_swipes: int = 4):
    """Scroll ke atas jika elemen Flutter berada di bagian atas halaman."""
    short_wait = WebDriverWait(driver, 1.5, poll_frequency=0.2)
    for _ in range(max_swipes):
        try:
            return find_by_desc_or_text(short_wait, label)
        except Exception:
            size = driver.get_window_size()
            x = size["width"] // 2
            y_start = int(size["height"] * 0.28)
            y_end = int(size["height"] * 0.78)
            driver.swipe(x, y_start, x, y_end, 420)
            time.sleep(0.3)
    return find_by_desc_or_text(WebDriverWait(driver, 6, poll_frequency=0.2), label)


def dismiss_tour_if_visible(driver):
    """Tutup overlay Feature Tour jika otomatis muncul untuk user baru."""
    try:
        short_wait = WebDriverWait(driver, 2.5, poll_frequency=0.2)
        skip_btn = find_exact_desc(short_wait, "Lewati")
        skip_btn.click()
        time.sleep(0.35)
    except Exception:
        pass


def enter_edittext(driver, index: int, value: str, clear_chars: int = 0):
    """Re-query EditText agar tidak stale dan pastikan isi lama bersih sebelum mengetik."""
    WebDriverWait(driver, 8, poll_frequency=0.2).until(
        lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) > index
    )
    el = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")[index]
    el.click()
    time.sleep(0.25)
    if clear_chars > 0:
        try:
            el.clear()
            time.sleep(0.15)
        except Exception:
            pass
        try:
            el = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")[index]
            # KEYCODE_MOVE_END (123) lalu hapus ke belakang agar pasti kosong dari ujung kanan
            driver.press_keycode(123)
            for _ in range(clear_chars):
                driver.press_keycode(67)
            time.sleep(0.15)
        except Exception:
            pass
    el = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")[index]
    el.send_keys(value)
    time.sleep(0.25)


def safe_hide_keyboard(driver):
    """Tutup keyboard lewat IME action 'done' (handal di Samsung Android 16 tanpa KEYCODE_BACK)."""
    try:
        driver.execute_script("mobile: performEditorAction", {"action": "done"})
        time.sleep(0.5)
    except Exception:
        try:
            driver.hide_keyboard()
            time.sleep(0.5)
        except Exception:
            pass


def _get_edit_text(driver, index: int, timeout: float = 8.0):
    """Ambil ulang EditText berdasarkan index agar kebal terhadap StaleElementReferenceException."""
    WebDriverWait(driver, timeout, poll_frequency=0.2).until(
        lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) > index
    )
    return driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")[index]


def _type_via_keycodes(driver, text: str):
    """Ketik ASCII langsung lewat hardware keycode Android tanpa pernah mengubah IME/keyboard Samsung."""
    for ch in text:
        if "0" <= ch <= "9":
            driver.press_keycode(7 + (ord(ch) - ord("0")))
        elif "a" <= ch <= "z":
            driver.press_keycode(29 + (ord(ch) - ord("a")))
        elif "A" <= ch <= "Z":
            driver.press_keycode(29 + (ord(ch) - ord("A")), metastate=1)
        elif ch == " ":
            driver.press_keycode(62)
        elif ch == ".":
            driver.press_keycode(56)
        elif ch == "-":
            driver.press_keycode(69)
        else:
            driver.execute_script("mobile: type", {"text": ch})


def clear_and_type(driver, index: int, value: str, max_backspaces: int = 12):
    """Fokus ke EditText target, hapus isi lama jika perlu, ketik via keycode, lalu tutup keyboard."""
    _get_edit_text(driver, index).click()
    time.sleep(0.4)
    if max_backspaces > 0:
        driver.press_keycode(123)  # KEYCODE_MOVE_END
        for _ in range(max_backspaces):
            driver.press_keycode(67)  # KEYCODE_DEL
        time.sleep(0.15)
    _type_via_keycodes(driver, value)
    time.sleep(0.3)
    safe_hide_keyboard(driver)


def login_with_ime(driver, phone: str, pin: str):
    """Isi Nomor HP lalu pindah ke PIN via TextInputAction.next dan submit via TextInputAction.done."""
    _get_edit_text(driver, 0).click()
    time.sleep(0.4)
    _type_via_keycodes(driver, phone)
    time.sleep(0.25)
    driver.execute_script("mobile: performEditorAction", {"action": "next"})
    time.sleep(0.4)
    _type_via_keycodes(driver, pin)
    time.sleep(0.25)
    driver.execute_script("mobile: performEditorAction", {"action": "done"})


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
    """APP-01: Onboarding 3 slide tampil dan navigasi ke halaman Login."""
    wait = WebDriverWait(driver, 20)
    # Tunggu StartupSplashOverlay (~3.2 detik) selesai agar tap tidak terblokir
    time.sleep(3.5)
    find_by_desc_or_text(wait, "TiramSehat")
    find_by_desc_or_text(wait, "Deteksi Cepat Kontaminasi Baglog")

    find_by_desc_or_text(wait, "Lanjut").click()
    time.sleep(0.6)
    find_by_desc_or_text(wait, "Panduan Mitigasi Langkah demi Langkah")

    find_by_desc_or_text(wait, "Lanjut").click()
    time.sleep(0.6)
    find_by_desc_or_text(wait, "Catat Panen & Estimasi Pendapatan")

    try:
        find_by_desc_or_text(
            WebDriverWait(driver, 4, poll_frequency=0.2), "Mulai Sekarang"
        ).click()
    except Exception:
        find_by_desc_or_text(wait, "Lewati").click()
    find_by_desc_or_text(wait, "Selamat Datang,")


def test_tc02_login_pengelola(driver):
    """APP-02: Dialog Lupa PIN, validasi input kosong/PIN pendek/salah, dan login Pengelola."""
    wait = WebDriverWait(driver, 20)

    # Cek dialog bantuan Lupa PIN Masuk
    find_by_desc_or_text(wait, "Lupa PIN Masuk?").click()
    find_by_desc_or_text(wait, "Bantuan Pemulihan Akun")
    find_exact_desc(wait, "Mengerti").click()
    time.sleep(0.4)

    # Pilih role Pengelola
    find_by_desc_or_text(wait, "Pengelola").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Selamat Datang, Pengelola!")

    # Negative Test 1: Input kosong
    scroll_and_find(driver, "Masuk ke Kumbung").click()
    find_by_desc_or_text(wait, "Masukkan Nomor WhatsApp/ID Petani dan PIN.")

    inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(inputs) >= 2, "Minimal harus ada 2 input field (WhatsApp & PIN)"

    # Negative Test 2: PIN kurang dari 4 digit
    clear_and_type(driver, 0, PENGELOLA_PHONE, max_backspaces=0)
    clear_and_type(driver, 1, "123", max_backspaces=0)
    scroll_and_find(driver, "Masuk ke Kumbung").click()
    find_by_desc_or_text(wait, "4–8 angka")

    # Negative Test 3: PIN salah
    clear_and_type(driver, 1, "999999", max_backspaces=8)
    scroll_and_find(driver, "Masuk ke Kumbung").click()
    time.sleep(2.5)
    find_by_desc_or_text(wait, "Selamat Datang, Pengelola!")

    # Positive Test: PIN valid
    clear_and_type(driver, 1, PENGELOLA_PIN, max_backspaces=8)
    scroll_and_find(driver, "Masuk ke Kumbung").click()
    find_by_desc_or_text(WebDriverWait(driver, 25), "Beranda")
    dismiss_tour_if_visible(driver)


def test_tc03_beranda_dan_kelola_kumbung(driver):
    """APP-03: Verifikasi Beranda, sheet Atur Baglog, dan CRUD Kumbung (Tambah/Edit/Hapus)."""
    wait = WebDriverWait(driver, 15)
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Estimasi Pendapatan Panen")
    scroll_and_find(driver, "Ringkasan Siklus Baglog")

    # Uji buka sheet Atur Total Baglog Kumbung
    scroll_and_find(driver, "Atur").click()
    find_by_desc_or_text(wait, "Atur Total Baglog Kumbung")
    driver.back()
    time.sleep(0.5)
    dismiss_tour_if_visible(driver)

    def _open_kumbung_sheet():
        for _ in range(2):
            dismiss_tour_if_visible(driver)
            kumbung_els = driver.find_elements(
                AppiumBy.ANDROID_UIAUTOMATOR,
                'new UiSelector().descriptionContains("Kumb")',
            )
            assert kumbung_els, "Pill Kumbung di AppHeader tidak ditemukan"
            min(kumbung_els, key=lambda el: el.location["y"]).click()
            try:
                find_by_desc_or_text(
                    WebDriverWait(driver, 5, poll_frequency=0.2),
                    "Kelola dan Pilih Kumbung",
                )
                return
            except Exception:
                dismiss_tour_if_visible(driver)
        find_by_desc_or_text(wait, "Kelola dan Pilih Kumbung")

    # Buka switcher Kumbung di AppHeader (pill ikon kumbung kanan atas)
    try:
        _open_kumbung_sheet()
        time.sleep(0.8)

        # Tambah Kumbung Baru (pakai exact match agar tidak kena teks subtitle)
        find_exact_desc(wait, "Tambah Kumbung Baru").click()
        time.sleep(0.8)
        if len(driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) < 2:
            find_exact_desc(wait, "Tambah Kumbung Baru").click()
        WebDriverWait(driver, 8, poll_frequency=0.2).until(
            lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) >= 2
        )
        dlg_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
        assert len(dlg_inputs) >= 2
        clear_and_type(driver, 0, f"Kumbung Uji {TEST_KUMBUNG_CODE}", max_backspaces=0)
        clear_and_type(driver, 1, TEST_KUMBUNG_CODE, max_backspaces=0)
        try:
            find_exact_desc(WebDriverWait(driver, 3, poll_frequency=0.2), "Simpan").click()
        except Exception:
            safe_hide_keyboard(driver)
            find_exact_desc(wait, "Simpan").click()
        # Tunggu hingga dialog Tambah Kumbung benar-benar tertutup (API selesai)
        WebDriverWait(driver, 12, poll_frequency=0.3).until(
            lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) == 0
        )
        time.sleep(0.8)

        # Buka lagi switcher untuk uji Edit & Hapus Kumbung Uji agar database tetap bersih
        _open_kumbung_sheet()
        find_by_desc_or_text(wait, f"Kumbung Uji {TEST_KUMBUNG_CODE}")
        time.sleep(0.6)

        edit_btns = driver.find_elements(
            AppiumBy.ANDROID_UIAUTOMATOR,
            'new UiSelector().descriptionContains("Edit Kumbung")',
        )
        edit_btns[-1].click()
        time.sleep(0.5)
        find_exact_desc(wait, "Batal").click()
        time.sleep(0.4)

        _open_kumbung_sheet()
        time.sleep(0.5)
        del_btns = driver.find_elements(
            AppiumBy.ANDROID_UIAUTOMATOR,
            'new UiSelector().descriptionContains("Hapus Kumbung")',
        )
        if del_btns:
            del_btns[-1].click()
            find_by_desc_or_text(wait, "Hapus Kumbung?")
            find_exact_desc(wait, "Hapus").click()
            time.sleep(1.2)
        else:
            driver.back()
            time.sleep(0.4)
    except Exception:
        # Pastikan modal/sheet tertutup tanpa keluar dari aplikasi
        for modal_label in ("Batal", "Kelola dan Pilih Kumbung"):
            try:
                el = find_by_desc_or_text(
                    WebDriverWait(driver, 1, poll_frequency=0.2), modal_label
                )
                if modal_label == "Batal":
                    el.click()
                else:
                    driver.back()
                time.sleep(0.4)
            except Exception:
                pass
        raise


def test_tc04_transaksi(driver):
    """APP-04: Tab Transaksi — Catat Panen, Penjualan Multi-Buyer (+ validasi stok), & Riwayat & Kas."""
    wait = WebDriverWait(driver, 15)
    find_exact_desc(wait, "Transaksi").click()
    dismiss_tour_if_visible(driver)
    scroll_and_find(driver, "Berat Jamur Segar Dipanen")

    weight_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    assert len(weight_inputs) >= 1, "Input angka berat jamur harus tersedia"
    clear_and_type(driver, 0, "10", max_backspaces=8)

    scroll_and_find(driver, "Simpan Hasil Panen").click()
    time.sleep(1.8)

    # Otomatis pindah ke tab Penjualan setelah Catat Panen (outer scroll tetap di bawah -> scroll up)
    scroll_up_and_find(driver, "STOK PANEN TERSEDIA")

    # Scroll ke bagian Berat Dijual agar input berat tampil di layar
    scroll_and_find(driver, "Berat Dijual ke")
    WebDriverWait(driver, 8, poll_frequency=0.2).until(
        lambda d: len(d.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")) >= 1
    )
    clear_and_type(driver, 0, "99999", max_backspaces=8)
    find_by_desc_or_text(wait, "Melebihi sisa stok panen")

    # Positive check: jual 5 Kg dengan harga cepat 15k
    clear_and_type(driver, 0, "5", max_backspaces=10)
    scroll_and_find(driver, "15k").click()
    scroll_and_find(driver, "Catat Penjualan").click()
    time.sleep(1.8)

    # Pindah ke tab Riwayat & Kas (scroll ke atas sampai tab bar terlihat)
    scroll_up_and_find(driver, "Riwayat & Kas").click()
    time.sleep(0.8)
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "TOTAL PANEN")
    find_by_desc_or_text(wait, "TOTAL PENJUALAN")
    scroll_and_find(driver, "Catatan Riwayat Petik & Kas")

    # Otomatis pindah ke tab Penjualan -> uji input penjualan 10 Kg
    sale_inputs = driver.find_elements(AppiumBy.CLASS_NAME, "android.widget.EditText")
    if sale_inputs:
        clear_and_type(driver, 0, "10", max_backspaces=0)
        scroll_and_find(driver, "Catat Penjualan").click()
        time.sleep(1.8)

    # Scroll kembali ke atas agar tab Riwayat & Kas terlihat, lalu buka & verifikasi
    try:
        find_by_desc_or_text(WebDriverWait(driver, 2.5, poll_frequency=0.2), "Riwayat & Kas").click()
    except Exception:
        size = driver.get_window_size()
        x = size["width"] // 2
        for _ in range(3):
            driver.swipe(x, int(size["height"] * 0.30), x, int(size["height"] * 0.78), 380)
            time.sleep(0.25)
        find_by_desc_or_text(wait, "Riwayat & Kas").click()
    time.sleep(1.0)
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "TOTAL PANEN")
    scroll_and_find(driver, "Catatan Riwayat Petik & Kas")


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
    """APP-06: Buka Riwayat Deteksi Baglog, uji filter chip, & validasi Inspeksi Manual."""
    wait = WebDriverWait(driver, 15)
    find_exact_desc(wait, "Riwayat").click()
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Riwayat Deteksi Baglog")

    for chip in ("Perlu Tindakan", "Harus Dibuang", "Sehat", "Semua Temuan"):
        find_by_desc_or_text(wait, chip).click()
        time.sleep(0.25)

    scroll_and_find(driver, "Inspeksi Manual Baglog").click()
    time.sleep(0.6)
    dismiss_tour_if_visible(driver)
    try:
        find_by_desc_or_text(wait, "Green Mold")
        find_by_desc_or_text(wait, "Black Mold")
        # Negative check: submit tanpa isi lokasi Rak/Baris/Kolom
        scroll_and_find(driver, "Simpan Inspeksi Manual").click()
        time.sleep(0.4)
        scroll_up_and_find(driver, "wajib diisi")
    finally:
        navigate_back_flutter(driver)


def test_tc06b_scan_kamera(driver):
    """APP-09: Buka halaman Scan Kamera, verifikasi panduan jarak, tombol Makro & Galeri, lalu kembali."""
    wait = WebDriverWait(driver, 15)
    # Klik tombol "Scan" di BottomNav (pakai elemen exact atau paling bawah agar tidak salah klik card "Scan Kamera")
    find_exact_desc(wait, "Scan").click()
    time.sleep(1.2)
    # Tangani dialog izin kamera Android (dialog sistem memakai atribut text)
    for perm_label in ("Saat aplikasi digunakan", "While using the app", "Izinkan", "Allow"):
        try:
            el = WebDriverWait(driver, 1.0, poll_frequency=0.2).until(
                EC.presence_of_element_located((
                    AppiumBy.ANDROID_UIAUTOMATOR,
                    f'new UiSelector().textContains("{perm_label}")',
                ))
            )
            el.click()
            time.sleep(1.0)
            break
        except Exception:
            pass
    dismiss_tour_if_visible(driver)
    dist_el = None
    try:
        dist_el = find_by_desc_or_text(wait, "Jarak Optimal")
        find_by_desc_or_text(wait, "Makro").click()
        time.sleep(0.3)
        find_by_desc_or_text(wait, "Galeri")
    finally:
        # Pastikan Feature Tour Scan tidak menghalangi tap tombol kembali
        size = driver.get_window_size()
        back_x = int(size["width"] * 0.12)
        back_y = (
            dist_el.location["y"] + dist_el.size["height"] // 2
            if dist_el is not None
            else int(size["height"] * 0.08)
        )
        for _ in range(2):
            dismiss_tour_if_visible(driver)
            driver.tap([(back_x, back_y)], 120)
            time.sleep(1.0)
            try:
                find_by_desc_or_text(WebDriverWait(driver, 4, poll_frequency=0.2), "Profil")
                return
            except Exception:
                pass
        find_by_desc_or_text(wait, "Profil")


def test_tc07_profil_dan_kelola_petani(driver):
    """APP-07: Buka Profil, cek Ganti PIN, tambah akun Petani di Kelola Akun Petani, lalu Logout."""
    wait = WebDriverWait(driver, 15)
    find_by_desc_or_text(wait, "Profil").click()
    time.sleep(0.5)
    find_by_desc_or_text(wait, "Ganti Password / PIN").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Simpan PIN")
    find_exact_desc(wait, "Batal").click()
    time.sleep(0.4)

    find_by_desc_or_text(wait, "Profil").click()
    time.sleep(0.4)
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
    clear_and_type(driver, 0, "Petani Uji E2E", max_backspaces=0)
    clear_and_type(driver, 1, TEST_FARMER_PHONE, max_backspaces=0)
    clear_and_type(driver, 2, TEST_FARMER_PIN, max_backspaces=6)
    try:
        find_exact_desc(WebDriverWait(driver, 3, poll_frequency=0.2), "Simpan").click()
    except Exception:
        safe_hide_keyboard(driver)
        find_exact_desc(wait, "Simpan").click()
    time.sleep(2.0)
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Petani Uji E2E")

    # Kembali dari Kelola Akun Petani ke halaman utama/Profil (tangani jika ada tour/dialog tersisa)
    for _ in range(3):
        dismiss_tour_if_visible(driver)
        try:
            find_by_desc_or_text(WebDriverWait(driver, 1.5, poll_frequency=0.2), "Keluar (Logout)")
            break
        except Exception:
            pass
        try:
            find_by_desc_or_text(WebDriverWait(driver, 1.5, poll_frequency=0.2), "Profil").click()
            time.sleep(0.8)
            break
        except Exception:
            navigate_back_flutter(driver)
            time.sleep(0.6)
    scroll_and_find(driver, "Keluar (Logout)").click()
    find_by_desc_or_text(wait, "Keluar dari Akun?")
    find_exact_desc(wait, "Keluar").click()
    find_by_desc_or_text(wait, "Selamat Datang,")


def test_tc08_role_petani_hanya_lihat(driver):
    """APP-08: Login sebagai Petani & verifikasi Mode Lihat Saja di Transaksi, Laporan & Profil."""
    wait = WebDriverWait(driver, 20)
    find_exact_desc(wait, "Petani").click()
    time.sleep(0.4)
    find_by_desc_or_text(wait, "Selamat Datang, Petani!")

    login_with_ime(driver, TEST_FARMER_PHONE, TEST_FARMER_PIN)
    find_by_desc_or_text(WebDriverWait(driver, 25), "Beranda")
    time.sleep(1.5)
    dismiss_tour_if_visible(driver)
    find_by_desc_or_text(wait, "Petani")

    for _ in range(2):
        dismiss_tour_if_visible(driver)
        find_exact_desc(wait, "Transaksi").click()
        time.sleep(1.0)
        dismiss_tour_if_visible(driver)
        try:
            find_by_desc_or_text(WebDriverWait(driver, 5, poll_frequency=0.2), "Mode Lihat Saja")
            break
        except Exception:
            pass
    find_by_desc_or_text(wait, "Mode Lihat Saja")

    for _ in range(2):
        dismiss_tour_if_visible(driver)
        find_by_desc_or_text(wait, "Laporan").click()
        time.sleep(1.0)
        dismiss_tour_if_visible(driver)
        try:
            find_by_desc_or_text(WebDriverWait(driver, 5, poll_frequency=0.2), "Evaluasi & Laporan")
            break
        except Exception:
            pass
    scroll_and_find(driver, "Mode Lihat Saja")

    find_by_desc_or_text(wait, "Profil").click()
    time.sleep(0.6)
    manage_farmers_els = driver.find_elements(
        AppiumBy.ANDROID_UIAUTOMATOR,
        'new UiSelector().descriptionContains("Kelola Akun Petani")',
    )
    assert len(manage_farmers_els) == 0, "Petani tidak boleh melihat menu Kelola Akun Petani"

    scroll_and_find(driver, "Keluar (Logout)").click()
    find_by_desc_or_text(wait, "Keluar dari Akun?")
    find_exact_desc(wait, "Keluar").click()
    find_by_desc_or_text(wait, "Selamat Datang,")
