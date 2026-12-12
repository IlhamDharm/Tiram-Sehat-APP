# Panduan Testing E2E Aplikasi TiramSehat

Panduan ini disusun agar seluruh anggota tim dapat menjalankan pengujian **Espresso**, **Flutter `integration_test`**, dan **Appium E2E** pada perangkat Android fisik (atau emulator) secara konsisten.

---

## 1. Perbandingan Singkat Ketiga Jenis Testing

| Tool | Fokus Pengujian | Lokasi File |
| :--- | :--- | :--- |
| **Espresso** | Startup native Android (`MainActivity`) & verifikasi container `FlutterView` tampil tanpa crash | `android/app/src/androidTest/java/com/example/tiram_sehat/NativeEspressoSmokeTest.java` |
| **Flutter `integration_test`** | Pengujian alur UI Flutter langsung di dalam engine Flutter (cepat, cocok untuk regresi cepat) | `integration_test/app_e2e_test.dart` |
| **Appium (UiAutomator2)** | Pengujian black-box UI end-to-end layaknya pengguna asli melalui aksesibilitas Android | `tests_appium/test_tiramsehat_e2e.py` |

---

## 2. Prasyarat Instalasi (Sekali Setup)

1. **Flutter SDK & Android SDK**
   - Pastikan `flutter doctor` tidak bermasalah.
   - Catat lokasi Android SDK Anda (contoh di Windows: `C:\Android\Sdk`) dan pastikan `adb` dapat dijalankan:
     ```powershell
     C:\Android\Sdk\platform-tools\adb.exe devices
     ```
2. **Node.js & Appium + Driver UiAutomator2** (khusus Appium)
   ```powershell
   npm install -g appium
   appium driver install uiautomator2
   ```
3. **Python 3.10+ & Library Pengujian** (khusus Appium & Export Excel)
   ```powershell
   pip install pytest Appium-Python-Client selenium openpyxl psycopg[binary] python-dotenv
   ```

---

## 3. Persiapan Perangkat & Backend Sebelum Testing

1. **Hubungkan HP Android via USB** dan aktifkan **USB Debugging** di Opsi Pengembang. Cek ID perangkat:
   ```powershell
   C:\Android\Sdk\platform-tools\adb.exe devices
   ```
2. **Jalankan Backend FastAPI Lokal** (Terminal 1):
   ```powershell
   cd backend
   python run.py
   ```
   Pastikan `backend/.env` sudah terkonfigurasi dan server berjalan di port `8000`.
3. **Aktifkan `adb reverse`** agar HP bisa mengakses `http://127.0.0.1:8000` di laptop:
   ```powershell
   C:\Android\Sdk\platform-tools\adb.exe reverse tcp:8000 tcp:8000
   ```
4. **Build Debug APK** (wajib untuk Appium setelah ada perubahan kode Flutter):
   ```powershell
   flutter build apk --debug
   ```
   File hasil build akan berada di `build/app/outputs/flutter-apk/app-debug.apk`.

---

## 4. Cara Menjalankan Masing-Masing Testing

### A. Espresso (Native Android Startup)
Jalankan dari folder root `Tiram-Sehat-APP`:
```powershell
cd android
.\gradlew.bat connectedDebugAndroidTest "-Pandroid.testInstrumentationRunnerArguments.class=com.example.tiram_sehat.NativeEspressoSmokeTest"
```
Jika berhasil, Gradle akan menampilkan `BUILD SUCCESSFUL`.

### B. Flutter `integration_test`
Jalankan dari folder root `Tiram-Sehat-APP` (ganti `<DEVICE_ID>` dengan ID perangkat dari `adb devices`):
```powershell
flutter test integration_test/app_e2e_test.dart -d <DEVICE_ID>
```
Jika berhasil, output akan menampilkan `All tests passed!`.

### C. Appium E2E (Per Fitur)
1. **Jalankan Appium Server** (Terminal 2, pastikan `ANDROID_HOME` & `ANDROID_SDK_ROOT` terset):
   ```powershell
   $env:ANDROID_HOME='C:\Android\Sdk'
   $env:ANDROID_SDK_ROOT='C:\Android\Sdk'
   appium --address 127.0.0.1 --port 4723
   ```
2. **Jalankan Pytest Appium** (Terminal 3, set `ANDROID_DEVICE_ID` sesuai perangkat Anda):
   ```powershell
   $env:ANDROID_DEVICE_ID='<DEVICE_ID>'
   python -m pytest tests_appium/test_tiramsehat_e2e.py -v --junitxml=tests_appium/appium_results.xml
   ```
   Untuk menjalankan **satu skenario tertentu saja** (misalnya hanya `test_tc01_onboarding` atau `test_tc04_buku_panen`), gunakan flag `-k`:
   ```powershell
   python -m pytest tests_appium/test_tiramsehat_e2e.py -v -k "test_tc01_onboarding"
   ```

---

## 5. Export Laporan ke Excel

Generator laporan tersedia di `tests_appium/generate_e2e_excel.py` dan menghasilkan `docs/HASIL_TESTING_E2E.xlsx` (3 sheet: `Ringkasan`, `Hasil Test Case`, `Log Bug`):
```powershell
python tests_appium/generate_e2e_excel.py <path_ke_results.json>
```
> **Catatan:** Pastikan file `docs/HASIL_TESTING_E2E.xlsx` tidak sedang terbuka di Microsoft Excel saat skrip dijalankan agar tidak terkena `PermissionError`.

---

## 6. Catatan Akun Uji & Data Dummy Database

- Skrip `tests_appium/test_tiramsehat_e2e.py` dan `integration_test/app_e2e_test.dart` mengirim data nyata ke backend (menambahkan kumbung `Kumbung Uji ...`, catatan panen `12.5 Kg`, dan akun `Petani Uji E2E`).
- Jika menjalankan pengujian berulang kali pada database yang sama (Neon PostgreSQL), bersihkan data uji (`Kumbung Uji %`, `Petani Uji E2E`, dan entri panen `12.5 Kg` uji) setelah sesi testing selesai agar database tetap rapi dan pengujian berikutnya tidak bentrok dengan data lama.
