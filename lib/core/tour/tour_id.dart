/// Identitas unik untuk setiap sesi Feature Tour / Interactive Walkthrough.
///
/// Tour utama (`homeOverview`) tampil saat pertama kali masuk Beranda.
/// Tour lainnya dipicu secara kontekstual (on-demand) ketika pengguna pertama
/// kali membuka fitur/halaman yang tidak langsung terlihat di Beranda.
enum TourId {
  homeOverview('home_overview'),
  harvestForm('harvest_form'),
  harvestHistory('harvest_history'),
  scanViewfinder('scan_viewfinder'),
  scanResult('scan_result'),
  reportOverview('report_overview'),
  historyOverview('history_overview'),
  historyDetail('history_detail'),
  manualInspection('manual_inspection'),
  manageFarmers('manage_farmers');

  final String storageKey;
  const TourId(this.storageKey);
}
