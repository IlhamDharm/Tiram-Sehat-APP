# Laporan Pengujian End-to-End (E2E) & Pencatatan Bug — TiramSehat

**Tanggal Pengujian:** 2026-12-07  
**Perangkat Uji:** Samsung Galaxy A24 (`SM A245F` / Android)  
**Backend:** AlwaysData (`https://pbl-inlet.alwaysdata.net`) + Neon PostgreSQL  

---

## 1. Ringkasan Cakupan Testing (3 Tool)

| Tool Testing | File / Lokasi | Tujuan Pengujian | Cara Menjalankan |
| :--- | :--- | :--- | :--- |
| **1. Flutter `integration_test`** *(Testing Tambahan)* | `integration_test/app_e2e_test.dart` | Menguji alur lengkap widget tree Flutter (Onboarding → Login → Beranda → Buku Panen → Laporan PDF → Riwayat → Logout) | `flutter test integration_test/app_e2e_test.dart` |
| **2. Espresso** (`androidTest`) | `android/app/src/androidTest/java/com/example/tiram_sehat/NativeEspressoSmokeTest.java` & `MainActivityTest.java` | Menguji launch `MainActivity` native Android & menjalankan `FlutterTestRunner` via Gradle Instrumentation | `cd android; .\gradlew.bat connectedAndroidTest` |
| **3. Appium** (`UiAutomator2`) | `tests_appium/test_tiramsehat_e2e.py` | Pengujian black-box UI end-to-end langsung pada APK di perangkat fisik | Terminal 1: `appium`<br>Terminal 2: `pytest tests_appium/test_tiramsehat_e2e.py -v` |

---

## 2. Daftar Skenario Uji (Test Cases)

| ID | Fitur / Modul | Skenario Uji | Status |
| :--- | :--- | :--- | :--- |
| `TC-01` | Onboarding & Login | Lewati onboarding, uji PIN salah ditolak, uji login valid (`081234567890` / `123456`) | *Pending Eksekusi di HP* |
| `TC-02` | Beranda (Home) | Memastikan summary panen harian, status baglog, dan riwayat panen tampil | *Pending Eksekusi di HP* |
| `TC-03` | Buku Panen | Tambah berat panen, cek estimasi omzet realtime, simpan ke Riwayat & Kas | *Pending Eksekusi di HP* |
| `TC-04` | Scan & Riwayat | Buka tab Scan, deteksi gambar, isi Rak & Kolom, simpan ke Riwayat Deteksi | *Pending Eksekusi di HP* |
| `TC-05` | Evaluasi & Laporan | Pindah tab `Minggu Ini` / `Bulan Ini` / `Tahun Ini`, buka modal Unduh PDF | *Pending Eksekusi di HP* |
| `TC-06` | Logout | Tekan tombol logout, konfirmasi dialog, kembali ke halaman Login | *Pending Eksekusi di HP* |

---

## 3. Catatan Bug yang Ditemukan (Bug Log)

> Catat setiap bug atau kejanggalan yang ditemukan selama menjalankan testing di bawah ini.

| ID Bug | Tanggal | Fitur / Layar | Severity | Tool Penemu | Ringkasan Bug | Langkah Reproduksi | Hasil Aktual vs Diharapkan | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `BUG-001` | - | *(Contoh)* | *Medium* | *Appium / Espresso* | *(Isi jika ditemukan bug saat run di HP)* | 1. ...<br>2. ... | **Aktual:** ...<br>**Harapan:** ... | *Template* |

