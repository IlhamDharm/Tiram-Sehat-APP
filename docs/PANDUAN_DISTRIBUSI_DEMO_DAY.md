# Distribusi TiramSehat untuk Demo Day

Dosen memindai satu **QR Code**, membuka halaman TiramSehat di Firebase Hosting, lalu mengetuk **Unduh APK Android**. Unduhan dari GitHub Releases publik tidak memerlukan akun GitHub atau undangan tester. Setelah instalasi, dosen tetap perlu masuk ke TiramSehat dengan akun demo.

Panduan ini untuk **Android 8.0 atau lebih baru**. APK tidak dapat dipasang di iPhone. Gunakan PowerShell di Windows untuk menjalankan perintah berikut.

| Komponen | Fungsi |
| --- | --- |
| Firebase Hosting (Spark) | Menyajikan halaman unduhan dengan alamat tetap untuk QR Code |
| GitHub Releases publik | Menyimpan APK yang dapat diunduh siapa pun |
| AlwaysData | Menjalankan API TiramSehat untuk login dan data aplikasi |

[Firebase Hosting paket Spark memblokir unggahan APK](https://firebase.google.com/docs/hosting/faq-and-troubleshooting). Karena itu, hanya halaman HTML yang diunggah ke Firebase. Tidak perlu menambahkan Firebase SDK ke Flutter.

## 1. Siapkan APK universal

Buka terminal di folder proyek Flutter yang berisi [pubspec.yaml](../pubspec.yaml). Pastikan Flutter dan Android SDK siap melalui `flutter doctor`.

Sebelum membangun APK, periksa tiga hal berikut.

- **Backend.** [AppEnv](../lib/core/config/app_env.dart) memakai `API_URL_ALWAYSDATA` saat rilis meskipun `API_ENV=local`. Pastikan alamat di `.env` benar dan dapat diakses dari luar jaringan kampus. Perintah di bawah tidak memberikan override `API_BASE_URL`.
- **Data publik.** File `.env` di root Flutter ikut dikemas sebagai aset. Jika belum ada, salin `.env.example` menjadi `.env`. Pastikan tidak ada kata sandi, token pribadi, atau kredensial database di dalamnya. Siapkan akun demo dengan data contoh dan bagikan PIN secara terpisah.
- **Tanda tangan APK.** [Konfigurasi Android](../android/app/build.gradle.kts) masih memakai kunci debug untuk build release. Untuk distribusi publik, sebaiknya [siapkan kunci rilis](https://docs.flutter.dev/deployment/android#sign-the-app) sebelum unggahan pertama. Simpan kunci secara privat dan gunakan kunci yang sama untuk pembaruan.

```powershell
flutter pub get
flutter build apk --release
```

Setelah build berhasil, salin hasilnya dengan nama tetap. [APK universal](https://docs.flutter.dev/deployment/android#build-an-apk) memudahkan dosen karena tidak perlu memilih jenis prosesor.

```powershell
Copy-Item .\build\app\outputs\flutter-apk\app-release.apk .\build\TiramSehat.apk
Get-Item .\build\TiramSehat.apk | Select-Object Name, Length, LastWriteTime
```

Uji `build\TiramSehat.apk` di HP tim sebelum mengunggahnya. Coba login dan pemindaian baglog dengan data seluler.

## 2. Terbitkan APK di GitHub Releases

1. Buka [GitHub New Repository](https://github.com/new). Buat repositori **Public** terpisah bernama `tiramsehat-release`. Aktifkan **Add README** agar tersedia commit awal untuk tag. Biarkan visibilitas repositori kode aplikasi tetap seperti semula.
2. Di repositori baru, buka **Releases → Create a new release** atau **Draft a new release**.
3. Buat tag sesuai versi di `pubspec.yaml`, misalnya `v1.0.1` untuk versi `1.0.1+2`. Pilih cabang utama dan isi judul rilis, misalnya **TiramSehat 1.0.1**.
4. Lampirkan **hanya** `build\TiramSehat.apk` ke bagian aset rilis. Jangan unggah folder proyek, berkas kunci, atau konfigurasi backend.
5. Pastikan **Set as a pre-release** tidak dicentang. Pilih **Set as latest release** jika tersedia, lalu **Publish release**. Pastikan label **Latest** muncul.

Ganti `PEMILIK_GITHUB` dengan nama akun atau organisasi pemilik repositori. Buka alamat berikut di jendela samaran tanpa login GitHub.

```text
https://github.com/PEMILIK_GITHUB/tiramsehat-release/releases/latest/download/TiramSehat.apk
```

**Hasil yang diharapkan** adalah unduhan `TiramSehat.apk`. Pertahankan ejaan dan huruf besar-kecil nama berkas pada setiap rilis agar [tautan unduhan terbaru](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) tetap berfungsi.

## 3. Siapkan Firebase Hosting

1. Buka [Firebase Console](https://console.firebase.google.com/) dan buat proyek khusus halaman demo. Pilih paket Spark dan catat **Project ID**. Nama tampilan proyek bisa berbeda dari ID.
2. Pasang [Node.js versi LTS](https://nodejs.org/) jika belum tersedia. Buka PowerShell baru, lalu jalankan perintah berikut untuk [memasang Firebase CLI](https://firebase.google.com/docs/cli) dan masuk dengan akun pemilik proyek.

```powershell
npm.cmd install -g firebase-tools
firebase.cmd login
firebase.cmd projects:list
```

Pastikan Project ID muncul dalam daftar. Buat folder khusus di direktori pengguna Windows agar file situs terpisah dari proyek Flutter.

```powershell
New-Item -ItemType Directory -Path "$HOME\TiramSehat-Hosting"
Set-Location "$HOME\TiramSehat-Hosting"
firebase.cmd init hosting
```

Gunakan pilihan berikut saat diminta. Jika folder tersebut sudah berisi situs yang pernah dikonfigurasi, cukup masuk ke foldernya dan periksa `.firebaserc` serta `firebase.json` sebelum melanjutkan.

| Pertanyaan CLI | Pilihan |
| --- | --- |
| Proyek Firebase | **Use an existing project**, lalu pilih Project ID demo |
| Jenis hosting, jika ditanya | **Hosting** untuk situs statis |
| Public directory | `public` |
| Configure as a single-page app? | **No** |
| Automatic builds and deploys with GitHub? | **No** |
| Overwrite index.html? | **No** jika sudah ada halaman buatan tim |

## 4. Buat halaman unduhan

Buka `$HOME\TiramSehat-Hosting\public\index.html` di editor. Ganti halaman bawaan Firebase dengan HTML berikut. **Ganti `PEMILIK_GITHUB` di atribut `href`** sesuai tautan yang sudah diuji pada langkah 2.

```html
<!doctype html>
<html lang="id">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Unduh TiramSehat untuk Android</title>
  <style>
    body { margin: 0; background: #f4f8ef; color: #183b2d; font: 1rem/1.6 system-ui, sans-serif; }
    main { max-width: 30rem; margin: 8vh auto; padding: 1.5rem; }
    h1 { font-size: clamp(2rem, 9vw, 3rem); margin: 0; }
    h2 { font-size: 1.2rem; margin-top: 2rem; }
    a { display: block; padding: 1rem; border-radius: .8rem; background: #136444;
        color: white; text-align: center; font-weight: 700; text-decoration: none; }
    a:hover, a:focus-visible { background: #0b4930; }
    ol { padding-left: 1.3rem; }
  </style>
</head>
<body>
  <main>
    <small>DEMO DAY · BUMDes Margomulyo</small>
    <h1>TiramSehat</h1>
    <p>Periksa kesehatan baglog jamur tiram dan catat hasil panen dari ponsel.</p>
    <a href="https://github.com/PEMILIK_GITHUB/tiramsehat-release/releases/latest/download/TiramSehat.apk">Unduh APK Android</a>
    <p>Untuk Android 8.0 ke atas. Unduhan tersedia melalui GitHub.</p>
    <h2>Cara memasang</h2>
    <ol>
      <li>Ketuk tombol unduh, lalu buka TiramSehat.apk dari folder Unduhan.</li>
      <li>Jika diminta, periksa sumber unduhan dan izinkan pemasangan dari browser yang digunakan.</li>
      <li>Ketuk Pasang. Setelah selesai, cabut kembali izin pemasangan dari browser.</li>
      <li>Buka TiramSehat dan minta akun demo kepada tim di stan.</li>
    </ol>
  </main>
</body>
</html>
```

## 5. Uji dan publikasikan halaman

Di folder `TiramSehat-Hosting`, jalankan [emulator Hosting](https://firebase.google.com/docs/hosting/test-preview-deploy).

```powershell
firebase.cmd emulators:start --only hosting
```

Buka URL lokal yang muncul di terminal. Pastikan tombol mengunduh APK yang benar. Hentikan emulator dengan **Ctrl+C**.

Periksa kembali Project ID di `.firebaserc` dan isi folder `public`. Perintah deploy berikut akan memperbarui situs aktif proyek terpilih.

```powershell
Get-Content .\.firebaserc
Get-ChildItem .\public -Recurse -Force
firebase.cmd deploy --only hosting
```

Salin **Hosting URL** dari hasil [deploy Firebase](https://firebase.google.com/docs/hosting/quickstart), misalnya `https://ID-PROYEK.web.app`. Gunakan URL yang benar-benar diberikan CLI.

## 6. Buat dan uji QR Code

1. Buka **Hosting URL** di Chrome komputer. Hindari alamat `localhost` dan tautan unduhan sementara setelah pengalihan GitHub.
2. Pilih **⋮ → Transmisikan, simpan, dan bagikan → Buat kode QR → Download** sesuai [panduan Chrome](https://support.google.com/chrome/answer/10051760?hl=id).
3. Tempel gambar QR pada poster atau slide. Cantumkan juga Hosting URL di bawahnya sebagai cadangan.

### Pemeriksaan sebelum mencetak poster

- [ ] Pindai QR dari HP Android lain dengan data seluler dan tanpa login GitHub.
- [ ] Pastikan halaman terbuka, tombol mengunduh APK, dan aplikasi bisa dipasang.
- [ ] Coba akun demo, pilih kumbung, izinkan kamera, lalu uji pemindaian dan riwayat.
- [ ] Pastikan tidak ada data pribadi atau PIN yang tampil di halaman publik.
- [ ] Siapkan HP tim dengan aplikasi terpasang jika jaringan atau kebijakan perangkat penguji menghambat instalasi.

## 7. Perbarui aplikasi tanpa mengganti QR Code

Untuk pembaruan ikon **TiramSehat 1.0.1**, versi di `pubspec.yaml` sudah dinaikkan menjadi `1.0.1+2`. Jika APK baru sudah siap di `build\TiramSehat.apk`, langsung ke bagian **Unggah ke GitHub**.

### Build ulang dari kode sumber

Untuk rilis berikutnya, naikkan versi dan nomor build di `pubspec.yaml`, misalnya menjadi `1.0.2+3`. Pertahankan application ID dan kunci penandatanganan yang sama dengan APK sebelumnya. Jika masih memakai kunci debug, gunakan komputer dan akun Windows yang sama selama kunci tersebut belum diganti.

Jalankan dari folder Flutter yang berisi `pubspec.yaml`.

```powershell
flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw "Build gagal. Jangan unggah APK lama." }
Copy-Item .\build\app\outputs\flutter-apk\app-release.apk .\build\TiramSehat.apk -Force
Get-FileHash .\build\TiramSehat.apk -Algorithm SHA256
```

### Unggah ke GitHub

1. Pasang APK baru di atas versi lama pada HP tim. Pastikan Android menawarkan pembaruan, data tetap tersedia, dan ikon jamur serta nama **TiramSehat** tampil di daftar aplikasi.
2. Buka [rilis baru di Xskyis/tiramsehat-release](https://github.com/Xskyis/tiramsehat-release/releases/new). Untuk pembaruan ikon, buat tag `v1.0.1` dan isi judul **TiramSehat 1.0.1**. Gunakan tag baru untuk setiap versi.
3. Lampirkan `build\TiramSehat.apk` dengan nama persis **TiramSehat.apk**. Biarkan **Set as a pre-release** tidak dicentang, pilih **Set as latest release**, lalu **Publish release**. Pertahankan rilis lama sebagai cadangan.
4. Pindai QR lama atau buka [halaman unduhan](https://tiramsehat-demo.web.app/) di jendela samaran. Tombolnya mengarah ke [APK rilis terbaru](https://github.com/Xskyis/tiramsehat-release/releases/latest/download/TiramSehat.apk). Bandingkan SHA-256 unduhan dengan hasil build jika ingin memastikan berkasnya sama.

**Jika hanya APK yang berubah, selesai di sini.** Pengguna lama perlu mengunduh dan memasang pembaruan secara manual. URL halaman dan QR Code tetap sama.

### Jika isi halaman unduhan juga berubah

Setelah menyimpan perubahan di `public\index.html`, jalankan perintah berikut dari folder situs. Tidak perlu mengulangi `firebase init`.

```powershell
Set-Location "$HOME\TiramSehat-Hosting"
firebase.cmd deploy --only hosting --project tiramsehat-demo
```

## Pemecahan masalah

| Gejala | Yang perlu diperiksa |
| --- | --- |
| Tombol menghasilkan 404 atau meminta login GitHub | Periksa visibilitas repo rilis, nama pemilik, label **Latest**, dan nama aset persis `TiramSehat.apk`. |
| Halaman bawaan Firebase masih muncul | Cek Project ID, pastikan `hosting.public` di `firebase.json` bernilai `public`, lalu deploy ulang dari folder situs setelah menyimpan HTML. |
| Android menolak pembaruan | Periksa kunci penandatanganan, application ID, dan nomor build. Jika perangkat dikelola institusi atau muncul peringatan keamanan, gunakan HP demo tim. |
| Ikon Flutter masih muncul | Cek versi di Info aplikasi. Jika sudah 1.0.1, periksa ikon di daftar aplikasi, hapus hanya pintasan lama di layar utama, lalu tambahkan lagi. Jangan hapus data aplikasi. |
| Aplikasi terbuka tetapi login gagal | Periksa koneksi, akun demo, dan layanan AlwaysData. Jika URL API yang dikemas keliru, perbaiki konfigurasi lalu buat APK baru. |
