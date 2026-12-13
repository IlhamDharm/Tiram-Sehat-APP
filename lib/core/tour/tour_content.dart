import 'package:flutter/material.dart';
import '../auth/auth_session.dart';
import '../theme/tokens.dart';
import 'tour_step.dart';

/// Kumpulan copywriting & definisi langkah Feature Tour terpusat.
///
/// Membedakan panduan untuk role [UserRole.pengelola] dan [UserRole.petani]
/// sekaligus menyediakan tour kontekstual untuk fitur yang tidak langsung
/// terlihat di Beranda.
class TourContent {
  TourContent._();

  /// Tour utama di Beranda (ringkas 5 langkah inti per role).
  static List<TourStep> buildHomeSteps({
    required UserRole role,
    required GlobalKey kumbungKey,
    required GlobalKey profileKey,
    required GlobalKey primaryIncomeKey,
    required GlobalKey baglogAturKey,
    required GlobalKey selfCheckKey,
    required GlobalKey scanFabKey,
  }) {
    if (role.isPengelola) {
      return [
        TourStep(
          id: 'home_pengelola_kumbung',
          targetKey: kumbungKey,
          title: 'Kelola & Pindah Kumbung',
          description:
              'Ketuk di sini untuk berpindah antar kumbung, menambah kumbung baru, atau memperbarui data kumbung Anda.',
          icon: Icons.home_work_rounded,
          borderRadius: 16,
          highlightPadding: const EdgeInsets.all(5),
          tooltipAlignment: TourTooltipAlignment.below,
        ),
        TourStep(
          id: 'home_pengelola_profile',
          targetKey: profileKey,
          title: 'Profil & Kelola Akun Petani',
          description:
              'Buka menu profil untuk mengelola akun petani binaan, mengganti PIN, atau memutar ulang panduan aplikasi kapan saja.',
          icon: Icons.admin_panel_settings_rounded,
          shape: TourHighlightShape.circle,
          highlightPadding: const EdgeInsets.all(6),
          tooltipAlignment: TourTooltipAlignment.below,
        ),
        TourStep(
          id: 'home_pengelola_income',
          targetKey: primaryIncomeKey,
          title: 'Ringkasan Pendapatan Panen',
          description:
              'Pantau estimasi pendapatan panen, total berat petik, dan harga jual rata-rata dari kumbung yang Anda kelola.',
          icon: Icons.payments_outlined,
          borderRadius: AppRadius.card,
        ),
        TourStep(
          id: 'home_pengelola_baglog_atur',
          targetKey: baglogAturKey,
          title: 'Atur Stok Awal Baglog',
          description:
              'Ketuk "Atur" untuk mengisi total awal baglog kumbung agar rasio kesehatan dan status afkir terhitung akurat.',
          icon: Icons.inventory_2_outlined,
          borderRadius: AppRadius.pill,
          highlightPadding: const EdgeInsets.all(6),
        ),
        TourStep(
          id: 'home_pengelola_scan_nav',
          targetKey: scanFabKey,
          title: 'Scan Baglog & Menu Utama',
          description:
              'Gunakan tombol kamera ini untuk deteksi penyakit instan, serta bilah bawah untuk membuka Transaksi, Laporan, dan Riwayat.',
          icon: Icons.photo_camera_rounded,
          shape: TourHighlightShape.circle,
          highlightPadding: const EdgeInsets.all(8),
          tooltipAlignment: TourTooltipAlignment.above,
        ),
      ];
    }

    return [
      TourStep(
        id: 'home_petani_kumbung',
        targetKey: kumbungKey,
        title: 'Pindah Kumbung Tugas',
        description:
            'Ketuk di sini untuk berpindah ke kumbung lain yang ditugaskan oleh Pengelola kepada Anda.',
        icon: Icons.home_work_rounded,
        borderRadius: 16,
        highlightPadding: const EdgeInsets.all(5),
        tooltipAlignment: TourTooltipAlignment.below,
      ),
      TourStep(
        id: 'home_petani_profile',
        targetKey: profileKey,
        title: 'Profil & Pengaturan Akun',
        description:
            'Ketuk ikon profil untuk melihat ID Petani Anda, mengganti PIN keamanan, atau mengulang panduan aplikasi.',
        icon: Icons.person_rounded,
        shape: TourHighlightShape.circle,
        highlightPadding: const EdgeInsets.all(6),
        tooltipAlignment: TourTooltipAlignment.below,
      ),
      TourStep(
        id: 'home_petani_income',
        targetKey: primaryIncomeKey,
        title: 'Pantau Hasil Panen Kumbung',
        description:
            'Lihat estimasi pendapatan, berat panen terakhir, dan harga jual rata-rata kumbung Anda secara transparan.',
        icon: Icons.payments_outlined,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'home_petani_self_check',
        targetKey: selfCheckKey,
        title: 'Target Cek Mandiri Harian',
        description:
            'Pantau progres pengecekan baglog harian Anda dan ketuk "Mulai Scan Kumbung" untuk langsung memeriksa.',
        icon: Icons.checklist_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'home_petani_scan_nav',
        targetKey: scanFabKey,
        title: 'Tombol Scan & Menu Bawah',
        description:
            'Ketuk tombol kamera kapan saja untuk memindai baglog, atau buka Transaksi, Laporan, dan Riwayat dari bilah bawah.',
        icon: Icons.photo_camera_rounded,
        shape: TourHighlightShape.circle,
        highlightPadding: const EdgeInsets.all(8),
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Transaksi: Form Catat Panen & Penjualan (khusus Pengelola).
  static List<TourStep> buildHarvestFormSteps({
    required GlobalKey tabsKey,
    required GlobalKey dateWeightKey,
    required GlobalKey priceEstimateKey,
    required GlobalKey saveButtonKey,
  }) {
    return [
      TourStep(
        id: 'harvest_form_tabs',
        targetKey: tabsKey,
        title: 'Catat Panen, Penjualan & Riwayat Kas',
        description:
            'Gunakan tab ini untuk berpindah antara input berat panen (Kg), distribusi penjualan ke tiap pembeli, dan riwayat kas.',
        icon: Icons.menu_book_rounded,
        borderRadius: AppRadius.pill,
      ),
      TourStep(
        id: 'harvest_form_weight',
        targetKey: dateWeightKey,
        title: 'Isi Berat Jamur Dipanen',
        description:
            'Masukkan total berat jamur segar (Kg) hasil petik. Stok ini nantinya dibagikan saat pencatatan di tab Penjualan.',
        icon: Icons.scale_rounded,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'harvest_form_price_estimate',
        targetKey: priceEstimateKey,
        title: 'Catatan & Monitoring Stok Siap Jual',
        description:
            'Pantau sisa stok hasil panen yang siap dijual ke pembeli (Tengkulak, SPPG, Pasar, dll.) dan tambahkan catatan panen bila perlu.',
        icon: Icons.inventory_2_outlined,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'harvest_form_save',
        targetKey: saveButtonKey,
        title: 'Simpan Hasil Panen (Bisa Offline)',
        description:
            'Ketuk untuk menyimpan stok panen harian lalu lanjutkan ke tab Penjualan untuk membagi penjualan ke pembeli.',
        icon: Icons.save_rounded,
        borderRadius: AppRadius.button,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Buku Panen: Sub-tab Riwayat & Kas (dibedakan Pengelola vs Petani).
  static List<TourStep> buildHarvestHistorySteps({
    required UserRole role,
    required GlobalKey readOnlyBannerKey,
    required GlobalKey summaryKey,
    required GlobalKey sortButtonKey,
  }) {
    return [
      if (role.isPetani)
        TourStep(
          id: 'harvest_history_readonly',
          targetKey: readOnlyBannerKey,
          title: 'Mode Lihat Saja (Petani)',
          description:
              'Anda dapat memantau seluruh riwayat panen dan penjualan kumbung secara transparan. Input panen baru dilakukan oleh Pengelola.',
          icon: Icons.visibility_outlined,
          borderRadius: 16,
          tooltipAlignment: TourTooltipAlignment.below,
        ),
      TourStep(
        id: 'harvest_history_summary',
        targetKey: summaryKey,
        title: 'Ringkasan Total Panen & Kas',
        description:
            'Pantau akumulasi berat panen (Kg) serta total pemasukan penjualan yang tercatat di kumbung aktif.',
        icon: Icons.account_balance_wallet_outlined,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'harvest_history_sort',
        targetKey: sortButtonKey,
        title: 'Urutkan Catatan Riwayat',
        description:
            'Ketuk tombol ini untuk menyusun daftar transaksi berdasarkan tanggal terbaru, omzet terbesar, atau bobot terbanyak.',
        icon: Icons.swap_vert_rounded,
        borderRadius: AppRadius.pill,
      ),
    ];
  }

  /// Tour Kamera Scan Viewfinder (semua role, dipicu setelah kamera siap).
  static List<TourStep> buildScanViewfinderSteps({
    required GlobalKey distancePillKey,
    required GlobalKey flashButtonKey,
    required GlobalKey macroButtonKey,
    required GlobalKey shutterGalleryKey,
  }) {
    return [
      TourStep(
        id: 'scan_distance',
        targetKey: distancePillKey,
        title: 'Jaga Jarak 15–30 cm',
        description:
            'Arahkan kamera tepat ke satu mulut atau permukaan baglog dalam jarak optimal agar deteksi penyakit lebih akurat.',
        icon: Icons.straighten_rounded,
        borderRadius: AppRadius.pill,
        tooltipAlignment: TourTooltipAlignment.below,
      ),
      TourStep(
        id: 'scan_flash',
        targetKey: flashButtonKey,
        title: 'Senter untuk Kumbung Redup',
        description:
            'Nyalakan senter saat memindai di dalam kumbung yang gelap agar bercak kontaminasi terlihat jelas tanpa bayangan.',
        icon: Icons.flashlight_on_rounded,
        shape: TourHighlightShape.circle,
        tooltipAlignment: TourTooltipAlignment.below,
      ),
      TourStep(
        id: 'scan_macro',
        targetKey: macroButtonKey,
        title: 'Mode Makro (Zoom 2x)',
        description:
            'Aktifkan mode Makro untuk memperbesar detail bercak kecil atau spora jamur pada cincin baglog.',
        icon: Icons.center_focus_strong_rounded,
        borderRadius: 16,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
      TourStep(
        id: 'scan_shutter_gallery',
        targetKey: shutterGalleryKey,
        title: 'Jepret Instan atau Pilih Galeri',
        description:
            'Ketuk tombol utama untuk mendeteksi baglog secara instan on-device, atau pilih foto dari Galeri di sisi kanan.',
        icon: Icons.photo_camera_rounded,
        borderRadius: AppRadius.card,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Hasil Scan Baglog (semua role, saat hasil baglog valid muncul).
  static List<TourStep> buildScanResultSteps({
    required GlobalKey diagnosisHeaderKey,
    required GlobalKey mitigationKey,
    required GlobalKey locationFormKey,
    required GlobalKey saveButtonKey,
  }) {
    return [
      TourStep(
        id: 'scan_result_header',
        targetKey: diagnosisHeaderKey,
        title: 'Hasil Diagnosis & Keyakinan AI',
        description:
            'Lihat nama kondisi baglog yang terdeteksi beserta tingkat keyakinan dan probabilitas kelas dari model AI.',
        icon: Icons.psychology_alt_rounded,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'scan_result_sop',
        targetKey: mitigationKey,
        title: 'Panduan Penanganan (SOP)',
        description:
            'Ikuti langkah penanganan cepat di lapangan agar baglog yang terinfeksi segera ditangani sebelum menular ke rak lain.',
        icon: Icons.medical_services_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'scan_result_location',
        targetKey: locationFormKey,
        title: 'Wajib Isi Lokasi Baglog',
        description:
            'Isi nomor Rak, huruf Baris, dan nomor Kolom agar lokasi baglog ini mudah dilacak kembali di Riwayat.',
        icon: Icons.my_location_rounded,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'scan_result_save',
        targetKey: saveButtonKey,
        title: 'Simpan ke Riwayat Scan',
        description:
            'Ketuk tombol ini untuk menyimpan hasil deteksi ke riwayat kumbung dan memperbarui progres pengecekan harian.',
        icon: Icons.bookmark_add_rounded,
        borderRadius: AppRadius.button,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Tab Evaluasi & Laporan (dibedakan Pengelola vs Petani).
  static List<TourStep> buildReportSteps({
    required UserRole role,
    required GlobalKey periodTabsKey,
    required GlobalKey navigatorKey,
    required GlobalKey efficiencyKey,
    required GlobalKey footerActionKey,
  }) {
    return [
      TourStep(
        id: 'report_tabs',
        targetKey: periodTabsKey,
        title: 'Pilih Periode Laporan',
        description:
            'Lihat evaluasi panen dan performa finansial kumbung berdasarkan rentang Minggu Ini, Bulan Ini, atau Tahun Ini.',
        icon: Icons.bar_chart_rounded,
        borderRadius: AppRadius.pill,
      ),
      TourStep(
        id: 'report_navigator',
        targetKey: navigatorKey,
        title: 'Telusuri Periode Sebelumnya',
        description:
            'Ketuk panah kiri atau kanan untuk membandingkan data panen dari pekan, bulan, maupun tahun sebelumnya.',
        icon: Icons.calendar_today_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'report_efficiency',
        targetKey: efficiencyKey,
        title: 'Efisiensi & Grafik Tren Panen',
        description:
            'Pantau persentase baglog sehat produktif dan grafik tren hasil petik untuk menilai kesehatan siklus kumbung.',
        icon: Icons.insights_rounded,
        borderRadius: AppRadius.card,
      ),
      if (role.isPengelola)
        TourStep(
          id: 'report_export_pdf',
          targetKey: footerActionKey,
          title: 'Unduh Laporan Resmi (PDF)',
          description:
              'Ekspor rekap laporan resmi BUMDes dalam format PDF untuk diarsipkan atau langsung dibagikan lewat WhatsApp.',
          icon: Icons.picture_as_pdf_rounded,
          borderRadius: AppRadius.button,
          tooltipAlignment: TourTooltipAlignment.above,
        )
      else
        TourStep(
          id: 'report_petani_readonly',
          targetKey: footerActionKey,
          title: 'Mode Lihat Saja (Petani)',
          description:
              'Anda dapat memantau seluruh metrik efisiensi dan tren produksi di sini. Ekspor laporan PDF resmi khusus tersedia untuk Pengelola.',
          icon: Icons.visibility_outlined,
          borderRadius: 16,
          tooltipAlignment: TourTooltipAlignment.above,
        ),
    ];
  }

  /// Tour Tab Riwayat Deteksi Baglog (semua role).
  static List<TourStep> buildHistorySteps({
    required GlobalKey searchKey,
    required GlobalKey filterChipsKey,
    required GlobalKey syncButtonKey,
    required GlobalKey manualCardKey,
  }) {
    return [
      TourStep(
        id: 'history_search',
        targetKey: searchKey,
        title: 'Cari & Filter Tanggal',
        description:
            'Cari temuan berdasarkan kode rak, nama diagnosis, atau ketuk ikon kalender di kanan untuk menyaring tanggal inspeksi.',
        icon: Icons.search_rounded,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'history_filters',
        targetKey: filterChipsKey,
        title: 'Saring Status Tindakan',
        description:
            'Ketuk chip filter untuk memfokuskan daftar pada baglog yang perlu tindakan penanganan atau harus segera dibuang.',
        icon: Icons.filter_list_rounded,
        borderRadius: AppRadius.pill,
      ),
      TourStep(
        id: 'history_sync',
        targetKey: syncButtonKey,
        title: 'Sinkronkan Riwayat Server',
        description:
            'Ketuk tombol muat ulang untuk menyinkronkan catatan scan terbaru antara perangkat Anda dan server kumbung.',
        icon: Icons.refresh_rounded,
        borderRadius: 16,
      ),
      TourStep(
        id: 'history_manual_entry',
        targetKey: manualCardKey,
        title: 'Inspeksi Manual Tanpa Kamera',
        description:
            'Temukan gejala secara langsung di rak? Ketuk kartu ini untuk mencatat hasil inspeksi manual tanpa memotret.',
        icon: Icons.add_photo_alternate_outlined,
        borderRadius: AppRadius.card,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Halaman Detail Riwayat (kontekstual saat pengguna membuka detail).
  static List<TourStep> buildHistoryDetailSteps({
    required GlobalKey photoKey,
    required GlobalKey infoGridKey,
    required GlobalKey sopKey,
    required GlobalKey actionButtonKey,
  }) {
    return [
      TourStep(
        id: 'history_detail_photo',
        targetKey: photoKey,
        title: 'Dokumentasi Foto Baglog',
        description:
            'Ketuk foto baglog untuk memperbesar gambar dan memeriksa detail bercak kontaminasi dengan lebih jelas.',
        icon: Icons.zoom_in_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'history_detail_info',
        targetKey: infoGridKey,
        title: 'Lokasi Kumbung & Akurasi',
        description:
            'Cek kode lokasi Rak-Baris-Kolom baglog serta tingkat akurasi diagnosis atau metode pencatatannya.',
        icon: Icons.inventory_2_outlined,
        borderRadius: AppRadius.tile,
      ),
      TourStep(
        id: 'history_detail_sop',
        targetKey: sopKey,
        title: 'Panduan Tindakan Penanganan',
        description:
            'Ikuti urutan langkah SOP ini saat melakukan karantina, pengobatan, atau pemusnahan baglog di lapangan.',
        icon: Icons.medical_services_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'history_detail_action',
        targetKey: actionButtonKey,
        title: 'Konfirmasi Tindakan Selesai',
        description:
            'Ketuk tombol ini setelah penanganan atau pembuangan selesai dilakukan agar status siklus baglog di Beranda otomatis terbarui.',
        icon: Icons.check_circle_outline_rounded,
        borderRadius: AppRadius.button,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Form Inspeksi Manual Baglog (kontekstual saat halaman dibuka).
  static List<TourStep> buildManualInspectionSteps({
    required GlobalKey locationKey,
    required GlobalKey diagnosisKey,
    required GlobalKey saveButtonKey,
  }) {
    return [
      TourStep(
        id: 'manual_location',
        targetKey: locationKey,
        title: 'Isi Kode Lokasi Baglog',
        description:
            'Masukkan nomor Rak, huruf Baris (A–Z), dan nomor Kolom untuk menandai letak baglog secara presisi.',
        icon: Icons.my_location_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'manual_diagnosis',
        targetKey: diagnosisKey,
        title: 'Pilih Gejala & Keparahan',
        description:
            'Pilih penyakit yang terlihat di lapangan agar panduan SOP terisi otomatis, atau pilih "Lainnya" untuk mengisi manual.',
        icon: Icons.biotech_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'manual_save',
        targetKey: saveButtonKey,
        title: 'Simpan Inspeksi Manual',
        description:
            'Ketuk untuk mencatat temuan manual ke riwayat deteksi dan memperbarui statistik kesehatan kumbung.',
        icon: Icons.save_rounded,
        borderRadius: AppRadius.button,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }

  /// Tour Kelola Akun Petani (khusus role Pengelola).
  static List<TourStep> buildManageFarmersSteps({
    required GlobalKey firstCardKey,
    required GlobalKey cardActionsKey,
    required GlobalKey addFabKey,
  }) {
    return [
      TourStep(
        id: 'manage_farmers_card',
        targetKey: firstCardKey,
        title: 'Daftar Petani & Kumbung Tugas',
        description:
            'Pantau status aktif masing-masing akun petani beserta kumbung yang boleh mereka akses dari daftar ini.',
        icon: Icons.groups_rounded,
        borderRadius: AppRadius.card,
      ),
      TourStep(
        id: 'manage_farmers_actions',
        targetKey: cardActionsKey,
        title: 'Edit atau Nonaktifkan Akun',
        description:
            'Ketuk Edit untuk mengubah penugasan kumbung dan PIN petani, atau Nonaktifkan bila akses petani ingin dijeda.',
        icon: Icons.edit_outlined,
        borderRadius: 14,
      ),
      TourStep(
        id: 'manage_farmers_add',
        targetKey: addFabKey,
        title: 'Tambah / Tautkan Petani Baru',
        description:
            'Ketuk tombol ini untuk mendaftarkan akun petani baru dan langsung menugaskannya ke kumbung yang Anda kelola.',
        icon: Icons.person_add_alt_1_rounded,
        borderRadius: AppRadius.pill,
        tooltipAlignment: TourTooltipAlignment.above,
      ),
    ];
  }
}
