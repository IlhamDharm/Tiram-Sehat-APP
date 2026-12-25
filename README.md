# TiramSehat

> **Aplikasi manajemen kesehatan baglog, pencatatan panen multi-kumbung, dan deteksi penyakit jamur tiram berbasis AI (on-device TFLite) untuk BUMDes Margomulyo.**

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![FastAPI](https://img.shields.io/badge/FastAPI-Python-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-Neon-336791?logo=postgresql&logoColor=white)](https://neon.tech)
[![TensorFlow Lite](https://img.shields.io/badge/TensorFlow%20Lite-On--Device-FF6F00?logo=tensorflow&logoColor=white)](https://www.tensorflow.org/lite)

**TiramSehat** membantu **Pengelola** dan **Petani** jamur tiram di bawah naungan BUMDes Margomulyo memantau kesehatan baglog secara real-time, mendeteksi kontaminasi/penyakit sejak dini melalui kamera smartphone, mencatat hasil panen per kumbung, serta menyusun laporan produksi secara terstruktur.

---

## 📱 Download Aplikasi

[![Unduh APK TiramSehat terbaru](https://img.shields.io/badge/Download_APK-TiramSehat-16803C?style=for-the-badge&logo=android&logoColor=white)](https://github.com/Xskyis/tiramsehat-release/releases/latest/download/TiramSehat.apk)
[![Versi terbaru](https://img.shields.io/github/v/release/Xskyis/tiramsehat-release?style=for-the-badge&color=blue&label=Versi)](https://github.com/Xskyis/tiramsehat-release/releases/latest)
![Android 8.0 ke atas](https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)

Untuk memasang TiramSehat di Android 8.0 atau lebih baru, ketuk **Download APK**, buka `TiramSehat.apk` dari folder Unduhan, lalu pilih **Instal**.

🌐 [Halaman download dan panduan instalasi](https://tiramsehat-demo.web.app/) · 📦 [Riwayat rilis](https://github.com/Xskyis/tiramsehat-release/releases)

---

## Ringkasan Solusi

| Tantangan di Lapangan | Solusi di TiramSehat |
|---|---|
| Deteksi penyakit baglog terlambat & subjektif | Pemindaian kamera real-time dengan model CNN/MobileNet **TFLite on-device** beserta langkah mitigasi |
| Pencatatan panen manual, tercecer, dan tercampur antar kumbung | Buku Panen digital terpisah per kumbung dengan kalkulasi pendapatan otomatis |
| Pengelola kesulitan memantau banyak kumbung & petani | Manajemen **multi-kumbung**, **rekap pendapatan semua kumbung**, dan pengelolaan akun petani (many-to-many) |
| Laporan produksi dan evaluasi siklus sulit disusun | Halaman **Laporan** (Mingguan, Bulanan, Tahunan) lengkap dengan persentase tren & ekspor **PDF** |

---

## Peran Pengguna (Role-Based Access)

| Fitur | Pengelola | Petani |
| :--- | :---: | :---: |
| Onboarding & Login (Nomor WhatsApp + PIN) | Ya | Ya |
| Beranda & Pindah Kumbung | Semua kumbung milik pengelola | Hanya kumbung yang ditugaskan |
| Tambah / Edit / Hapus Kumbung | Ya | — |
| Total Pendapatan Semua Kumbung | Ya | — |
| **Scan Kumbung & Simpan Diagnosa** | Ya | Ya |
| **Riwayat Diagnosa & Inspeksi Manual** | Ya | Ya |
| **Buku Panen** | Input & lihat riwayat kas | Mode **Hanya Lihat** |
| **Laporan Produksi & Ekspor PDF** | Ya | Mode **Hanya Lihat** |
| **Kelola Akun Petani** (Tambah, Edit, Nonaktifkan, Assign Kumbung) | Ya | — |
| Ganti PIN & Panduan Fitur Interaktif | Ya | Ya |

---

## Fitur Utama

### 1. Autentikasi & Profil
- **Pemilihan Role** di layar login (**Pengelola** dan **Petani**) menggunakan Nomor WhatsApp & PIN dengan autentikasi JWT + refresh token.
- **Profile Sheet**: ganti password/PIN, akses **Panduan Fitur Aplikasi** (feature tour interaktif berbasis role), **Kelola Akun Petani** (khusus Pengelola), dan Logout.

### 2. Beranda (Home) & Multi-Kumbung
- Sapaan personal (`Selamat Datang, <Nama User>`) dan **switcher kumbung** di header atas (`Kelola & Pilih Kumbung`).
- Pengelola dapat menambah, mengedit, atau menghapus kumbung (dengan validasi kode kumbung unik) serta memantau **Total Pendapatan Semua Kumbung**.
- Ringkasan estimasi pendapatan panen, berat panen terakhir, siklus kesehatan baglog, serta target pengecekan harian.

### 3. Scan Kumbung (TFLite On-Device) & Riwayat
- Kamera layar penuh untuk memindai kondisi baglog secara langsung di perangkat menggunakan **TensorFlow Lite**.
- Menampilkan hasil diagnosis, tingkat keyakinan (*confidence*), tingkat keparahan, dan langkah penanganan bertahap.
- **Riwayat Diagnosa** & **Inspeksi Manual Baglog** untuk pencatatan kondisi kumbung harian.

### 4. Buku Panen & Laporan Produksi
- **Buku Panen**: input angka berat jamur (Kg), pilihan harga jual per Kg, kalkulasi pendapatan kotor otomatis, dan tab **Riwayat & Kas**.
- **Laporan**: filter **Minggu Ini**, **Bulan Ini**, dan **Tahun Ini** dengan perbandingan rasio terhadap periode sebelumnya, metrik keberhasilan panen, serta fitur **Cetak / Ekspor PDF**.

### 5. Web Admin Dashboard (`backend/app/modules/admin`)
- Dashboard web ringan untuk administrator dalam mengelola akun **Pengelola** dan memantau sistem secara terpusat.

---

## Arsitektur & Struktur Proyek

```text
Tiram-Sehat-APP/
├── lib/
│   ├── main.dart                     # Entry point — ProviderScope + MaterialApp
│   ├── core/
│   │   ├── components/               # Komponen UI reusable (AppHeader, NeuSurface, BottomNav, FeatureTour)
│   │   ├── format/                   # Helper format angka, mata uang, & tanggal
│   │   ├── network/                  # ApiClient, authTokenProvider, & manajemen sesi JWT
│   │   └── theme/                    # Design tokens & AppTheme (Plus Jakarta Sans)
│   └── features/
│       ├── auth/                     # Onboarding & Login (Pengelola / Petani)
│       ├── home/                     # Beranda, ringkasan kumbung & siklus baglog
│       ├── scan/                     # Kamera, klasifikasi TFLite on-device, & antrean offline
│       ├── harvest/                  # Buku Panen & Riwayat Kas
│       ├── history/                  # Riwayat Diagnosa & Inspeksi Manual Baglog
│       ├── report/                   # Laporan Mingguan/Bulanan/Tahunan & ekspor PDF
│       ├── profile/                  # Profile Sheet, Ganti PIN, & Kelola Akun Petani
│       └── shell/app_shell.dart      # Navigasi utama & Kumbung Switcher
├── backend/
│   ├── app/
│   │   ├── core/                     # Config, database pool (psycopg), security, dependencies
│   │   └── modules/                  # admin, auth, baglogs, diseases, harvests, kumbungs, reports, scans, uploads
│   ├── migrations/                   # Skema SQL & migrasi PostgreSQL (Neon)
│   ├── scripts/                      # Utilitas (create_admin.py, dll.)
│   └── run.py                        # Entry point server FastAPI (port 8000)
├── ml-service/                       # Layanan inferensi ML & Gradio (opsional server-side)
├── assets/models/                    # Model TFLite & labels.json
├── integration_test/                 # Flutter integration_test E2E
├── android/app/src/androidTest/      # Native Android Espresso smoke test
├── tests_appium/                     # Appium E2E suite (UiAutomator2) & generator laporan Excel
└── docs/                             # Dokumentasi arsitektur, ERD, bug report, hasil & panduan testing
```

---

## Tech Stack

| Lapisan | Teknologi |
| :--- | :--- |
| **Mobile & Web UI** | Flutter 3.x (Dart), `flutter_riverpod`, `google_fonts` (Plus Jakarta Sans), Neumorphic UI |
| **AI / Computer Vision** | TensorFlow Lite (`tflite_flutter` on-device), `camera` |
| **Backend API & Admin** | FastAPI (Python), `psycopg`, JWT Auth, Jinja2/Vanilla JS Admin Dashboard |
| **Database & Media** | Neon PostgreSQL, Cloudinary (signed upload) |
| **Testing & QA** | `flutter test`, `integration_test`, Android Espresso, Appium (`UiAutomator2`) + `pytest` |

---

## Cara Menjalankan Proyek

### 1. Menjalankan Backend FastAPI

```powershell
cd backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env    # Isi DATABASE_URL (Neon), JWT_SECRET, dan Cloudinary
python run.py             # Server berjalan di http://0.0.0.0:8000
```

> **Catatan:** Jangan pernah melakukan commit file `.env` atau `backend/.env` ke repositori.

### 2. Menjalankan Aplikasi Flutter

```powershell
# Install dependensi
flutter pub get

# Jalankan di Android (perangkat fisik via USB)
C:\Android\Sdk\platform-tools\adb.exe reverse tcp:8000 tcp:8000
flutter run

# Atau preview cepat di Chrome
flutter run -d chrome
```

**Konfigurasi URL API default:**

| Target Perangkat | URL Default |
| :--- | :--- |
| Android Emulator | `http://10.0.2.2:8000` |
| HP Fisik (via `adb reverse`) / Web / Desktop | `http://127.0.0.1:8000` atau `http://localhost:8000` |
| Custom Server / LAN | `flutter run --dart-define=API_BASE_URL=http://<IP_SERVER>:8000` |

---

## Build Produksi

```powershell
# Android APK Release
flutter build apk --release

# Android App Bundle (Play Store)
flutter build appbundle --release
```

Output APK berada di `build/app/outputs/flutter-apk/app-release.apk`. Pastikan `android/key.properties` dan keystore sudah disiapkan sebelum build rilis.

---

## Pengujian (Testing & QA)

Proyek ini dilengkapi pengujian unit/widget dan End-to-End (E2E) lintas lapisan:

```powershell
# Unit & widget test Flutter
flutter test
```

Untuk panduan lengkap menjalankan **Espresso**, **Flutter `integration_test`**, **Appium (UiAutomator2)**, serta ekspor laporan ke Excel, lihat:
- [Panduan Testing E2E](docs/PANDUAN_TESTING_E2E.md)
- [Rekap Hasil Testing E2E (Excel)](docs/HASIL_TESTING_E2E.xlsx)
- [Laporan Bug E2E](docs/BUG_REPORT_E2E.md)

---

## Alur Git & Branching

| Branch | Fungsi |
| :--- | :--- |
| `main` | Branch rilis stabil |
| `Dev` | Branch integrasi pengembangan utama tim |
| `Ilham`, `Nabil`, `fazel`, dll. | Branch fitur per kontributor |

```text
Branch Kontributor → Commit & Push → Sinkronisasi dengan Dev → Merge / Pull Request ke Dev
```

---

## Tim Pengembang

Dikembangkan sebagai bagian dari mata kuliah **Project Based Learning (PBL)**, Program Studi Sarjana Terapan Teknik Informatika — **Politeknik Negeri Malang**, Tahun Akademik 2026/2027.

| No. | Nama | NIM |
| :---: | :--- | :---: |
| 1 | Achmad Nabil Afgareza | 244107020001 |
| 2 | Amin Aziz Sudjud | 244107020079 |
| 3 | Aryan Zuda Firdaus | 244107020060 |
| 4 | Fazel Priyono | 244107020033 |
| 5 | Ilham Dharma Atmaja | 244107020220 |

---

## Konteks Proyek

- **Target Pengguna:** Petani dan Pengelola jamur tiram BUMDes Desa Margomulyo, Kabupaten Banyuwangi.
- **Teknologi Inti:** Deteksi penyakit baglog berbasis *Computer Vision* (CNN/MobileNet → TensorFlow Lite on-device) yang terintegrasi dengan pencatatan panen dan manajemen operasional kumbung.

---

## Lisensi

Proyek ini bersifat **privat** dan dikembangkan untuk keperluan akademik serta operasional BUMDes Margomulyo. Dilarang mendistribusikan atau mereplikasi tanpa izin.
