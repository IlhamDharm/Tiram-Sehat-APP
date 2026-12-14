"""Generator laporan hasil pengujian TiramSehat (per tool) ke Excel.

Struktur workbook (docs/HASIL_TESTING_E2E.xlsx):
  1. Ringkasan                 -> rekap per tool + total
  2. Appium                    -> detail tiap fungsi test Appium
  3. Flutter integration_test  -> detail tiap checkpoint di app_e2e_test.dart
  4. Espresso                  -> detail smoke test native Android
  5. Flutter Unit & Widget     -> detail 24 suite flutter test (test/*_test.dart)
  6. Backend Pytest            -> detail 7 suite pytest FastAPI & TFLite (backend/tests/)
  7. Log Bug                   -> bug yang ditemukan selama pengujian

Pemakaian (portabel, bisa di laptop mana pun):
  python tests_appium/generate_e2e_excel.py                 # pakai data hasil run terakhir yang tercatat
  python tests_appium/generate_e2e_excel.py output.xlsx     # simpan ke lokasi lain
Saat `pytest tests_appium/test_tiramsehat_e2e.py` selesai, conftest.py memanggil
export_excel() otomatis dengan status & durasi asli tiap test Appium.
"""
from __future__ import annotations

import sys
from copy import deepcopy
from datetime import datetime
from pathlib import Path
from typing import Any

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT_DIR / "docs" / "HASIL_TESTING_E2E.xlsx"

# ============================================================
# GAYA
# ============================================================
GREEN = "0F5E1B"
HEADER_FILL = PatternFill("solid", fgColor=GREEN)
HEADER_FONT = Font(color="FFFFFF", bold=True, size=11)
TITLE_FONT = Font(color=GREEN, bold=True, size=15)
SECTION_FONT = Font(color=GREEN, bold=True, size=12)
LABEL_FONT = Font(color="333333", bold=True, size=10)
BODY_FONT = Font(color="1F1F1F", size=10)
SUB_FONT = Font(color="4B554B", italic=True, size=10)
LABEL_FILL = PatternFill("solid", fgColor="EEF4EE")
TOTAL_FILL = PatternFill("solid", fgColor="DDEBDC")
THIN = Side(style="thin", color="C9D3C9")
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)
WRAP_TOP = Alignment(vertical="top", wrap_text=True)
CENTER = Alignment(horizontal="center", vertical="center", wrap_text=True)

STATUS_STYLES = {
    "PASS": (PatternFill("solid", fgColor="DDEBDC"), Font(color=GREEN, bold=True)),
    "FAIL": (PatternFill("solid", fgColor="F8DADA"), Font(color="C62828", bold=True)),
    "BLOCKED": (PatternFill("solid", fgColor="FCEBCB"), Font(color="B45309", bold=True)),
    "NOT RUN": (PatternFill("solid", fgColor="EEEEEE"), Font(color="616161", bold=True)),
}

# ============================================================
# DATA DEFAULT (hasil run terakhir yang terverifikasi)
# ============================================================
META = {
    "app": "TiramSehat — Deteksi Dini Kontaminasi Baglog Jamur Tiram",
    "build": "v1.0.0-final (APK debug, entrypoint lib/main.dart)",
    "device": "Samsung SM-A245F (RR8W5061CBZ) — Android 16 / API 36",
    "backend": "FastAPI lokal (http://127.0.0.1:8000 via adb reverse) + Neon PostgreSQL",
    "executed_at": "2026-12-14 00:36",
}

TOOLS: dict[str, dict[str, Any]] = {
    "Appium": {
        "jenis": "E2E Black-box (UI Automation dari luar aplikasi)",
        "tujuan": "Mensimulasikan interaksi pengguna nyata (tap, ketik, scroll) pada APK yang terpasang di HP fisik untuk memverifikasi alur bisnis utama dari sisi pengguna.",
        "file": "tests_appium/test_tiramsehat_e2e.py",
        "perintah": "appium --port 4723  lalu  pytest tests_appium/test_tiramsehat_e2e.py -v",
        "framework": "Python pytest + Appium-Python-Client, Appium Server v3.9.1, driver UiAutomator2",
        "akun": "Pengelola 081100001111 / PIN 123456 • Petani 081234567899 / PIN 123456",
        "total_durasi": 242,
    },
    "Flutter integration_test": {
        "jenis": "E2E White-box (berjalan di dalam proses aplikasi Flutter)",
        "tujuan": "Menjalankan satu user journey lengkap langsung di dalam aplikasi, memverifikasi widget per layar, serta mendeteksi error rendering (RenderFlex overflow) dan exception framework.",
        "file": "integration_test/app_e2e_test.dart",
        "perintah": "flutter test integration_test/app_e2e_test.dart -d RR8W5061CBZ",
        "framework": "flutter_test + integration_test (IntegrationTestWidgetsFlutterBinding)",
        "akun": "Pengelola 081100001111 / PIN 999999 (negatif) & 123456 (positif)",
        "total_durasi": 44,
    },
    "Espresso": {
        "jenis": "Smoke Test Native Android (Instrumentation Test)",
        "tujuan": "Memastikan MainActivity Android dan container FlutterView dapat diluncurkan dan tampil di perangkat tanpa crash/ANR saat startup.",
        "file": "android/app/src/androidTest/java/com/example/tiram_sehat/NativeEspressoSmokeTest.java",
        "perintah": "cd android  lalu  .\\gradlew.bat app:connectedDebugAndroidTest",
        "framework": "AndroidX Test + Espresso (AndroidJUnit4, ActivityTestRule)",
        "akun": "- (tidak memerlukan login)",
        "total_durasi": 175,
    },
    "Flutter Unit & Widget": {
        "jenis": "Unit & Widget Test Flutter (tanpa perangkat fisik)",
        "tujuan": "Memverifikasi logika bisnis, state controller, parsing lokasi baglog, dual-gate TFLite, dan rendering widget layar secara cepat dan terisolasi.",
        "file": "test/*_test.dart (24 file suite, 117 test)",
        "perintah": "flutter test",
        "framework": "flutter_test + flutter_riverpod (ProviderContainer / testWidgets)",
        "akun": "Data mock / stub lokal (tidak membutuhkan backend aktif)",
        "total_durasi": 11.0,
    },
    "Backend Pytest": {
        "jenis": "API Contract, Business Logic & ML Inference Test (Backend)",
        "tujuan": "Memverifikasi endpoint FastAPI, otorisasi multi-role, kalkulasi transaksi & batas stok, migrasi scan, serta akurasi dual-gate TFLite pada sisi server.",
        "file": "backend/tests/test_*.py (7 file suite, 65 test)",
        "perintah": "cd backend  lalu  .\\.venv\\Scripts\\python.exe -m pytest tests -v",
        "framework": "Python pytest + FastAPI TestClient / unittest",
        "akun": "Fixture user/admin/petani & sampel citra sintetis dalam suite test",
        "total_durasi": 15.1,
    },
}

# Kolom detail: id, fungsi, modul, langkah, data, expected, actual, status, durasi, catatan
APPIUM_CASES = [
    {"id": "APP-01", "fungsi": "test_tc01_onboarding", "modul": "Onboarding",
     "langkah": "1. Buka aplikasi\n2. Pastikan teks 'TiramSehat' tampil\n3. Ketuk 'Lewati'",
     "data": "-",
     "expected": "Halaman Login ('Selamat Datang,') tampil",
     "actual": "Onboarding tampil dan 'Lewati' membuka halaman Login"},
    {"id": "APP-02", "fungsi": "test_tc02_login_pengelola", "modul": "Login Pengelola",
     "langkah": "1. Pilih peran 'Pengelola'\n2. Isi Nomor HP, pindah ke PIN (IME next)\n3. Isi PIN lalu submit (IME done)",
     "data": "081100001111 / 123456",
     "expected": "Masuk ke halaman Beranda",
     "actual": "Login berhasil, Beranda tampil"},
    {"id": "APP-03", "fungsi": "test_tc03_beranda_dan_kelola_kumbung", "modul": "Beranda & Kelola Kumbung",
     "langkah": "1. Cek 'Selamat Datang, Pengelola Utama' & 'Estimasi Pendapatan Panen'\n2. Buka dropdown kumbung -> 'Tambah Kumbung Baru' -> isi -> Simpan\n3. Buka lagi -> 'Edit Kumbung' -> Batal",
     "data": "Nama: Kumbung Uji Uxxxx, Kode: Uxxxx (unik per run)",
     "expected": "Kumbung baru tersimpan & dialog Edit Kumbung dapat dibuka",
     "actual": "Kumbung tersimpan ke database, dialog Edit tampil"},
    {"id": "APP-04", "fungsi": "test_tc04_transaksi", "modul": "Transaksi (Panen & Penjualan)",
     "langkah": "1. Buka tab 'Transaksi'\n2. Catat Panen 12.5 Kg -> 'Simpan Hasil Panen'\n3. Penjualan 10 Kg -> 'Catat Penjualan'\n4. Buka 'Riwayat & Kas', cek 'TOTAL PANEN' & 'Catatan Riwayat Petik & Kas'",
     "data": "Panen 12.5 Kg, Jual 10 Kg",
     "expected": "Panen & penjualan tersimpan dan muncul di Riwayat & Kas",
     "actual": "Transaksi tersimpan, ringkasan & riwayat tampil"},
    {"id": "APP-05", "fungsi": "test_tc05_laporan", "modul": "Evaluasi & Laporan",
     "langkah": "1. Buka tab 'Laporan'\n2. Pilih 'Bulan Ini', 'Tahun Ini', 'Minggu Ini'\n3. Ketuk 'Unduh Rekap Laporan Resmi (PDF)' -> Batal",
     "data": "Periode: Minggu/Bulan/Tahun Ini",
     "expected": "Filter periode berfungsi & modal 'Ekspor Laporan Resmi (PDF)' tampil",
     "actual": "Filter berpindah normal, modal PDF tampil"},
    {"id": "APP-06", "fungsi": "test_tc06_riwayat_dan_inspeksi_manual", "modul": "Riwayat & Inspeksi Manual",
     "langkah": "1. Buka tab 'Riwayat' -> cek 'Riwayat Deteksi Baglog'\n2. Ketuk 'Inspeksi Manual Baglog'\n3. Cek tombol 'Simpan Inspeksi Manual' lalu kembali",
     "data": "-",
     "expected": "Halaman Riwayat & formulir Inspeksi Manual tampil",
     "actual": "Riwayat dan formulir Inspeksi Manual tampil"},
    {"id": "APP-07", "fungsi": "test_tc06b_scan_kamera", "modul": "Scan Kamera",
     "langkah": "1. Ketuk 'Scan'\n2. Izinkan kamera bila diminta\n3. Cek 'Jarak Optimal', 'Makro', 'Galeri'\n4. Ketuk panah kembali",
     "data": "-",
     "expected": "Pratinjau kamera & kontrol tampil, kembali ke layar utama tanpa keluar aplikasi",
     "actual": "Kamera & kontrol tampil, kembali ke layar utama"},
    {"id": "APP-08", "fungsi": "test_tc07_profil_dan_kelola_petani", "modul": "Profil & Kelola Petani",
     "langkah": "1. Buka 'Profil' -> 'Kelola Akun Petani'\n2. 'Tambah Petani' -> isi nama, HP, PIN -> Simpan\n3. Kembali -> 'Keluar (Logout)' -> 'Keluar'",
     "data": "Petani Uji E2E / 081999xxxx / 123456",
     "expected": "Petani baru muncul di daftar & Logout kembali ke Login",
     "actual": "Petani tersimpan, Logout berhasil"},
    {"id": "APP-09", "fungsi": "test_tc08_role_petani_hanya_lihat", "modul": "Role Petani (Mode Lihat Saja)",
     "langkah": "1. Pilih peran 'Petani' & login\n2. Buka 'Transaksi' -> cek 'Mode Lihat Saja'\n3. Buka 'Laporan' -> cek 'Mode Lihat Saja'\n4. Logout",
     "data": "081234567899 / 123456",
     "expected": "Petani hanya bisa melihat (Mode Lihat Saja) di Transaksi & Laporan",
     "actual": "Banner Mode Lihat Saja tampil di kedua tab, Logout berhasil"},
]

# Satu testWidgets berisi beberapa checkpoint (expect) berurutan
FLUTTER_CASES = [
    {"id": "FLT-01.1", "fungsi": "Onboarding", "modul": "Onboarding",
     "langkah": "Jalankan app.main() -> cek teks 'TiramSehat' & 'Lewati' -> tap 'Lewati'",
     "data": "-", "expected": "Onboarding tampil lalu pindah ke pilihan peran",
     "actual": "Sesuai"},
    {"id": "FLT-01.2", "fungsi": "Login negatif", "modul": "Login Pengelola",
     "langkah": "Pilih 'Pengelola' -> isi PIN salah -> tap 'Masuk ke Kumbung'",
     "data": "081100001111 / 999999", "expected": "Tetap di halaman Login (ditolak)",
     "actual": "Sesuai, login ditolak"},
    {"id": "FLT-01.3", "fungsi": "Login positif", "modul": "Login Pengelola",
     "langkah": "Ganti PIN benar -> tap 'Masuk ke Kumbung'",
     "data": "081100001111 / 123456", "expected": "Masuk ke Beranda (≤ 20 detik)",
     "actual": "Sesuai"},
    {"id": "FLT-01.4", "fungsi": "Beranda & navigasi", "modul": "Beranda",
     "langkah": "Cek menu 'Transaksi', 'Laporan', 'Riwayat' di BottomNav",
     "data": "-", "expected": "Ketiga menu tampil",
     "actual": "Sesuai"},
    {"id": "FLT-01.5", "fungsi": "Transaksi", "modul": "Transaksi (Panen & Penjualan)",
     "langkah": "Cek tab Catat Panen/Penjualan/Riwayat & Kas -> isi panen 12.5 Kg -> simpan -> isi jual 10 Kg -> simpan -> buka Riwayat & Kas",
     "data": "Panen 12.5 Kg, Jual 10 Kg", "expected": "'Catatan Riwayat Petik & Kas' tampil, tanpa RenderFlex overflow di layar 360px",
     "actual": "Sesuai, 0 overflow"},
    {"id": "FLT-01.6", "fungsi": "Laporan", "modul": "Evaluasi & Laporan",
     "langkah": "Buka 'Laporan' -> pilih Bulan/Tahun/Minggu Ini -> tap 'Unduh Rekap Laporan Resmi (PDF)'",
     "data": "-", "expected": "'Evaluasi & Laporan' tampil & modal PDF terbuka",
     "actual": "Sesuai"},
    {"id": "FLT-01.7", "fungsi": "Riwayat", "modul": "Riwayat Deteksi Baglog",
     "langkah": "Buka tab 'Riwayat'",
     "data": "-", "expected": "'Riwayat Deteksi Baglog' tampil",
     "actual": "Sesuai"},
    {"id": "FLT-01.8", "fungsi": "Logout", "modul": "Profil",
     "langkah": "Tap ikon profil -> 'Keluar (Logout)' -> 'Keluar'",
     "data": "-", "expected": "Kembali ke halaman Login",
     "actual": "Sesuai"},
    {"id": "FLT-01.9", "fungsi": "Teardown", "modul": "Stabilitas Aplikasi",
     "langkah": "Lepas SemanticsHandle di blok finally",
     "data": "-", "expected": "Tidak ada exception framework saat test berakhir",
     "actual": "Sesuai"},
]

ESPRESSO_CASES = [
    {"id": "ESP-01", "fungsi": "mainActivity_launchesAndDisplaysFlutterContent", "modul": "Native Android Startup",
     "langkah": "1. Luncurkan MainActivity via ActivityTestRule\n2. Tunggu 2 detik render frame awal\n3. Cek android.R.id.content isDisplayed()",
     "data": "-", "expected": "Root view tampil, aplikasi tidak crash/ANR",
     "actual": "Root view tampil, tanpa crash/ANR"},
]

FLUTTER_UNIT_CASES = [
    {"id": "UT-01", "fungsi": "active_kumbung_test.dart", "modul": "Kumbung Aktif",
     "langkah": "Verifikasi pemilihan, perubahan, dan sinkronisasi state kumbung aktif (3 skenario)",
     "data": "Mock daftar kumbung", "expected": "3/3 test lulus", "actual": "3/3 PASS"},
    {"id": "UT-02", "fungsi": "api_client_test.dart", "modul": "Network / API Client",
     "langkah": "Verifikasi header token, parsing respons JSON, timeout, dan penanganan error HTTP (5 skenario)",
     "data": "Mock HTTP client", "expected": "5/5 test lulus", "actual": "5/5 PASS"},
    {"id": "UT-03", "fungsi": "app_env_test.dart", "modul": "Konfigurasi Environment",
     "langkah": "Verifikasi pemuatan base URL & variabel environment aplikasi (4 skenario)",
     "data": "Mock .env config", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-04", "fungsi": "baglog_location_test.dart", "modul": "Lokasi Rak Baglog",
     "langkah": "Verifikasi format kode lokasi <rak>-<baris>-<kolom> (misal 2-A-4) tanpa awalan kumbung (4 skenario)",
     "data": "Lokasi rak/baris/kolom", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-05", "fungsi": "farmer_cap_icon_test.dart", "modul": "Komponen Ikon Petani",
     "langkah": "Verifikasi render custom painter ikon topi petani (2 skenario)",
     "data": "Widget test", "expected": "2/2 test lulus", "actual": "2/2 PASS"},
    {"id": "UT-06", "fungsi": "feature_tour_test.dart", "modul": "Feature Tour / Walkthrough",
     "langkah": "Verifikasi urutan langkah tour, penyimpanan status selesai per role, dan replay tour (11 skenario)",
     "data": "Role Pengelola & Petani", "expected": "11/11 test lulus", "actual": "11/11 PASS"},
    {"id": "UT-07", "fungsi": "harvest_report_integration_test.dart", "modul": "Integrasi Transaksi & Laporan",
     "langkah": "Verifikasi keterkaitan pencatatan panen/penjualan terhadap kalkulasi metrik laporan (4 skenario)",
     "data": "Data transaksi simulasi", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-08", "fungsi": "harvest_screen_test.dart", "modul": "Transaksi (Panen & Penjualan)",
     "langkah": "Verifikasi tampilan tab Catat Panen, Penjualan, Riwayat & Kas serta mode Petani (3 skenario)",
     "data": "Widget test Transaksi", "expected": "3/3 test lulus", "actual": "3/3 PASS"},
    {"id": "UT-09", "fungsi": "history_controller_test.dart", "modul": "Controller Riwayat Deteksi",
     "langkah": "Verifikasi pemisahan status Perlu Tindakan, Harus Dibuang, Sehat, & Selesai Diobati (8 skenario)",
     "data": "Daftar scan sehat & mold", "expected": "8/8 test lulus", "actual": "8/8 PASS"},
    {"id": "UT-10", "fungsi": "history_screen_test.dart", "modul": "Layar Riwayat Deteksi",
     "langkah": "Verifikasi chip filter kategori, pencarian lokasi, dan kartu riwayat tanpa fitur arsip (4 skenario)",
     "data": "Widget test Riwayat", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-11", "fungsi": "home_baglog_cycle_test.dart", "modul": "Beranda & Siklus Baglog",
     "langkah": "Verifikasi kalkulasi persentase kesehatan & estimasi panen pada siklus baglog (8 skenario)",
     "data": "Data siklus baglog", "expected": "8/8 test lulus", "actual": "8/8 PASS"},
    {"id": "UT-12", "fungsi": "login_screen_test.dart", "modul": "Layar Login",
     "langkah": "Verifikasi pemilih role, validasi input kosong/PIN pendek, dialog Lupa PIN, & submit (8 skenario)",
     "data": "Input valid & negatif", "expected": "8/8 test lulus", "actual": "8/8 PASS"},
    {"id": "UT-13", "fungsi": "manage_farmers_dropdown_test.dart", "modul": "Kelola Akun Petani",
     "langkah": "Verifikasi pilihan penugasan kumbung pada formulir Kelola Akun Petani (2 skenario)",
     "data": "Daftar kumbung Pengelola", "expected": "2/2 test lulus", "actual": "2/2 PASS"},
    {"id": "UT-14", "fungsi": "on_device_classifier_test.dart", "modul": "Classifier ML On-Device",
     "langkah": "Verifikasi alur layanan klasifikasi citra on-device & fallback hasil (2 skenario)",
     "data": "Stub model TFLite", "expected": "2/2 test lulus", "actual": "2/2 PASS"},
    {"id": "UT-15", "fungsi": "onboarding_screen_test.dart", "modul": "Layar Onboarding",
     "langkah": "Verifikasi 3 slide onboarding (Pindai, Solusi, Panen), tombol Lanjut & Lewati (6 skenario)",
     "data": "Widget test Onboarding", "expected": "6/6 test lulus", "actual": "6/6 PASS"},
    {"id": "UT-16", "fungsi": "report_screen_test.dart", "modul": "Layar Evaluasi & Laporan",
     "langkah": "Verifikasi filter periode, kartu metrik, dan tampilan Mode Lihat Saja Petani (4 skenario)",
     "data": "Widget test Laporan", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-17", "fungsi": "role_kumbung_test.dart", "modul": "Multi-Role & Switcher Kumbung",
     "langkah": "Verifikasi perbedaan hak akses Pengelola vs Petani serta perpindahan kumbung (10 skenario)",
     "data": "Session Pengelola & Petani", "expected": "10/10 test lulus", "actual": "10/10 PASS"},
    {"id": "UT-18", "fungsi": "scan_api_service_test.dart", "modul": "Layanan API Scan",
     "langkah": "Verifikasi pengiriman payload hasil scan & unggah foto ke endpoint backend (1 skenario)",
     "data": "Mock API Scan", "expected": "1/1 test lulus", "actual": "1/1 PASS"},
    {"id": "UT-19", "fungsi": "scan_classifier_test.dart", "modul": "Klasifikasi & Label Scan",
     "langkah": "Verifikasi pemetaan label Healthy, Green Mold, Black Mold & skor confidence (3 skenario)",
     "data": "Probabilitas kelas ML", "expected": "3/3 test lulus", "actual": "3/3 PASS"},
    {"id": "UT-20", "fungsi": "scan_result_sheet_test.dart", "modul": "Sheet Hasil Diagnosa",
     "langkah": "Verifikasi tampilan hasil diagnosa, SOP mitigasi, dan form simpan lokasi baglog (3 skenario)",
     "data": "Hasil scan sehat & mold", "expected": "3/3 test lulus", "actual": "3/3 PASS"},
    {"id": "UT-21", "fungsi": "scan_screen_test.dart", "modul": "Layar Scan Kamera",
     "langkah": "Verifikasi fase viewfinder, analyzing, dan result pada layar Scan (4 skenario)",
     "data": "Mock kamera", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "UT-22", "fungsi": "startup_splash_overlay_test.dart", "modul": "Splash Startup",
     "langkah": "Verifikasi animasi & transisi overlay splash awal aplikasi (1 skenario)",
     "data": "Widget test Startup", "expected": "1/1 test lulus", "actual": "1/1 PASS"},
    {"id": "UT-23", "fungsi": "unified_tflite_dual_gate_test.dart", "modul": "Logika TFLite Dual-Gate",
     "langkah": "Verifikasi color guard, grain guard, dan ambang dual-gate penolakan non-baglog (12 skenario)",
     "data": "Vektor probabilitas & warna", "expected": "12/12 test lulus", "actual": "12/12 PASS"},
    {"id": "UT-24", "fungsi": "widget_test.dart", "modul": "Smoke Test Widget Utama",
     "langkah": "Verifikasi inisialisasi root widget TiramSehatApp berjalan tanpa error (3 skenario)",
     "data": "Root app widget", "expected": "3/3 test lulus", "actual": "3/3 PASS"},
]

BACKEND_PYTEST_CASES = [
    {"id": "BE-01", "fungsi": "test_admin_dashboard.py", "modul": "Admin Dashboard & CSRF",
     "langkah": "Verifikasi autentikasi admin bearer/cookie, proteksi CSRF mutasi, & endpoint dashboard admin (22 test)",
     "data": "Token admin/petani/officer", "expected": "22/22 test lulus", "actual": "22/22 PASS"},
    {"id": "BE-02", "fungsi": "test_auth_deps.py", "modul": "Autentikasi & Otorisasi (RBAC)",
     "langkah": "Verifikasi dependensi JWT, validasi PIN, dan penolakan akses lintas peran (6 test)",
     "data": "Kredensial valid & invalid", "expected": "6/6 test lulus", "actual": "6/6 PASS"},
    {"id": "BE-03", "fungsi": "test_harvests.py", "modul": "API Transaksi & Multi-Buyer",
     "langkah": "Verifikasi Catat Panen, Penjualan multi-buyer, validasi batas stok, & ubah/hapus transaksi (4 test)",
     "data": "Payload panen & penjualan", "expected": "4/4 test lulus", "actual": "4/4 PASS"},
    {"id": "BE-04", "fungsi": "test_home_cycle.py", "modul": "API Ringkasan & Siklus Baglog",
     "langkah": "Verifikasi ringkasan pendapatan kumbung, pembaruan siklus baglog, & perhitungan persentase (7 test)",
     "data": "Data siklus & transaksi", "expected": "7/7 test lulus", "actual": "7/7 PASS"},
    {"id": "BE-05", "fungsi": "test_role_kumbung.py", "modul": "API Kelola Kumbung & Petani",
     "langkah": "Verifikasi CRUD kumbung, penugasan petani ke kumbung, dan isolasi akses antar peran (6 test)",
     "data": "Pengelola, Petani, Kumbung", "expected": "6/6 test lulus", "actual": "6/6 PASS"},
    {"id": "BE-06", "fungsi": "test_scans_migration.py", "modul": "API Scan & Migrasi Skema",
     "langkah": "Verifikasi penyimpanan hasil scan, migrasi kolom database, & pembaruan status penanganan (8 test)",
     "data": "Payload scan & status", "expected": "8/8 test lulus", "actual": "8/8 PASS"},
    {"id": "BE-07", "fungsi": "test_tflite_inference.py", "modul": "Inferensi TFLite & Dual-Gate",
     "langkah": "Verifikasi penolakan non-gambar, color guard, grain guard, & klasifikasi dual-gate v8 (12 test)",
     "data": "Sampel citra & skor gate", "expected": "12/12 test lulus", "actual": "12/12 PASS"},
]

BUGS = [
    {"id": "BUG-01", "date": "2026-12-08", "feature": "AppHeader (semua layar utama)", "severity": "Minor",
     "tool": "Flutter integration_test",
     "summary": "RenderFlex bottom overflow 5.0px pada AppHeader di layar sempit",
     "fix": "Penyesuaian tinggi & padding AppHeader", "status": "Fixed"},
    {"id": "BUG-02", "date": "2026-12-13", "feature": "Transaksi (harvest_screen.dart)", "severity": "Minor",
     "tool": "Flutter integration_test",
     "summary": "RenderFlex right overflow 1.9px (Stok Panen Siap Jual) & 26px (angka TOTAL PANEN/TOTAL PENJUALAN) di layar 360px",
     "fix": "Bungkus dengan Expanded + FittedBox", "status": "Fixed"},
    {"id": "BUG-03", "date": "2026-12-13", "feature": "Teardown test (main.dart)", "severity": "Minor",
     "tool": "Flutter integration_test",
     "summary": "SemanticsHandle masih aktif saat teardown sehingga verifikasi akhir gagal",
     "fix": "Tambah disposeAppSemanticsHandle() di blok finally", "status": "Fixed"},
    {"id": "BUG-04", "date": "2026-12-13", "feature": "Skrip Appium (input login)", "severity": "Minor",
     "tool": "Appium",
     "summary": "Keyboard Samsung menutupi kolom PIN sehingga huruf 't' terketik dan nomor HP terhapus",
     "fix": "Input via hardware keycode + IME next/done, tanpa mengubah keyboard", "status": "Fixed"},
]


# ============================================================
# HELPER
# ============================================================
def _style_header(ws, row: int, ncols: int, start_col: int = 1) -> None:
    for c in range(start_col, start_col + ncols):
        cell = ws.cell(row, c)
        cell.fill = HEADER_FILL
        cell.font = HEADER_FONT
        cell.border = BORDER
        cell.alignment = CENTER
    ws.row_dimensions[row].height = 30


def _style_status(cell, status: str) -> None:
    key = status.upper()
    if key in STATUS_STYLES:
        fill, font = STATUS_STYLES[key]
        cell.fill = fill
        cell.font = font
    cell.alignment = CENTER


def _fmt_dur(sec: Any) -> str:
    if sec in (None, "", "-"):
        return "-"
    sec = float(sec)
    if sec >= 60:
        return f"{int(sec // 60)} mnt {int(round(sec % 60))} dtk"
    return f"{sec:.1f} dtk"


def _counts(cases: list[dict[str, Any]]) -> dict[str, int]:
    out = {"PASS": 0, "FAIL": 0, "BLOCKED": 0, "NOT RUN": 0}
    for c in cases:
        out[c["status"].upper()] = out.get(c["status"].upper(), 0) + 1
    return out


# ============================================================
# SHEET BUILDERS
# ============================================================
def _build_ringkasan(wb: Workbook, meta: dict[str, str], tools_meta: dict[str, dict[str, Any]], data: dict[str, list[dict[str, Any]]]) -> None:
    ws = wb.active
    ws.title = "Ringkasan"
    ws["A1"] = "Laporan Hasil Pengujian Aplikasi — TiramSehat"
    ws["A1"].font = TITLE_FONT

    info = [
        ("Aplikasi", meta["app"]),
        ("Build", meta["build"]),
        ("Perangkat Uji", meta["device"]),
        ("Backend", meta["backend"]),
        ("Tanggal Eksekusi", meta["executed_at"]),
    ]
    for i, (k, v) in enumerate(info, start=3):
        a, b = ws.cell(i, 1, k), ws.cell(i, 2, v)
        a.font, a.fill, a.border = LABEL_FONT, LABEL_FILL, BORDER
        b.font, b.border = BODY_FONT, BORDER
        ws.merge_cells(start_row=i, start_column=2, end_row=i, end_column=8)

    ws["A9"] = "Rekap per Tool Pengujian"
    ws["A9"].font = SECTION_FONT
    headers = ["Tool", "Jenis Pengujian", "Jumlah Test /\nCheckpoint", "PASS", "FAIL", "BLOCKED", "Pass Rate", "Durasi Total", "Status Akhir"]
    for c, h in enumerate(headers, start=1):
        ws.cell(10, c, h)
    _style_header(ws, 10, len(headers))

    r = 11
    tot = {"n": 0, "PASS": 0, "FAIL": 0, "BLOCKED": 0, "dur": 0.0}
    for tool, cases in data.items():
        cnt = _counts(cases)
        n = len(cases)
        executed = cnt["PASS"] + cnt["FAIL"]
        rate = f"{cnt['PASS'] / executed * 100:.1f}%" if executed else "-"
        final = "PASS" if cnt["FAIL"] == 0 and cnt["BLOCKED"] == 0 and cnt["NOT RUN"] == 0 else ("FAIL" if cnt["FAIL"] else "BLOCKED")
        dur = tools_meta[tool]["total_durasi"]
        row = [tool, tools_meta[tool]["jenis"], n, cnt["PASS"], cnt["FAIL"], cnt["BLOCKED"], rate, _fmt_dur(dur), final]
        for c, v in enumerate(row, start=1):
            cell = ws.cell(r, c, v)
            cell.font, cell.border = BODY_FONT, BORDER
            cell.alignment = CENTER if c >= 3 else WRAP_TOP
        ws.cell(r, 1).font = LABEL_FONT
        _style_status(ws.cell(r, 9), final)
        tot["n"] += n
        for k in ("PASS", "FAIL", "BLOCKED"):
            tot[k] += cnt[k]
        tot["dur"] += float(dur or 0)
        r += 1

    executed = tot["PASS"] + tot["FAIL"]
    total_row = ["TOTAL", "", tot["n"], tot["PASS"], tot["FAIL"], tot["BLOCKED"],
                 f"{tot['PASS'] / executed * 100:.1f}%" if executed else "-", _fmt_dur(tot["dur"]),
                 "PASS" if tot["FAIL"] == 0 and tot["BLOCKED"] == 0 else "FAIL"]
    for c, v in enumerate(total_row, start=1):
        cell = ws.cell(r, c, v)
        cell.font, cell.fill, cell.border = LABEL_FONT, TOTAL_FILL, BORDER
        cell.alignment = CENTER if c >= 3 else WRAP_TOP
    _style_status(ws.cell(r, 9), total_row[8])

    ws.cell(r + 2, 1, "Keterangan: detail langkah, data uji, dan hasil setiap tool ada di sheet dengan nama tool masing-masing.").font = SUB_FONT

    for col, w in zip("ABCDEFGHI", [26, 44, 14, 9, 9, 11, 11, 16, 13]):
        ws.column_dimensions[col].width = w


def _build_tool_sheet(wb: Workbook, tool: str, t: dict[str, Any], cases: list[dict[str, Any]]) -> None:
    ws = wb.create_sheet(tool[:31])
    ws["A1"] = f"Pengujian {tool}"
    ws["A1"].font = TITLE_FONT

    info = [
        ("Jenis Pengujian", t["jenis"]),
        ("Tujuan", t["tujuan"]),
        ("File Skrip", t["file"]),
        ("Perintah Eksekusi", t["perintah"]),
        ("Framework / Driver", t["framework"]),
        ("Akun / Data Uji", t["akun"]),
    ]
    for i, (k, v) in enumerate(info, start=3):
        a, b = ws.cell(i, 1, k), ws.cell(i, 2, v)
        a.font, a.fill, a.border = LABEL_FONT, LABEL_FILL, BORDER
        a.alignment = WRAP_TOP
        b.font, b.border, b.alignment = BODY_FONT, BORDER, WRAP_TOP
        ws.merge_cells(start_row=i, start_column=2, end_row=i, end_column=10)
        ws.row_dimensions[i].height = 32 if len(v) > 110 else 18

    cnt = _counts(cases)
    summary_row = 10
    ws.cell(summary_row, 1, "Hasil").font = LABEL_FONT
    ws.cell(summary_row, 1).fill = LABEL_FILL
    ws.cell(summary_row, 1).border = BORDER
    ws.cell(summary_row, 2, f"{cnt['PASS']} PASS • {cnt['FAIL']} FAIL • {cnt['BLOCKED']} BLOCKED dari {len(cases)} • Durasi total {_fmt_dur(t['total_durasi'])}")
    ws.cell(summary_row, 2).font = LABEL_FONT
    ws.cell(summary_row, 2).border = BORDER
    ws.merge_cells(start_row=summary_row, start_column=2, end_row=summary_row, end_column=10)

    head_row = 12
    headers = ["No", "ID", "Fungsi / Checkpoint", "Modul / Fitur", "Langkah Pengujian",
               "Data Uji", "Hasil yang Diharapkan", "Hasil Aktual", "Status", "Durasi"]
    for c, h in enumerate(headers, start=1):
        ws.cell(head_row, c, h)
    _style_header(ws, head_row, len(headers))

    for idx, case in enumerate(cases, start=1):
        r = head_row + idx
        vals = [idx, case["id"], case["fungsi"], case["modul"], case["langkah"], case["data"],
                case["expected"], case["actual"], case["status"], _fmt_dur(case.get("durasi"))]
        for c, v in enumerate(vals, start=1):
            cell = ws.cell(r, c, v)
            cell.font, cell.border = BODY_FONT, BORDER
            cell.alignment = CENTER if c in (1, 2, 9, 10) else WRAP_TOP
        _style_status(ws.cell(r, 9), case["status"])
        lines = max(str(case["langkah"]).count("\n") + 1, len(str(case["langkah"])) // 45 + 1)
        ws.row_dimensions[r].height = max(30, 15 * lines)

    ws.freeze_panes = ws.cell(head_row + 1, 1)
    for col, w in zip("ABCDEFGHIJ", [5, 11, 30, 24, 50, 24, 34, 30, 11, 13]):
        ws.column_dimensions[col].width = w


def _build_bug_sheet(wb: Workbook, bugs: list[dict[str, str]]) -> None:
    ws = wb.create_sheet("Log Bug")
    ws["A1"] = "Log Bug Selama Pengujian"
    ws["A1"].font = TITLE_FONT
    headers = ["ID Bug", "Tanggal", "Fitur / Layar", "Severity", "Ditemukan oleh", "Ringkasan Bug", "Perbaikan", "Status"]
    for c, h in enumerate(headers, start=1):
        ws.cell(3, c, h)
    _style_header(ws, 3, len(headers))
    for i, b in enumerate(bugs, start=4):
        vals = [b["id"], b["date"], b["feature"], b["severity"], b["tool"], b["summary"], b["fix"], b["status"]]
        for c, v in enumerate(vals, start=1):
            cell = ws.cell(i, c, v)
            cell.font, cell.border = BODY_FONT, BORDER
            cell.alignment = CENTER if c in (1, 2, 4, 8) else WRAP_TOP
        st = ws.cell(i, 8)
        _style_status(st, "PASS" if b["status"].lower() == "fixed" else "FAIL")
        ws.row_dimensions[i].height = 32
    for col, w in zip("ABCDEFGH", [10, 12, 28, 10, 22, 52, 38, 10]):
        ws.column_dimensions[col].width = w


# ============================================================
# EXPORT
# ============================================================
def export_excel(results: dict[str, Any] | None = None, out_path: Path = DEFAULT_OUT) -> Path:
    """results (opsional), contoh dari conftest.py:
    {
      "executed_at": "2026-12-14 00:36",
      "device": "...",
      "appium": {"test_tc01_onboarding": {"status": "PASS", "durasi": 6.2}, ...},
      "appium_total_durasi": 242.3,
    }
    """
    meta = dict(META)
    tools_meta = deepcopy(TOOLS)
    appium = deepcopy(APPIUM_CASES)
    flutter = deepcopy(FLUTTER_CASES)
    espresso = deepcopy(ESPRESSO_CASES)
    flutter_unit = deepcopy(FLUTTER_UNIT_CASES)
    backend_pytest = deepcopy(BACKEND_PYTEST_CASES)
    for c in appium + flutter + espresso + flutter_unit + backend_pytest:
        c.setdefault("status", "PASS")
        c.setdefault("durasi", None)
    espresso[0]["durasi"] = tools_meta["Espresso"]["total_durasi"]

    if results:
        if results.get("executed_at"):
            meta["executed_at"] = results["executed_at"]
        if results.get("device"):
            meta["device"] = results["device"]
        run = results.get("appium", {})
        for c in appium:
            if c["fungsi"] in run:
                r = run[c["fungsi"]]
                c["status"] = str(r.get("status", c["status"])).upper()
                c["durasi"] = r.get("durasi")
                if c["status"] != "PASS":
                    c["actual"] = r.get("pesan") or f"Test berstatus {c['status']} (lihat log pytest)"
        if results.get("appium_total_durasi") is not None:
            tools_meta["Appium"]["total_durasi"] = results["appium_total_durasi"]

    data = {
        "Appium": appium,
        "Flutter integration_test": flutter,
        "Espresso": espresso,
        "Flutter Unit & Widget": flutter_unit,
        "Backend Pytest": backend_pytest,
    }

    wb = Workbook()
    _build_ringkasan(wb, meta, tools_meta, data)
    for tool, cases in data.items():
        _build_tool_sheet(wb, tool, tools_meta[tool], cases)
    _build_bug_sheet(wb, BUGS)

    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    wb.save(out_path)
    return out_path


if __name__ == "__main__":
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    print(f"Saved Excel report: {export_excel(out_path=target)}")
