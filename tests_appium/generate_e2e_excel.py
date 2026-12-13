"""Generator mandiri laporan QC pengujian E2E Mobile TiramSehat format 6-sheet ISO/IEC/IEEE 29119-3 & ISTQB.

Dapat dijalankan di laptop mana pun tanpa bergantung pada file template eksternal:
    python tests_appium/generate_e2e_excel.py
    python tests_appium/generate_e2e_excel.py [output_path.xlsx]
    python tests_appium/generate_e2e_excel.py --results results.json [output_path.xlsx]
"""
from __future__ import annotations

import json
import sys
from datetime import datetime
from pathlib import Path
from typing import Any

from openpyxl import Workbook
from openpyxl.formatting.rule import CellIsRule, FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT_DIR / "docs" / "TEST_SCENARIO_CASE_TIRAMSEHAT_SIKLUS2.xlsx"

# ============================================================
# PALET & GAYA TEMPLATE ISO/IEC/IEEE 29119-3 & ISTQB
# ============================================================
FONT_NAME = "Calibri"
TITLE_FONT = Font(name=FONT_NAME, size=14, bold=True, color="1F3864")
SUBTITLE_FONT = Font(name=FONT_NAME, size=10, italic=True, color="595959")
SECTION_FONT = Font(name=FONT_NAME, size=11, bold=True, color="1F3864")
HEADER_FONT = Font(name=FONT_NAME, size=10, bold=True, color="FFFFFF")
BODY_FONT = Font(name=FONT_NAME, size=10, color="1F1F1F")
BOLD_FONT = Font(name=FONT_NAME, size=10, bold=True, color="1F1F1F")

NAVY_FILL = PatternFill("solid", fgColor="1F3864")
GREY_HEADER_FILL = PatternFill("solid", fgColor="7F7F7F")
YELLOW_FILL = PatternFill("solid", fgColor="FFF9E5")
GREY_FORMULA_FILL = PatternFill("solid", fgColor="EEF2F7")
SECTION_FILL = PatternFill("solid", fgColor="D9E1F2")
WHITE_FILL = PatternFill("solid", fgColor="FFFFFF")

PASS_FILL = PatternFill("solid", fgColor="E2EFDA")
PASS_FONT = Font(name=FONT_NAME, size=10, bold=True, color="375623")
FAIL_FILL = PatternFill("solid", fgColor="FCE4D6")
FAIL_FONT = Font(name=FONT_NAME, size=10, bold=True, color="C00000")
BLOCKED_FILL = PatternFill("solid", fgColor="FFF2CC")
BLOCKED_FONT = Font(name=FONT_NAME, size=10, bold=True, color="BF8F00")
INPROG_FILL = PatternFill("solid", fgColor="D9E1F2")
INPROG_FONT = Font(name=FONT_NAME, size=10, bold=True, color="1F4E78")
WARN_RED_FILL = PatternFill("solid", fgColor="F8CBAD")

THIN_SIDE = Side(style="thin", color="BFBFBF")
THIN_BORDER = Border(left=THIN_SIDE, right=THIN_SIDE, top=THIN_SIDE, bottom=THIN_SIDE)

ALIGN_HEADER = Alignment(horizontal="center", vertical="center", wrap_text=True)
ALIGN_LEFT = Alignment(horizontal="left", vertical="top", wrap_text=True)
ALIGN_CENTER = Alignment(horizontal="center", vertical="top", wrap_text=True)
ALIGN_CENTER_MID = Alignment(horizontal="center", vertical="center", wrap_text=True)
ALIGN_LEFT_MID = Alignment(horizontal="left", vertical="center", wrap_text=True)

# ============================================================
# DATA DEFAULT SIKLUS 2 (3 TOOLS E2E MOBILE)
# ============================================================
DEFAULT_INFO_PROYEK = [
    ("Nama Sistem / Aplikasi", "TiramSehat: Aplikasi Mobile Berbasis Machine Learning untuk Deteksi Dini Kontaminasi Baglog Jamur Tiram (Studi Kasus: BUMDes Margomulyo)"),
    ("Versi / Build yang Diuji", "v1.0.0-final (Release Candidate / Milestone Final — Commit 2472c88)"),
    ("Siklus Pengujian", "Siklus 2 (Final E2E Mobile — Appium, Flutter integration_test & Espresso)"),
    ("Lingkungan Uji (Environment)", "Flutter 3.x (Dart >= 3.13.1), Android Physical Device Samsung SM-A245F (RR8W5061CBZ, Android 16 / API 36), FastAPI + Neon PostgreSQL, Espresso, Appium UiAutomator2, Flutter integration_test"),
    ("Referensi Dokumen Kebutuhan", "Repositori Tiram-Sehat-APP (branch dev/main), Spesifikasi Fitur Transaksi Multi-Buyer & Multi-Role, Laporan Akhir PBL"),
    ("Periode Pengujian", "08/12/2026 – 14/12/2026"),
    ("Test Lead / QA Lead", "Ilham Dharma Atmaja - QA Planner"),
    ("Tim Penguji", "Tim Sam Logos"),
    ("Kriteria Masuk (Entry Criteria)", "APK debug final (entrypoint lib/main.dart) terpasang di perangkat fisik Samsung SM-A245F; Backend FastAPI & adb reverse tcp:8000 aktif; Appium Server v3.9.1 aktif."),
    ("Kriteria Keluar (Exit Criteria)", "100% Test Scenario & Test Case E2E Mobile pada 3 tools (Appium, Flutter integration_test, Espresso) lulus (Pass Rate = 100%, 0 Fail, 0 Blocked)."),
    ("Disusun oleh", "Achmad Nabil Afgareza, Amin Aziz Sudjud, Aryan Zuda Firdaus, Fazel Priyono, Ilham Dharma Atmaja"),
    ("Disetujui oleh", "Dika Rizky Yunianto, S.Kom., M.Kom."),
]

MASTER_DATA = {
    "Status Eksekusi": ["Pass", "Fail", "Blocked", "Not Run"],
    "Prioritas": ["Tinggi", "Sedang", "Rendah"],
    "Severity": ["Critical", "Major", "Minor", "Trivial"],
    "Tipe Pengujian": ["Fungsional", "UI/UX", "Integrasi", "Regresi", "Keamanan", "Performa", "Usability", "Kompatibilitas", "UAT"],
    "Tipe Kasus": ["Positif", "Negatif"],
    "Teknik Desain": ["Equivalence Partitioning", "Boundary Value Analysis", "Decision Table", "State Transition", "Use Case", "Error Guessing", "Exploratory"],
    "Daftar Modul": [
        "Autentikasi & Onboarding",
        "Beranda & Kelola Kumbung",
        "Pemindaian Jamur (Scan Kamera)",
        "Transaksi (Panen & Penjualan)",
        "Riwayat & Inspeksi Manual",
        "Evaluasi & Laporan Produksi",
        "Navigasi, Profil & Native Startup",
    ],
    "Tool Pengujian": [
        "Appium",
        "Flutter integration_test",
        "Espresso",
    ],
}

DEFAULT_SCENARIOS = [
    ("TS-001", "Autentikasi & Onboarding", "REQ-AUTH-01",
     "Alur Onboarding dan navigasi menuju halaman Login",
     "Pengguna baru membuka aplikasi TiramSehat dan melewati layar Onboarding ('Lewati') hingga halaman Login tampil.",
     "UI/UX", "Sedang", "Layar Onboarding tampil proporsional dan tombol Lewati langsung mengarahkan ke halaman Login."),
    ("TS-002", "Autentikasi & Onboarding", "REQ-AUTH-02",
     "Autentikasi masuk Pengelola & Petani serta validasi login gagal",
     "Pengelola masuk dengan akun valid (081100001111 / 123456), Petani masuk dengan akun valid (081234567899 / 123456), serta sistem menolak PIN salah.",
     "Fungsional", "Tinggi", "Autentikasi multi-role berjalan lancar dengan validasi penolakan PIN salah serta input IME yang stabil."),
    ("TS-003", "Beranda & Kelola Kumbung", "REQ-HOME-01",
     "Tampilan Beranda & manajemen kumbung (Kelola dan Pilih Kumbung)",
     "Beranda menampilkan header Pengelola Utama & Estimasi Pendapatan Panen; Pengelola membuka switcher Kumbung, menambah kumbung baru, dan membuka dialog Edit Kumbung.",
     "Fungsional", "Tinggi", "Switcher dropdown kumbung, tambah kumbung baru, dan dialog edit berfungsi penuh dan sinkron ke database."),
    ("TS-004", "Pemindaian Jamur (Scan Kamera)", "REQ-SCAN-01",
     "Antarmuka kamera Scan, izin kamera, panduan jarak, Makro & Galeri",
     "Halaman Scan membuka pratinjau kamera dengan indikator Jarak Optimal, tombol Makro, tombol Galeri, lalu kembali ke layar utama tanpa keluar aplikasi.",
     "Fungsional", "Tinggi", "Pratinjau kamera, indikator jarak 15–30 cm, kontrol Makro/Galeri, serta navigasi kembali berjalan stabil."),
    ("TS-005", "Transaksi (Panen & Penjualan)", "REQ-TRX-01",
     "Alur pencatatan Transaksi (Catat Panen, Penjualan & Riwayat Kas)",
     "Pengelola mencatat hasil panen (12,5 Kg), mencatat penjualan (10 Kg), lalu memverifikasi ringkasan TOTAL PANEN serta Catatan Riwayat Petik & Kas tanpa overflow 360px.",
     "Fungsional", "Tinggi", "Alur lengkap Catat Panen -> Penjualan -> Riwayat & Kas tersinkronisasi dan bebas overflow pada layar 360px."),
    ("TS-006", "Transaksi (Panen & Penjualan)", "REQ-TRX-02",
     "Pembatasan Mode Lihat Saja pada Transaksi & Laporan bagi Petani",
     "Akun Petani (081234567899) hanya melihat banner Mode Lihat Saja pada tab Transaksi dan Laporan tanpa akses input/ubah/hapus.",
     "Keamanan", "Tinggi", "Hak akses Petani terkunci pada Mode Lihat Saja di tab Transaksi maupun Laporan."),
    ("TS-007", "Riwayat & Inspeksi Manual", "REQ-HIST-01",
     "Tampilan Riwayat Deteksi Baglog & formulir Inspeksi Manual Baglog",
     "Pengguna membuka tab Riwayat Deteksi Baglog dan mengakses halaman formulir Inspeksi Manual Baglog hingga tombol Simpan Inspeksi Manual tampil.",
     "Fungsional", "Tinggi", "Daftar Riwayat Deteksi Baglog dan formulir Inspeksi Manual dapat diakses penuh tanpa kendala."),
    ("TS-008", "Evaluasi & Laporan Produksi", "REQ-REP-01",
     "Filter periode Evaluasi & Laporan serta modal Ekspor Laporan Resmi (PDF)",
     "Pengelola berpindah tab periode (Minggu Ini, Bulan Ini, Tahun Ini) dan membuka modal Ekspor Laporan Resmi (PDF).",
     "Fungsional", "Tinggi", "Perpindahan periode Mingguan/Bulanan/Tahunan dan modal ekspor PDF resmi berjalan normal."),
    ("TS-009", "Navigasi, Profil & Native Startup", "REQ-NAV-01",
     "Profil, Kelola Akun Petani, Logout, Navigasi 5 Tab & Native Launch",
     "Pengelola mengelola akun Petani dan Logout; navigasi 5 tab berjalan tanpa RenderFlex overflow; MainActivity meluncur stabil di Android.",
     "Kompatibilitas", "Tinggi", "Manajemen akun Petani, Logout, navigasi 5 tab, dan peluncuran native Android lulus 100% tanpa crash/ANR."),
]
DEFAULT_SCENARIOS = [
    ("TS-001", "Autentikasi & Onboarding", "REQ-AUTH-01",
     "Alur Onboarding dan navigasi menuju halaman Login",
     "Pengguna baru membuka aplikasi TiramSehat dan melewati layar Onboarding ('Lewati') hingga halaman Login tampil.",
     "UI/UX", "Sedang", "Layar Onboarding tampil proporsional dan tombol Lewati langsung mengarahkan ke halaman Login."),
    ("TS-002", "Autentikasi & Onboarding", "REQ-AUTH-02",
     "Autentikasi masuk Pengelola & Petani serta validasi login gagal",
     "Pengelola masuk dengan akun valid (081100001111 / 123456), Petani masuk dengan akun valid (081234567899 / 123456), serta sistem menolak PIN salah.",
     "Fungsional", "Tinggi", "Autentikasi multi-role berjalan lancar dengan validasi penolakan PIN salah serta input IME yang stabil."),
    ("TS-003", "Beranda & Kelola Kumbung", "REQ-HOME-01",
     "Tampilan Beranda & manajemen kumbung (Kelola dan Pilih Kumbung)",
     "Beranda menampilkan header Pengelola Utama & Estimasi Pendapatan Panen; Pengelola membuka switcher Kumbung, menambah kumbung baru, dan membuka dialog Edit Kumbung.",
     "Fungsional", "Tinggi", "Switcher dropdown kumbung, tambah kumbung baru, dan dialog edit berfungsi penuh dan sinkron ke database."),
    ("TS-004", "Pemindaian Jamur (Scan Kamera)", "REQ-SCAN-01",
     "Antarmuka kamera Scan, izin kamera, panduan jarak, Makro & Galeri",
     "Halaman Scan membuka pratinjau kamera dengan indikator Jarak Optimal, tombol Makro, tombol Galeri, lalu kembali ke layar utama tanpa keluar aplikasi.",
     "Fungsional", "Tinggi", "Pratinjau kamera, indikator jarak 15–30 cm, kontrol Makro/Galeri, serta navigasi kembali berjalan stabil."),
    ("TS-005", "Transaksi (Panen & Penjualan)", "REQ-TRX-01",
     "Alur pencatatan Transaksi (Catat Panen, Penjualan & Riwayat Kas)",
     "Pengelola mencatat hasil panen (12,5 Kg), mencatat penjualan (10 Kg), lalu memverifikasi ringkasan TOTAL PANEN serta Catatan Riwayat Petik & Kas tanpa overflow 360px.",
     "Fungsional", "Tinggi", "Alur lengkap Catat Panen -> Penjualan -> Riwayat & Kas tersinkronisasi dan bebas overflow pada layar 360px."),
    ("TS-006", "Transaksi (Panen & Penjualan)", "REQ-TRX-02",
     "Pembatasan Mode Lihat Saja pada Transaksi & Laporan bagi Petani",
     "Akun Petani (081234567899) hanya melihat banner Mode Lihat Saja pada tab Transaksi dan Laporan tanpa akses input/ubah/hapus.",
     "Keamanan", "Tinggi", "Hak akses Petani terkunci pada Mode Lihat Saja di tab Transaksi maupun Laporan."),
    ("TS-007", "Riwayat & Inspeksi Manual", "REQ-HIST-01",
     "Tampilan Riwayat Deteksi Baglog & formulir Inspeksi Manual Baglog",
     "Pengguna membuka tab Riwayat Deteksi Baglog dan mengakses halaman formulir Inspeksi Manual Baglog hingga tombol Simpan Inspeksi Manual tampil.",
     "Fungsional", "Tinggi", "Daftar Riwayat Deteksi Baglog dan formulir Inspeksi Manual dapat diakses penuh tanpa kendala."),
    ("TS-008", "Evaluasi & Laporan Produksi", "REQ-REP-01",
     "Filter periode Evaluasi & Laporan serta modal Ekspor Laporan Resmi (PDF)",
     "Pengelola berpindah tab periode (Minggu Ini, Bulan Ini, Tahun Ini) dan membuka modal Ekspor Laporan Resmi (PDF).",
     "Fungsional", "Tinggi", "Perpindahan periode Mingguan/Bulanan/Tahunan dan modal ekspor PDF resmi berjalan normal."),
    ("TS-009", "Navigasi, Profil & Native Startup", "REQ-NAV-01",
     "Profil, Kelola Akun Petani, Logout, Navigasi 5 Tab & Native Launch",
     "Pengelola mengelola akun Petani dan Logout; navigasi 5 tab berjalan tanpa RenderFlex overflow; MainActivity meluncur stabil di Android.",
     "Kompatibilitas", "Tinggi", "Manajemen akun Petani, Logout, navigasi 5 tab, dan peluncuran native Android lulus 100% tanpa crash/ANR."),
]


def _default_test_cases(exec_date: str = "14/12/2026", build: str = "v1.0.0-final") -> list[dict[str, Any]]:
    date_other = "13/12/2026"
    rows = [
        ("TC-001", "TS-001", "Melewati halaman Onboarding menuju halaman Login", "Positif", "Use Case", "Sedang",
         "Aplikasi TiramSehat dibuka dalam kondisi sesi baru di perangkat fisik",
         "1. Luncurkan aplikasi TiramSehat\n2. Pastikan teks 'TiramSehat' tampil\n3. Ketuk tombol 'Lewati'",
         "Aksi: Tap 'Lewati'",
         "Aplikasi berpindah ke halaman Login dengan judul 'Selamat Datang,'",
         "Onboarding tampil normal dan tombol 'Lewati' langsung membuka halaman Login",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc01_onboarding"),
        ("TC-002", "TS-002", "Login Pengelola menggunakan Nomor HP dan PIN valid", "Positif", "Equivalence Partitioning", "Tinggi",
         "Pengguna berada di halaman Login; backend FastAPI aktif",
         "1. Pilih peran 'Pengelola'\n2. Isi Nomor HP 081100001111 dan pindah ke kolom PIN via IME next\n3. Isi PIN 123456 dan submit via IME done",
         "HP: 081100001111, PIN: 123456 (Role: Pengelola)",
         "Autentikasi berhasil dan aplikasi masuk ke halaman Beranda",
         "Login Pengelola berhasil mulus tanpa kendala keyboard Samsung",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc02_login_pengelola"),
        ("TC-003", "TS-003", "Verifikasi tampilan Beranda Pengelola & kartu Estimasi Pendapatan Panen", "Positif", "Use Case", "Tinggi",
         "Pengelola telah masuk dan berada di tab Beranda",
         "1. Amati header 'Selamat Datang, Pengelola Utama'\n2. Verifikasi kartu 'Estimasi Pendapatan Panen' tampil",
         "Role: Pengelola, Kumbung aktif: Kumbung Blok A",
         "Header sambutan dan kartu Estimasi Pendapatan Panen tampil lengkap",
         "Beranda Pengelola dan kartu estimasi tampil sesuai data kumbung aktif",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc03_beranda_dan_kelola_kumbung"),
        ("TC-004", "TS-003", "Membuka Kelola dan Pilih Kumbung, Tambah Kumbung Baru & buka Edit Kumbung", "Positif", "State Transition", "Tinggi",
         "Pengelola berada di Beranda dengan ikon dropdown kumbung di AppHeader",
         "1. Ketuk pill kumbung di pojok kanan atas\n2. Ketuk 'Tambah Kumbung Baru', isi Nama & Kode Kumbung unik lalu 'Simpan'\n3. Buka kembali sheet kumbung dan ketuk 'Edit Kumbung' lalu 'Batal'",
         "Nama: Kumbung Uji Uxxxx, Kode: Uxxxx",
         "Kumbung baru tersimpan ke database, dialog menutup otomatis, dan dialog Edit Kumbung dapat dibuka",
         "Tambah Kumbung Baru berhasil tersimpan dan dialog Edit Kumbung tampil normal",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc03_beranda_dan_kelola_kumbung"),
        ("TC-005", "TS-004", "Membuka halaman Scan Kamera, verifikasi Jarak Optimal, Makro & Galeri", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama aplikasi",
         "1. Ketuk tombol 'Scan' di tengah BottomNav\n2. Tangani dialog izin kamera jika muncul\n3. Verifikasi indikator 'Jarak Optimal', tombol 'Makro', dan 'Galeri'\n4. Ketuk panah kembali di kiri atas",
         "Aksi: Tap Scan -> cek kontrol -> Tap kembali",
         "Pratinjau kamera dan seluruh kontrol (Jarak Optimal, Makro, Galeri) tampil lalu kembali ke AppShell",
         "Halaman Scan Kamera dan kontrolnya tampil lengkap serta kembali ke AppShell tanpa keluar aplikasi",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc06b_scan_kamera"),
        ("TC-006", "TS-005", "Mencatat hasil panen (12,5 Kg) pada tab Transaksi -> Catat Panen", "Positif", "Use Case", "Tinggi",
         "Pengelola membuka tab Transaksi -> subtab Catat Panen",
         "1. Ketuk tab 'Transaksi'\n2. Isi berat jamur segar '12.5' Kg\n3. Ketuk tombol 'Simpan Hasil Panen'",
         "Berat panen: 12.5 Kg",
         "Hasil panen tersimpan, stok siap jual bertambah, dan otomatis berpindah ke tab Penjualan",
         "Catat Panen 12,5 Kg berhasil tersimpan dan berpindah ke subtab Penjualan",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-007", "TS-005", "Mencatat penjualan (10 Kg) pada tab Transaksi -> Penjualan", "Positif", "Use Case", "Tinggi",
         "Stok panen tersedia >= 10 Kg; Pengelola berada di subtab Penjualan",
         "1. Isi berat jual '10' Kg pada form Penjualan\n2. Gulir dan ketuk tombol 'Catat Penjualan'",
         "Berat penjualan: 10 Kg",
         "Transaksi penjualan tersimpan dan stok siap jual berkurang sesuai berat terjual",
         "Penjualan 10 Kg berhasil dicatat ke backend",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-008", "TS-005", "Verifikasi ringkasan TOTAL PANEN dan Catatan Riwayat Petik & Kas", "Positif", "Use Case", "Tinggi",
         "Transaksi panen & penjualan baru saja tercatat",
         "1. Ketuk subtab 'Riwayat & Kas'\n2. Verifikasi kartu 'TOTAL PANEN' tampil\n3. Gulir ke bawah untuk memverifikasi daftar 'Catatan Riwayat Petik & Kas'",
         "Subtab: Riwayat & Kas",
         "Ringkasan TOTAL PANEN dan daftar Catatan Riwayat Petik & Kas tampil sesuai transaksi terbaru",
         "Kartu TOTAL PANEN dan daftar Catatan Riwayat Petik & Kas tampil lengkap",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-009", "TS-008", "Navigasi filter periode Evaluasi & Laporan (Minggu Ini, Bulan Ini, Tahun Ini)", "Positif", "Equivalence Partitioning", "Tinggi",
         "Pengelola berada di tab Laporan",
         "1. Ketuk tab 'Laporan' dan pastikan 'Evaluasi & Laporan' tampil\n2. Ketuk 'Bulan Ini', lalu 'Tahun Ini', lalu kembali ke 'Minggu Ini'",
         "Periode: Bulan Ini -> Tahun Ini -> Minggu Ini",
         "Ketiga segmen periode dapat dipilih tanpa error dan memperbarui data laporan",
         "Perpindahan ketiga filter periode berjalan mulus",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc05_laporan"),
        ("TC-010", "TS-008", "Membuka modal Ekspor Laporan Resmi (PDF) pada halaman Laporan", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di tab Laporan",
         "1. Gulir ke bawah hingga tombol 'Unduh Rekap Laporan Resmi (PDF)'\n2. Ketuk tombol tersebut\n3. Verifikasi modal 'Ekspor Laporan Resmi (PDF)' tampil lalu ketuk 'Batal'",
         "Aksi: Tap 'Unduh Rekap Laporan Resmi (PDF)'",
         "Modal Ekspor Laporan Resmi (PDF) terbuka dengan jelas dan dapat ditutup kembali",
         "Modal Ekspor Laporan Resmi (PDF) tampil sesuai ekspektasi",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc05_laporan"),
        ("TC-011", "TS-007", "Membuka Riwayat Deteksi Baglog & formulir Inspeksi Manual Baglog", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama",
         "1. Ketuk tab 'Riwayat' dan verifikasi judul 'Riwayat Deteksi Baglog'\n2. Gulir dan ketuk 'Inspeksi Manual Baglog'\n3. Verifikasi tombol 'Simpan Inspeksi Manual' tampil lalu kembali",
         "Aksi: Tab Riwayat -> Inspeksi Manual Baglog",
         "Halaman Riwayat Deteksi Baglog dan formulir Inspeksi Manual Baglog terbuka normal",
         "Riwayat Deteksi Baglog dan formulir Inspeksi Manual tampil lengkap tanpa error",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc06_riwayat_dan_inspeksi_manual"),
        ("TC-012", "TS-009", "Profil, tambah akun Petani di Kelola Akun Petani & Logout Pengelola", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama",
         "1. Ketuk ikon 'Profil' dan pastikan 'Ganti Password / PIN' tampil\n2. Buka 'Kelola Akun Petani' -> 'Tambah Petani', isi nama, HP unik, PIN -> 'Simpan'\n3. Kembali ke Profil -> 'Keluar (Logout)' -> konfirmasi 'Keluar'",
         "Nama: Petani Uji E2E, HP: 081999xxxx, PIN: 123456",
         "Akun Petani baru muncul di daftar dan proses Logout mengembalikan pengguna ke halaman Login",
         "Penambahan akun Petani berhasil dan Logout mengarahkan kembali ke halaman Login",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc07_profil_dan_kelola_petani"),
        ("TC-013", "TS-006", "Login Petani & verifikasi Mode Lihat Saja di Transaksi & Laporan lalu Logout", "Positif", "Decision Table", "Tinggi",
         "Pengguna berada di halaman Login setelah Pengelola Logout",
         "1. Pilih peran 'Petani', masuk dengan HP 081234567899 & PIN 123456\n2. Buka tab 'Transaksi' dan verifikasi banner 'Mode Lihat Saja'\n3. Buka tab 'Laporan' dan verifikasi 'Mode Lihat Saja'\n4. Buka Profil dan Logout",
         "HP: 081234567899, PIN: 123456 (Role: Petani / Azenk)",
         "Petani berhasil masuk, melihat Mode Lihat Saja di Transaksi & Laporan, dan berhasil Logout",
         "Login Petani, verifikasi Mode Lihat Saja di Transaksi & Laporan, serta Logout lulus penuh",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc08_role_petani_hanya_lihat"),
        ("TC-014", "TS-002", "Alur Onboarding, uji login negatif (PIN salah) & login positif Pengelola", "Negatif", "Boundary Value Analysis", "Tinggi",
         "Flutter integration_test dijalankan pada perangkat fisik SM-A245F",
         "1. Lewati Onboarding menuju Login\n2. Uji login dengan PIN salah dan pastikan ditolak\n3. Login dengan akun Pengelola valid hingga Beranda tampil",
         "PIN salah -> PIN valid Pengelola",
         "Sistem menolak PIN salah dan hanya mengizinkan masuk dengan kredensial valid",
         "Validasi login negatif dan login positif lulus pada integration_test",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Onboarding & Login)"),
        ("TC-015", "TS-005", "E2E Transaksi (Catat Panen -> Penjualan -> Riwayat & Kas) bebas overflow 360px", "Positif", "UI/UX", "Tinggi",
         "Pengelola aktif pada layar sempit 360px di Flutter integration_test",
         "1. Catat Panen 12,5 Kg -> Penjualan 10 Kg -> buka Riwayat & Kas\n2. Pantau log Flutter framework untuk RenderFlex overflow atau exception",
         "Lebar layar: 360px (SM-A245F)",
         "Seluruh kartu Stok Panen, TOTAL PANEN, TOTAL PENJUALAN & Riwayat & Kas ter-render dengan 0 RenderFlex overflow",
         "Lulus 100% dengan 0 RenderFlex overflow pasca perbaikan harvest_screen.dart",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Transaksi & cek overflow 360px)"),
        ("TC-016", "TS-009", "Navigasi end-to-end 5 tab (Beranda, Transaksi, Laporan, Riwayat, Profil Logout) & teardown bersih", "Positif", "Use Case", "Tinggi",
         "Pengelola login pada sesi Flutter integration_test",
         "1. Navigasi penuh Beranda -> Transaksi -> Laporan -> Riwayat -> Profil Logout\n2. Verifikasi SemanticsHandle dibersihkan saat teardown tanpa exception",
         "Full user journey 5 tab (44 detik)",
         "Seluruh perpindahan layar selesai tanpa crash dan teardown SemanticsHandle bersih",
         "Alur lengkap 5 tab dan teardown SemanticsHandle lulus penuh dalam 44 detik",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Full 5-tab journey & teardown)"),
        ("TC-017", "TS-009", "Smoke test native Android launch MainActivity & kestabilan FlutterView", "Positif", "Kompatibilitas", "Tinggi",
         "APK debug terpasang pada perangkat fisik Samsung SM-A245F (Android 16 / API 36)",
         "1. Jalankan gradlew connectedDebugAndroidTest\n2. Verifikasi MainActivity meluncur dan root FlutterView tampil aktif tanpa crash/ANR",
         "Perangkat: SM-A245F (RR8W5061CBZ, API 36)",
         "MainActivity dan FlutterView meluncur stabil dengan status pengujian PASS",
         "NativeEspressoSmokeTest lulus 1/1 tanpa crash atau ANR",
         "Pass", None, None, date_other, build, "Espresso", "androidTest/NativeEspressoSmokeTest.java"),
    ]
    keys = [
        "id", "ts_id", "title", "case_type", "technique", "priority", "precond",
        "steps", "test_data", "expected", "actual", "status", "severity",
        "defect_id", "exec_date", "build", "tool", "evidence",
    ]
    return [dict(zip(keys, r)) for r in rows]
def _default_test_cases(exec_date: str = "14/12/2026", build: str = "v1.0.0-final") -> list[dict[str, Any]]:
    date_other = "13/12/2026"
    rows = [
        ("TC-001", "TS-001", "Melewati halaman Onboarding menuju halaman Login", "Positif", "Use Case", "Sedang",
         "Aplikasi TiramSehat dibuka dalam kondisi sesi baru di perangkat fisik",
         "1. Luncurkan aplikasi TiramSehat\n2. Pastikan teks 'TiramSehat' tampil\n3. Ketuk tombol 'Lewati'",
         "Aksi: Tap 'Lewati'",
         "Aplikasi berpindah ke halaman Login dengan judul 'Selamat Datang,'",
         "Onboarding tampil normal dan tombol 'Lewati' langsung membuka halaman Login",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc01_onboarding"),
        ("TC-002", "TS-002", "Login Pengelola menggunakan Nomor HP dan PIN valid", "Positif", "Equivalence Partitioning", "Tinggi",
         "Pengguna berada di halaman Login; backend FastAPI aktif",
         "1. Pilih peran 'Pengelola'\n2. Isi Nomor HP 081100001111 dan pindah ke kolom PIN via IME next\n3. Isi PIN 123456 dan submit via IME done",
         "HP: 081100001111, PIN: 123456 (Role: Pengelola)",
         "Autentikasi berhasil dan aplikasi masuk ke halaman Beranda",
         "Login Pengelola berhasil mulus tanpa kendala keyboard Samsung",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc02_login_pengelola"),
        ("TC-003", "TS-003", "Verifikasi tampilan Beranda Pengelola & kartu Estimasi Pendapatan Panen", "Positif", "Use Case", "Tinggi",
         "Pengelola telah masuk dan berada di tab Beranda",
         "1. Amati header 'Selamat Datang, Pengelola Utama'\n2. Verifikasi kartu 'Estimasi Pendapatan Panen' tampil",
         "Role: Pengelola, Kumbung aktif: Kumbung Blok A",
         "Header sambutan dan kartu Estimasi Pendapatan Panen tampil lengkap",
         "Beranda Pengelola dan kartu estimasi tampil sesuai data kumbung aktif",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc03_beranda_dan_kelola_kumbung"),
        ("TC-004", "TS-003", "Membuka Kelola dan Pilih Kumbung, Tambah Kumbung Baru & buka Edit Kumbung", "Positif", "State Transition", "Tinggi",
         "Pengelola berada di Beranda dengan ikon dropdown kumbung di AppHeader",
         "1. Ketuk pill kumbung di pojok kanan atas\n2. Ketuk 'Tambah Kumbung Baru', isi Nama & Kode Kumbung unik lalu 'Simpan'\n3. Buka kembali sheet kumbung dan ketuk 'Edit Kumbung' lalu 'Batal'",
         "Nama: Kumbung Uji Uxxxx, Kode: Uxxxx",
         "Kumbung baru tersimpan ke database, dialog menutup otomatis, dan dialog Edit Kumbung dapat dibuka",
         "Tambah Kumbung Baru berhasil tersimpan dan dialog Edit Kumbung tampil normal",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc03_beranda_dan_kelola_kumbung"),
        ("TC-005", "TS-004", "Membuka halaman Scan Kamera, verifikasi Jarak Optimal, Makro & Galeri", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama aplikasi",
         "1. Ketuk tombol 'Scan' di tengah BottomNav\n2. Tangani dialog izin kamera jika muncul\n3. Verifikasi indikator 'Jarak Optimal', tombol 'Makro', dan 'Galeri'\n4. Ketuk panah kembali di kiri atas",
         "Aksi: Tap Scan -> cek kontrol -> Tap kembali",
         "Pratinjau kamera dan seluruh kontrol (Jarak Optimal, Makro, Galeri) tampil lalu kembali ke AppShell",
         "Halaman Scan Kamera dan kontrolnya tampil lengkap serta kembali ke AppShell tanpa keluar aplikasi",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc06b_scan_kamera"),
        ("TC-006", "TS-005", "Mencatat hasil panen (12,5 Kg) pada tab Transaksi -> Catat Panen", "Positif", "Use Case", "Tinggi",
         "Pengelola membuka tab Transaksi -> subtab Catat Panen",
         "1. Ketuk tab 'Transaksi'\n2. Isi berat jamur segar '12.5' Kg\n3. Ketuk tombol 'Simpan Hasil Panen'",
         "Berat panen: 12.5 Kg",
         "Hasil panen tersimpan, stok siap jual bertambah, dan otomatis berpindah ke tab Penjualan",
         "Catat Panen 12,5 Kg berhasil tersimpan dan berpindah ke subtab Penjualan",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-007", "TS-005", "Mencatat penjualan (10 Kg) pada tab Transaksi -> Penjualan", "Positif", "Use Case", "Tinggi",
         "Stok panen tersedia >= 10 Kg; Pengelola berada di subtab Penjualan",
         "1. Isi berat jual '10' Kg pada form Penjualan\n2. Gulir dan ketuk tombol 'Catat Penjualan'",
         "Berat penjualan: 10 Kg",
         "Transaksi penjualan tersimpan dan stok siap jual berkurang sesuai berat terjual",
         "Penjualan 10 Kg berhasil dicatat ke backend",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-008", "TS-005", "Verifikasi ringkasan TOTAL PANEN dan Catatan Riwayat Petik & Kas", "Positif", "Use Case", "Tinggi",
         "Transaksi panen & penjualan baru saja tercatat",
         "1. Ketuk subtab 'Riwayat & Kas'\n2. Verifikasi kartu 'TOTAL PANEN' tampil\n3. Gulir ke bawah untuk memverifikasi daftar 'Catatan Riwayat Petik & Kas'",
         "Subtab: Riwayat & Kas",
         "Ringkasan TOTAL PANEN dan daftar Catatan Riwayat Petik & Kas tampil sesuai transaksi terbaru",
         "Kartu TOTAL PANEN dan daftar Catatan Riwayat Petik & Kas tampil lengkap",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc04_transaksi"),
        ("TC-009", "TS-008", "Navigasi filter periode Evaluasi & Laporan (Minggu Ini, Bulan Ini, Tahun Ini)", "Positif", "Equivalence Partitioning", "Tinggi",
         "Pengelola berada di tab Laporan",
         "1. Ketuk tab 'Laporan' dan pastikan 'Evaluasi & Laporan' tampil\n2. Ketuk 'Bulan Ini', lalu 'Tahun Ini', lalu kembali ke 'Minggu Ini'",
         "Periode: Bulan Ini -> Tahun Ini -> Minggu Ini",
         "Ketiga segmen periode dapat dipilih tanpa error dan memperbarui data laporan",
         "Perpindahan ketiga filter periode berjalan mulus",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc05_laporan"),
        ("TC-010", "TS-008", "Membuka modal Ekspor Laporan Resmi (PDF) pada halaman Laporan", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di tab Laporan",
         "1. Gulir ke bawah hingga tombol 'Unduh Rekap Laporan Resmi (PDF)'\n2. Ketuk tombol tersebut\n3. Verifikasi modal 'Ekspor Laporan Resmi (PDF)' tampil lalu ketuk 'Batal'",
         "Aksi: Tap 'Unduh Rekap Laporan Resmi (PDF)'",
         "Modal Ekspor Laporan Resmi (PDF) terbuka dengan jelas dan dapat ditutup kembali",
         "Modal Ekspor Laporan Resmi (PDF) tampil sesuai ekspektasi",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc05_laporan"),
        ("TC-011", "TS-007", "Membuka Riwayat Deteksi Baglog & formulir Inspeksi Manual Baglog", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama",
         "1. Ketuk tab 'Riwayat' dan verifikasi judul 'Riwayat Deteksi Baglog'\n2. Gulir dan ketuk 'Inspeksi Manual Baglog'\n3. Verifikasi tombol 'Simpan Inspeksi Manual' tampil lalu kembali",
         "Aksi: Tab Riwayat -> Inspeksi Manual Baglog",
         "Halaman Riwayat Deteksi Baglog dan formulir Inspeksi Manual Baglog terbuka normal",
         "Riwayat Deteksi Baglog dan formulir Inspeksi Manual tampil lengkap tanpa error",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc06_riwayat_dan_inspeksi_manual"),
        ("TC-012", "TS-009", "Profil, tambah akun Petani di Kelola Akun Petani & Logout Pengelola", "Positif", "Use Case", "Tinggi",
         "Pengelola berada di layar utama",
         "1. Ketuk ikon 'Profil' dan pastikan 'Ganti Password / PIN' tampil\n2. Buka 'Kelola Akun Petani' -> 'Tambah Petani', isi nama, HP unik, PIN -> 'Simpan'\n3. Kembali ke Profil -> 'Keluar (Logout)' -> konfirmasi 'Keluar'",
         "Nama: Petani Uji E2E, HP: 081999xxxx, PIN: 123456",
         "Akun Petani baru muncul di daftar dan proses Logout mengembalikan pengguna ke halaman Login",
         "Penambahan akun Petani berhasil dan Logout mengarahkan kembali ke halaman Login",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc07_profil_dan_kelola_petani"),
        ("TC-013", "TS-006", "Login Petani & verifikasi Mode Lihat Saja di Transaksi & Laporan lalu Logout", "Positif", "Decision Table", "Tinggi",
         "Pengguna berada di halaman Login setelah Pengelola Logout",
         "1. Pilih peran 'Petani', masuk dengan HP 081234567899 & PIN 123456\n2. Buka tab 'Transaksi' dan verifikasi banner 'Mode Lihat Saja'\n3. Buka tab 'Laporan' dan verifikasi 'Mode Lihat Saja'\n4. Buka Profil dan Logout",
         "HP: 081234567899, PIN: 123456 (Role: Petani / Azenk)",
         "Petani berhasil masuk, melihat Mode Lihat Saja di Transaksi & Laporan, dan berhasil Logout",
         "Login Petani, verifikasi Mode Lihat Saja di Transaksi & Laporan, serta Logout lulus penuh",
         "Pass", None, None, exec_date, build, "Appium", "tests_appium/test_tiramsehat_e2e.py::test_tc08_role_petani_hanya_lihat"),
        ("TC-014", "TS-002", "Alur Onboarding, uji login negatif (PIN salah) & login positif Pengelola", "Negatif", "Boundary Value Analysis", "Tinggi",
         "Flutter integration_test dijalankan pada perangkat fisik SM-A245F",
         "1. Lewati Onboarding menuju Login\n2. Uji login dengan PIN salah dan pastikan ditolak\n3. Login dengan akun Pengelola valid hingga Beranda tampil",
         "PIN salah -> PIN valid Pengelola",
         "Sistem menolak PIN salah dan hanya mengizinkan masuk dengan kredensial valid",
         "Validasi login negatif dan login positif lulus pada integration_test",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Onboarding & Login)"),
        ("TC-015", "TS-005", "E2E Transaksi (Catat Panen -> Penjualan -> Riwayat & Kas) bebas overflow 360px", "Positif", "UI/UX", "Tinggi",
         "Pengelola aktif pada layar sempit 360px di Flutter integration_test",
         "1. Catat Panen 12,5 Kg -> Penjualan 10 Kg -> buka Riwayat & Kas\n2. Pantau log Flutter framework untuk RenderFlex overflow atau exception",
         "Lebar layar: 360px (SM-A245F)",
         "Seluruh kartu Stok Panen, TOTAL PANEN, TOTAL PENJUALAN & Riwayat & Kas ter-render dengan 0 RenderFlex overflow",
         "Lulus 100% dengan 0 RenderFlex overflow pasca perbaikan harvest_screen.dart",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Transaksi & cek overflow 360px)"),
        ("TC-016", "TS-009", "Navigasi end-to-end 5 tab (Beranda, Transaksi, Laporan, Riwayat, Profil Logout) & teardown bersih", "Positif", "Use Case", "Tinggi",
         "Pengelola login pada sesi Flutter integration_test",
         "1. Navigasi penuh Beranda -> Transaksi -> Laporan -> Riwayat -> Profil Logout\n2. Verifikasi SemanticsHandle dibersihkan saat teardown tanpa exception",
         "Full user journey 5 tab (44 detik)",
         "Seluruh perpindahan layar selesai tanpa crash dan teardown SemanticsHandle bersih",
         "Alur lengkap 5 tab dan teardown SemanticsHandle lulus penuh dalam 44 detik",
         "Pass", None, None, date_other, build, "Flutter integration_test", "integration_test/app_e2e_test.dart (Full 5-tab journey & teardown)"),
        ("TC-017", "TS-009", "Smoke test native Android launch MainActivity & kestabilan FlutterView", "Positif", "Kompatibilitas", "Tinggi",
         "APK debug terpasang pada perangkat fisik Samsung SM-A245F (Android 16 / API 36)",
         "1. Jalankan gradlew connectedDebugAndroidTest\n2. Verifikasi MainActivity meluncur dan root FlutterView tampil aktif tanpa crash/ANR",
         "Perangkat: SM-A245F (RR8W5061CBZ, API 36)",
         "MainActivity dan FlutterView meluncur stabil dengan status pengujian PASS",
         "NativeEspressoSmokeTest lulus 1/1 tanpa crash atau ANR",
         "Pass", None, None, date_other, build, "Espresso", "androidTest/NativeEspressoSmokeTest.java"),
    ]
    keys = [
        "id", "ts_id", "title", "case_type", "technique", "priority", "precond",
        "steps", "test_data", "expected", "actual", "status", "severity",
        "defect_id", "exec_date", "build", "tool", "evidence",
    ]
    return [dict(zip(keys, r)) for r in rows]


def _build_petunjuk(wb: Workbook) -> None:
    ws = wb.active
    ws.title = "Petunjuk"
    ws.views.sheetView[0].showGridLines = True

    ws["A1"] = "PETUNJUK PENGGUNAAN TEMPLATE TEST SCENARIO & TEST CASE"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = "Template QC pengujian perangkat lunak (black-box). Struktur kolom mengacu pada praktik ISO/IEC/IEEE 29119-3 dan silabus ISTQB Foundation."
    ws["A2"].font = SUBTITLE_FONT

    entries = [
        (4, "Alur pengisian", None, True),
        (5, "1", "Isi sheet Info Proyek (sistem, build, siklus, lingkungan, kriteria masuk/keluar).", False),
        (6, "2", "Sesuaikan Daftar Modul & Tool Pengujian di sheet Master dengan sistem yang diuji.", False),
        (7, "3", "Tulis Test Scenario: satu baris per kondisi/alur bisnis, tautkan ke ID kebutuhan (traceability).", False),
        (8, "4", "Turunkan Test Case dari tiap skenario: pilih ID Skenario dari dropdown, tulis langkah, data uji, dan expected result yang dapat diverifikasi.", False),
        (9, "5", "Saat eksekusi: isi Actual Result, Status, Tanggal, Build, Tool Pengujian, dan Bukti. Bila Fail, isi Severity dan ID Defect.", False),
        (10, "6", "Pantau sheet Ringkasan — progres, pass rate, rekap per modul, per prioritas, dan per tool terhitung otomatis.", False),
        (11, "Legenda warna", None, True),
        (12, "Kuning", "Sel input — diisi pengguna.", False),
        (13, "Abu-abu", "Sel formula — jangan diketik manual.", False),
        (14, "Merah di Severity/ID Defect", "Status Fail tapi Severity atau ID Defect masih kosong.", False),
        (15, "Konvensi", None, True),
        (16, "ID", "TS-001, TS-002 … untuk skenario; TC-001, TC-002 … untuk test case. ID tidak boleh duplikat (divalidasi otomatis).", False),
        (17, "Scenario vs Case", "Scenario = APA yang diuji (satu tujuan pengujian). Case = BAGAIMANA mengujinya (input, langkah, expected spesifik).", False),
        (18, "Expected Result", "Harus terukur dan dapat diamati (pesan, halaman tujuan, nilai data). Hindari 'sistem berjalan dengan baik'.", False),
        (19, "Status", "Pass / Fail / Blocked (tidak bisa diuji karena hambatan lingkungan/dependensi) / Not Run.", False),
        (20, "Severity", "Critical = sistem/fungsi utama tidak bisa dipakai; Major = fungsi penting salah tanpa workaround; Minor = ada workaround; Trivial = kosmetik.", False),
        (21, "Siklus berikutnya", "Status & Actual Result hanya menyimpan SATU siklus. Untuk re-test/regresi, duplikat file (atau sheet Test Case) per siklus dan perbarui Info Proyek agar riwayat tidak tertimpa.", False),
    ]
    for r, col_a, col_b, is_sec in entries:
        ca, cb = ws.cell(r, 1, col_a), ws.cell(r, 2, col_b)
        if is_sec:
            ca.font = SECTION_FONT
            ca.fill = SECTION_FILL
            cb.fill = SECTION_FILL
        else:
            ca.font = BOLD_FONT
            cb.font = BODY_FONT
            ca.alignment = ALIGN_LEFT_MID
            cb.alignment = ALIGN_LEFT_MID
            ca.border = THIN_BORDER
            cb.border = THIN_BORDER
            if col_a == "Kuning":
                ca.fill = YELLOW_FILL
            elif col_a == "Abu-abu":
                ca.fill = GREY_FORMULA_FILL
            elif col_a.startswith("Merah"):
                ca.fill = WARN_RED_FILL
    ws.column_dimensions["A"].width = 28
    ws.column_dimensions["B"].width = 96


def _build_info_proyek(wb: Workbook, info_rows: list[tuple[str, str]]) -> None:
    ws = wb.create_sheet("Info Proyek")
    ws["A1"] = "INFORMASI PROYEK PENGUJIAN"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = "Isi sel kuning. Info ini berlaku untuk satu siklus pengujian (test cycle)."
    ws["A2"].font = SUBTITLE_FONT

    for idx, (label, val) in enumerate(info_rows, start=4):
        ca = ws.cell(idx, 1, label)
        cb = ws.cell(idx, 2, val)
        ca.font = BOLD_FONT
        ca.fill = GREY_FORMULA_FILL
        ca.alignment = ALIGN_LEFT_MID
        ca.border = THIN_BORDER
        cb.font = BODY_FONT
        cb.fill = YELLOW_FILL
        cb.alignment = ALIGN_LEFT_MID
        cb.border = THIN_BORDER
        ws.row_dimensions[idx].height = 24 if len(val) < 110 else 36

    ws.column_dimensions["A"].width = 32
    ws.column_dimensions["B"].width = 92


def _build_master(wb: Workbook) -> None:
    ws = wb.create_sheet("Master")
    ws["A1"] = "Daftar nilai dropdown. Kolom kuning (Daftar Modul & Tool Pengujian) dapat disesuaikan dengan sistem yang diuji."
    ws["A1"].font = SUBTITLE_FONT

    headers = list(MASTER_DATA.keys())
    for col_idx, h in enumerate(headers, start=1):
        c = ws.cell(3, col_idx, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

        is_yellow = h in ("Daftar Modul", "Tool Pengujian")
        for r_idx, item in enumerate(MASTER_DATA[h], start=4):
            cell = ws.cell(r_idx, col_idx, item)
            cell.font = BODY_FONT
            cell.fill = YELLOW_FILL if is_yellow else WHITE_FILL
            cell.alignment = ALIGN_LEFT_MID
            cell.border = THIN_BORDER

    widths = [18, 14, 14, 18, 14, 26, 34, 26]
    for col_idx, w in enumerate(widths, start=1):
        ws.column_dimensions[get_column_letter(col_idx)].width = w


def _build_test_scenario(wb: Workbook, scenarios: list[tuple[str, ...]]) -> None:
    ws = wb.create_sheet("Test Scenario")
    ws["A1"] = "TEST SCENARIO"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = "Satu skenario = satu kondisi/alur bisnis yang diuji (APA yang diuji). Kolom kuning diisi; kolom abu-abu terhitung otomatis dari sheet Test Case."
    ws["A2"].font = SUBTITLE_FONT

    headers = [
        "ID Skenario", "Modul / Fitur", "Ref. Kebutuhan\n(Req ID / User Story)",
        "Judul Skenario", "Deskripsi / Kondisi yang Diuji", "Tipe Pengujian",
        "Prioritas", "Jml Test Case", "Pass", "Fail", "Blocked", "Not Run",
        "Status Skenario", "Catatan",
    ]
    formula_cols = {8, 9, 10, 11, 12, 13}
    for col_idx, h in enumerate(headers, start=1):
        c = ws.cell(4, col_idx, h)
        c.font = HEADER_FONT
        c.fill = GREY_HEADER_FILL if col_idx in formula_cols else NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER
    ws.row_dimensions[4].height = 30

    for r in range(5, 155):
        for col_idx in range(1, 15):
            cell = ws.cell(r, col_idx)
            cell.font = BODY_FONT
            cell.border = THIN_BORDER
            cell.fill = GREY_FORMULA_FILL if col_idx in formula_cols else YELLOW_FILL
            cell.alignment = ALIGN_CENTER if col_idx in {1, 3, 6, 7, 8, 9, 10, 11, 12, 13} else ALIGN_LEFT

        ws.cell(r, 8).value = f'=IF($A{r}="","",COUNTIF(\'Test Case\'!$B:$B,$A{r}))'
        ws.cell(r, 9).value = f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$B:$B,$A{r},\'Test Case\'!$M:$M,"Pass"))'
        ws.cell(r, 10).value = f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$B:$B,$A{r},\'Test Case\'!$M:$M,"Fail"))'
        ws.cell(r, 11).value = f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$B:$B,$A{r},\'Test Case\'!$M:$M,"Blocked"))'
        ws.cell(r, 12).value = f'=IF($A{r}="","",H{r}-I{r}-J{r}-K{r})'
        ws.cell(r, 13).value = f'=IF($A{r}="","",IF(H{r}=0,"Belum ada TC",IF(J{r}>0,"Fail",IF(K{r}>0,"Blocked",IF(L{r}>0,"In Progress","Pass")))))'

    for idx, sc in enumerate(scenarios, start=5):
        ts_id, mod, req, title, desc, ttype, prio, note = sc
        ws.cell(idx, 1, ts_id)
        ws.cell(idx, 2, mod)
        ws.cell(idx, 3, req)
        ws.cell(idx, 4, title)
        ws.cell(idx, 5, desc)
        ws.cell(idx, 6, ttype)
        ws.cell(idx, 7, prio)
        ws.cell(idx, 14, note)
        ws.row_dimensions[idx].height = 46

    ws.freeze_panes = "E5"
    ws.auto_filter.ref = "A4:N154"

    # Data Validations
    dv_dup = DataValidation(type="custom", formula1="COUNTIF($A$5:$A$154,A5)=1", allow_blank=True)
    dv_mod = DataValidation(type="list", formula1="=Master!$G$4:$G$23", allow_blank=True)
    dv_type = DataValidation(type="list", formula1="=Master!$D$4:$D$12", allow_blank=True)
    dv_prio = DataValidation(type="list", formula1="=Master!$B$4:$B$6", allow_blank=True)
    for dv, rng in [(dv_dup, "A5:A154"), (dv_mod, "B5:B154"), (dv_type, "F5:F154"), (dv_prio, "G5:G154")]:
        ws.add_data_validation(dv)
        dv.add(rng)

    # Conditional Formatting on Status Skenario (M5:M154)
    for val, fill, font in [
        ('"Pass"', PASS_FILL, PASS_FONT),
        ('"Fail"', FAIL_FILL, FAIL_FONT),
        ('"Blocked"', BLOCKED_FILL, BLOCKED_FONT),
        ('"In Progress"', INPROG_FILL, INPROG_FONT),
    ]:
        ws.conditional_formatting.add("M5:M154", CellIsRule(operator="equal", formula=[val], fill=fill, font=font))

    widths = [13, 28, 18, 34, 48, 16, 12, 13, 9, 9, 10, 10, 16, 38]
    for col_idx, w in enumerate(widths, start=1):
        ws.column_dimensions[get_column_letter(col_idx)].width = w


def _build_test_case(wb: Workbook, cases: list[dict[str, Any]]) -> None:
    ws = wb.create_sheet("Test Case")
    ws["A1"] = "TEST CASE"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = "Satu test case = satu pengujian konkret (BAGAIMANA menguji). Pilih ID Skenario di kolom B agar Modul / Fitur terisi otomatis."
    ws["A2"].font = SUBTITLE_FONT

    headers = [
        "ID Test Case", "ID Skenario", "Modul / Fitur", "Judul Test Case",
        "Tipe Kasus", "Teknik Desain", "Prioritas", "Pre-kondisi",
        "Langkah Pengujian", "Data Uji", "Expected Result", "Actual Result",
        "Status", "Severity\n(jika Fail)", "ID Defect", "Tgl Eksekusi",
        "Build / Versi", "Tool Pengujian", "Bukti / Catatan",
    ]
    for col_idx, h in enumerate(headers, start=1):
        c = ws.cell(4, col_idx, h)
        c.font = HEADER_FONT
        c.fill = GREY_HEADER_FILL if col_idx == 3 else NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER
    ws.row_dimensions[4].height = 30

    center_cols = {1, 2, 5, 7, 13, 14, 15, 16, 17, 18}
    for r in range(5, 505):
        for col_idx in range(1, 20):
            cell = ws.cell(r, col_idx)
            cell.font = BODY_FONT
            cell.border = THIN_BORDER
            cell.fill = GREY_FORMULA_FILL if col_idx == 3 else YELLOW_FILL
            cell.alignment = ALIGN_CENTER if col_idx in center_cols else ALIGN_LEFT
        ws.cell(r, 3).value = f'=IF($B{r}="","",IFERROR(INDEX(\'Test Scenario\'!$B:$B,MATCH($B{r},\'Test Scenario\'!$A:$A,0)),"ID tidak ditemukan"))'

    for idx, tc in enumerate(cases, start=5):
        ws.cell(idx, 1, tc["id"])
        ws.cell(idx, 2, tc["ts_id"])
        ws.cell(idx, 4, tc["title"])
        ws.cell(idx, 5, tc["case_type"])
        ws.cell(idx, 6, tc["technique"])
        ws.cell(idx, 7, tc["priority"])
        ws.cell(idx, 8, tc["precond"])
        ws.cell(idx, 9, tc["steps"])
        ws.cell(idx, 10, tc["test_data"])
        ws.cell(idx, 11, tc["expected"])
        ws.cell(idx, 12, tc["actual"])
        ws.cell(idx, 13, tc["status"])
        ws.cell(idx, 14, tc.get("severity"))
        ws.cell(idx, 15, tc.get("defect_id"))
        ws.cell(idx, 16, tc["exec_date"])
        ws.cell(idx, 17, tc["build"])
        ws.cell(idx, 18, tc["tool"])
        ws.cell(idx, 19, tc["evidence"])
        ws.row_dimensions[idx].height = 58

    ws.freeze_panes = "E5"
    ws.auto_filter.ref = "A4:S504"

    # Data Validations
    dvs = [
        (DataValidation(type="custom", formula1="COUNTIF($A$5:$A$504,A5)=1", allow_blank=True), "A5:A504"),
        (DataValidation(type="list", formula1="='Test Scenario'!$A$5:$A$154", allow_blank=True), "B5:B504"),
        (DataValidation(type="list", formula1="=Master!$E$4:$E$5", allow_blank=True), "E5:E504"),
        (DataValidation(type="list", formula1="=Master!$F$4:$F$10", allow_blank=True), "F5:F504"),
        (DataValidation(type="list", formula1="=Master!$B$4:$B$6", allow_blank=True), "G5:G504"),
        (DataValidation(type="list", formula1="=Master!$A$4:$A$7", allow_blank=True), "M5:M504"),
        (DataValidation(type="list", formula1="=Master!$C$4:$C$7", allow_blank=True), "N5:N504"),
        (DataValidation(type="list", formula1="=Master!$H$4:$H$6", allow_blank=True), "R5:R504"),
    ]
    for dv, rng in dvs:
        ws.add_data_validation(dv)
        dv.add(rng)

    # Conditional Formatting
    ws.conditional_formatting.add("C5:C504", CellIsRule(operator="equal", formula=['"ID tidak ditemukan"'], fill=FAIL_FILL, font=FAIL_FONT))
    for val, fill, font in [
        ('"Pass"', PASS_FILL, PASS_FONT),
        ('"Fail"', FAIL_FILL, FAIL_FONT),
        ('"Blocked"', BLOCKED_FILL, BLOCKED_FONT),
    ]:
        ws.conditional_formatting.add("M5:M504", CellIsRule(operator="equal", formula=[val], fill=fill, font=font))
    ws.conditional_formatting.add("N5:O504", FormulaRule(formula=['AND($M5="Fail",N5="")'], fill=WARN_RED_FILL))

    widths = [13, 13, 28, 34, 12, 22, 11, 28, 42, 26, 36, 36, 12, 14, 13, 14, 15, 24, 38]
    for col_idx, w in enumerate(widths, start=1):
        ws.column_dimensions[get_column_letter(col_idx)].width = w


def _build_ringkasan(wb: Workbook) -> None:
    ws = wb.create_sheet("Ringkasan")
    ws["A1"] = "RINGKASAN HASIL PENGUJIAN"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = "Seluruh angka terhitung otomatis — jangan diketik manual."
    ws["A2"].font = SUBTITLE_FONT

    # Meta row 3
    for col, txt, is_formula in [
        (1, "Sistem:", False), (2, "='Info Proyek'!B4", True),
        (3, "Build:", False), (4, "='Info Proyek'!B5", True),
        (5, "Siklus:", False), (6, "='Info Proyek'!B6", True),
    ]:
        c = ws.cell(3, col, txt)
        c.font = BOLD_FONT if not is_formula else BODY_FONT
        c.alignment = ALIGN_LEFT_MID

    # Status Eksekusi table (A5:C11)
    for col, h in [(1, "Status Eksekusi"), (2, "Jumlah"), (3, "%")]:
        c = ws.cell(5, col, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

    status_rows = [
        (6, "Pass", '=COUNTIF(\'Test Case\'!$M$5:$M$504,"Pass")', '=IF($B$10=0,0,B6/$B$10)'),
        (7, "Fail", '=COUNTIF(\'Test Case\'!$M$5:$M$504,"Fail")', '=IF($B$10=0,0,B7/$B$10)'),
        (8, "Blocked", '=COUNTIF(\'Test Case\'!$M$5:$M$504,"Blocked")', '=IF($B$10=0,0,B8/$B$10)'),
        (9, "Not Run", '=COUNTIF(\'Test Case\'!$M$5:$M$504,"Not Run")', '=IF($B$10=0,0,B9/$B$10)'),
        (10, "Total Test Case", '=SUMPRODUCT(--(\'Test Case\'!$A$5:$A$504<>""))', '=IF(B10=0,0,1)'),
        (11, "Status kosong (belum diisi)", "=B10-SUM(B6:B9)", None),
    ]
    for r, label, f_cnt, f_pct in status_rows:
        c1 = ws.cell(r, 1, label)
        c2 = ws.cell(r, 2, f_cnt)
        c3 = ws.cell(r, 3, f_pct)
        for c in (c1, c2, c3):
            c.font = BOLD_FONT if r == 10 else BODY_FONT
            c.fill = SECTION_FILL if r == 10 else GREY_FORMULA_FILL
            c.border = THIN_BORDER
        c1.alignment = ALIGN_LEFT_MID
        c2.alignment = ALIGN_CENTER_MID
        c3.alignment = ALIGN_CENTER_MID
        if f_pct:
            c3.number_format = "0.0%"

    # Indikator table (E5:G12)
    for col, h in [(5, "Indikator"), (6, "Nilai"), (7, "Rumus")]:
        c = ws.cell(5, col, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

    indikator_rows = [
        (6, "Progres Eksekusi", "=IF(B10=0,0,(B6+B7)/B10)", "(Pass+Fail) / Total", "0.0%"),
        (7, "Pass Rate (dari yang dieksekusi)", "=IF((B6+B7)=0,0,B6/(B6+B7))", "Pass / (Pass+Fail)", "0.0%"),
        (8, "Jumlah Test Scenario", '=SUMPRODUCT(--(\'Test Scenario\'!$A$5:$A$154<>""))', "Hitung ID Skenario", "0"),
        (9, "Skenario tanpa Test Case", '=COUNTIF(\'Test Scenario\'!$M$5:$M$154,"Belum ada TC")', "Celah cakupan", "0"),
        (10, "Defect terbuka Critical", '=COUNTIFS(\'Test Case\'!$M$5:$M$504,"Fail",\'Test Case\'!$N$5:$N$504,"Critical")', "Fail × Critical", "0"),
        (11, "Defect terbuka Major", '=COUNTIFS(\'Test Case\'!$M$5:$M$504,"Fail",\'Test Case\'!$N$5:$N$504,"Major")', "Fail × Major", "0"),
        (12, "TC Fail tanpa ID Defect", '=COUNTIFS(\'Test Case\'!$M$5:$M$504,"Fail",\'Test Case\'!$O$5:$O$504,"")', "Harus 0", "0"),
    ]
    for r, label, fml, desc, num_fmt in indikator_rows:
        c1, c2, c3 = ws.cell(r, 5, label), ws.cell(r, 6, fml), ws.cell(r, 7, desc)
        for c in (c1, c2, c3):
            c.font = BODY_FONT
            c.fill = GREY_FORMULA_FILL
            c.border = THIN_BORDER
        c1.alignment = ALIGN_LEFT_MID
        c2.alignment = ALIGN_CENTER_MID
        c2.font = BOLD_FONT
        c2.number_format = num_fmt
        c3.alignment = ALIGN_LEFT_MID

    # Rekap per Modul (A14:G25)
    ws["A14"] = "Rekap per Modul (mengikuti daftar modul di sheet Master)"
    ws["A14"].font = SECTION_FONT
    for col, h in enumerate(["Modul", "Total TC", "Pass", "Fail", "Blocked", "Not Run", "Pass Rate"], start=1):
        c = ws.cell(15, col, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

    for offset in range(10):
        r = 16 + offset
        m_row = 4 + offset
        vals = [
            f'=IF(Master!$G${m_row}="","",Master!$G${m_row})',
            f'=IF($A{r}="","",COUNTIF(\'Test Case\'!$C$5:$C$504,$A{r}))',
            f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$C$5:$C$504,$A{r},\'Test Case\'!$M$5:$M$504,"Pass"))',
            f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$C$5:$C$504,$A{r},\'Test Case\'!$M$5:$M$504,"Fail"))',
            f'=IF($A{r}="","",COUNTIFS(\'Test Case\'!$C$5:$C$504,$A{r},\'Test Case\'!$M$5:$M$504,"Blocked"))',
            f'=IF($A{r}="","",B{r}-C{r}-D{r}-E{r})',
            f'=IF($A{r}="","",IF((C{r}+D{r})=0,"-",C{r}/(C{r}+D{r})))',
        ]
        for col, v in enumerate(vals, start=1):
            c = ws.cell(r, col, v)
            c.font = BODY_FONT
            c.fill = GREY_FORMULA_FILL
            c.border = THIN_BORDER
            c.alignment = ALIGN_LEFT_MID if col == 1 else ALIGN_CENTER_MID
            if col == 7:
                c.number_format = "0.0%"

    # Rekap per Prioritas (I14:M18)
    ws["I14"] = "Rekap per Prioritas"
    ws["I14"].font = SECTION_FONT
    for offset, h in enumerate(["Prioritas", "Total", "Pass", "Fail", "Belum Selesai"]):
        c = ws.cell(15, 9 + offset, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

    for idx, prio in enumerate(["Tinggi", "Sedang", "Rendah"]):
        r = 16 + idx
        vals = [
            prio,
            f"=COUNTIF('Test Case'!$G$5:$G$504,I{r})",
            f'=COUNTIFS(\'Test Case\'!$G$5:$G$504,I{r},\'Test Case\'!$M$5:$M$504,"Pass")',
            f'=COUNTIFS(\'Test Case\'!$G$5:$G$504,I{r},\'Test Case\'!$M$5:$M$504,"Fail")',
            f"=J{r}-K{r}-L{r}",
        ]
        for offset, v in enumerate(vals):
            c = ws.cell(r, 9 + offset, v)
            c.font = BODY_FONT
            c.fill = GREY_FORMULA_FILL
            c.border = THIN_BORDER
            c.alignment = ALIGN_LEFT_MID if offset == 0 else ALIGN_CENTER_MID

    # Rekap per Tool Pengujian (I20:O24)
    ws["I20"] = "Rekap per Tool Pengujian (mengikuti sheet Master)"
    ws["I20"].font = SECTION_FONT
    for offset, h in enumerate(["Tool Pengujian", "Total TC", "Pass", "Fail", "Blocked", "Not Run", "Pass Rate"]):
        c = ws.cell(21, 9 + offset, h)
        c.font = HEADER_FONT
        c.fill = NAVY_FILL
        c.alignment = ALIGN_HEADER
        c.border = THIN_BORDER

    for idx in range(len(MASTER_DATA["Tool Pengujian"])):
        r = 22 + idx
        m_row = 4 + idx
        vals = [
            f'=IF(Master!$H${m_row}="","",Master!$H${m_row})',
            f'=IF($I{r}="","",COUNTIF(\'Test Case\'!$R$5:$R$504,$I{r}))',
            f'=IF($I{r}="","",COUNTIFS(\'Test Case\'!$R$5:$R$504,$I{r},\'Test Case\'!$M$5:$M$504,"Pass"))',
            f'=IF($I{r}="","",COUNTIFS(\'Test Case\'!$R$5:$R$504,$I{r},\'Test Case\'!$M$5:$M$504,"Fail"))',
            f'=IF($I{r}="","",COUNTIFS(\'Test Case\'!$R$5:$R$504,$I{r},\'Test Case\'!$M$5:$M$504,"Blocked"))',
            f'=IF($I{r}="","",J{r}-K{r}-L{r}-M{r})',
            f'=IF($I{r}="","",IF((K{r}+L{r})=0,"-",K{r}/(K{r}+L{r})))',
        ]
        for offset, v in enumerate(vals):
            c = ws.cell(r, 9 + offset, v)
            c.font = BODY_FONT
            c.fill = GREY_FORMULA_FILL
            c.border = THIN_BORDER
            c.alignment = ALIGN_LEFT_MID if offset == 0 else ALIGN_CENTER_MID
            if offset == 6:
                c.number_format = "0.0%"

    ws["A27"] = "Catatan: Pass Rate dihitung dari TC yang sudah dieksekusi (Pass+Fail); Blocked tidak dihitung sebagai eksekusi."
    ws["A27"].font = SUBTITLE_FONT

    col_widths = {
        "A": 34, "B": 12, "C": 10, "D": 10, "E": 30, "F": 14, "G": 22,
        "H": 3, "I": 28, "J": 10, "K": 10, "L": 10, "M": 14, "N": 10, "O": 12,
    }
    for col_letter, w in col_widths.items():
        ws.column_dimensions[col_letter].width = w


def export_excel(results: dict[str, Any] | None = None, out_path: Path = DEFAULT_OUT) -> Path:
    """Bangun workbook QC 6-sheet ISO/ISTQB secara mandiri dan simpan ke out_path."""
    exec_date = datetime.now().strftime("%d/%m/%Y")
    build = "v1.0.0-final"
    cases = _default_test_cases(exec_date=exec_date, build=build)
    info_rows = list(DEFAULT_INFO_PROYEK)

    # Jika dipanggil dengan JSON hasil run baru, sinkronkan tanggal/perangkat/status per tool atau ID
    if results:
        if results.get("device"):
            info_rows = [
                (k, f"Flutter 3.x (Dart >= 3.13.1), {results['device']}, {results.get('backend', 'FastAPI + Neon PostgreSQL')}, Espresso, Appium UiAutomator2, Flutter integration_test" if k.startswith("Lingkungan Uji") else v)
                for k, v in info_rows
            ]
        overrides = {str(c.get("id", "")).upper(): c for c in results.get("cases", [])}
        for tc in cases:
            ov = overrides.get(tc["id"].upper())
            if ov:
                st = str(ov.get("status", tc["status"])).strip().capitalize()
                if st in ("Pass", "Fail", "Blocked", "Not Run"):
                    tc["status"] = st
                if ov.get("note"):
                    tc["evidence"] = str(ov["note"])

    wb = Workbook()
    _build_petunjuk(wb)
    _build_info_proyek(wb, info_rows)
    _build_test_scenario(wb, DEFAULT_SCENARIOS)
    _build_test_case(wb, cases)
    _build_ringkasan(wb)
    _build_master(wb)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    wb.save(out_path)
    return out_path


if __name__ == "__main__":
    args = sys.argv[1:]
    results_data: dict[str, Any] | None = None
    output_file = DEFAULT_OUT

    if len(args) >= 2 and args[0] == "--results":
        results_data = json.loads(Path(args[1]).read_text(encoding="utf-8"))
        if len(args) >= 3:
            output_file = Path(args[2])
    elif len(args) == 1:
        p = Path(args[0])
        if p.suffix.lower() == ".json":
            results_data = json.loads(p.read_text(encoding="utf-8"))
        else:
            output_file = p

    saved = export_excel(results_data, out_path=output_file)
    print(f"Saved 6-sheet ISO/ISTQB Excel report: {saved}")
