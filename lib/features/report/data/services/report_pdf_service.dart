import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/format/format_helper.dart';
import '../../../harvest/domain/models/harvest_entry.dart';
import '../../presentation/providers/report_provider.dart';

class KumbungPdfRecap {
  final String kumbungName;
  final String kumbungCode;
  final List<HarvestEntry> entries;
  final double totalKg;
  final int totalIncome;

  const KumbungPdfRecap({
    required this.kumbungName,
    required this.kumbungCode,
    required this.entries,
    required this.totalKg,
    required this.totalIncome,
  });
}

class PdfHarvestRow {
  final String kumbungLabel;
  final HarvestEntry entry;

  const PdfHarvestRow({
    required this.kumbungLabel,
    required this.entry,
  });
}

class ReportPdfService {
  /// Warna tema dokumen PDF (selaras dengan identitas TiramSehat)
  static final _primaryColor = PdfColor.fromHex('#1B4332');
  static final _secondaryColor = PdfColor.fromHex('#2D6A4F');
  static final _accentColor = PdfColor.fromHex('#40916C');
  static final _lightBgColor = PdfColor.fromHex('#F4FBF7');
  static final _borderGrey = PdfColor.fromHex('#D8E2DC');

  /// Menghasilkan dokumen PDF resmi untuk laporan Mingguan, Bulanan, atau Tahunan
  /// dengan dukungan mode per-kumbung maupun rekap gabungan semua kumbung.
  static Future<Uint8List> generateReportPdf({
    required String reportTitle,
    required String periode,
    required String deltaText,
    required double totalKg,
    required int totalIncome,
    required double avgPrice,
    required String managerName,
    required String kumbungLabel,
    required List<PdfHarvestRow> rows,
    List<KumbungPdfRecap>? kumbungRecaps,
    bool showKumbungColumn = false,
  }) async {
    final pdf = pw.Document();

    final fontRegular = await PdfGoogleFonts.plusJakartaSansRegular();
    final fontBold = await PdfGoogleFonts.plusJakartaSansBold();
    final fontSemiBold = await PdfGoogleFonts.plusJakartaSansSemiBold();

    final baseTheme = pw.ThemeData.withFont(
      base: fontRegular,
      bold: fontBold,
    );

    final hasRecapTable = kumbungRecaps != null && kumbungRecaps.isNotEmpty;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: baseTheme,
        build: (pw.Context context) {
          return [
            _buildHeader(fontBold, fontSemiBold, reportTitle),
            pw.SizedBox(height: 12),
            _buildMetaInfo(
              fontBold: fontBold,
              periode: periode,
              farmerName: managerName,
              kumbungName: kumbungLabel,
            ),
            pw.SizedBox(height: 16),
            _buildSummaryCards(
              fontBold: fontBold,
              totalKg: totalKg,
              totalIncome: totalIncome,
              avgPrice: avgPrice,
              deltaText: deltaText,
            ),
            if (hasRecapTable) ...[
              pw.SizedBox(height: 20),
              pw.Text(
                'REKAPITULASI PENDAPATAN PER KUMBUNG',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _primaryColor,
                ),
              ),
              pw.SizedBox(height: 6),
              _buildKumbungRecapTable(
                fontBold: fontBold,
                recaps: kumbungRecaps,
                grandTotalKg: totalKg,
                grandTotalIncome: totalIncome,
              ),
            ],
            pw.SizedBox(height: 20),
            pw.Text(
              'RINCIAN TRANSAKSI PANEN & PENJUALAN',
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: _primaryColor,
              ),
            ),
            pw.SizedBox(height: 6),
            _buildHarvestTable(
              fontBold: fontBold,
              rows: rows,
              totalKg: totalKg,
              totalIncome: totalIncome,
              showKumbungColumn: showKumbungColumn,
            ),
            pw.SizedBox(height: 30),
            _buildSignatureSection(fontBold, managerName),
          ];
        },
        footer: (pw.Context context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 10),
            child: pw.Text(
              'Halaman ${context.pageNumber} dari ${context.pagesCount} | Dicetak otomatis melalui Aplikasi TiramSehat',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Menghasilkan file PDF untuk Rekap Mingguan
  static Future<Uint8List> generateWeeklyReportPdf({
    required WeeklyReportSummary weekly,
    String farmerName = 'Pengelola Kumbung',
    String kumbungName = 'Kumbung Aktif',
  }) {
    return generateReportPdf(
      reportTitle: 'REKAPITULASI PANEN & KAS PEKANAN',
      periode: weekly.periodLabel,
      deltaText: '${weekly.deltaKgText} (${weekly.deltaPctText}) vs pekan lalu',
      totalKg: weekly.totalKg,
      totalIncome: weekly.totalIncome,
      avgPrice: weekly.avgPrice,
      managerName: farmerName,
      kumbungLabel: kumbungName,
      rows: weekly.entries
          .map((e) => PdfHarvestRow(kumbungLabel: kumbungName, entry: e))
          .toList(),
    );
  }

  /// Menghasilkan file PDF untuk Rekap Bulanan
  static Future<Uint8List> generateMonthlyReportPdf({
    required MonthlyReportSummary monthly,
    required List<HarvestEntry> entries,
    String farmerName = 'Pengelola Kumbung',
    String kumbungName = 'Kumbung Aktif',
  }) {
    return generateReportPdf(
      reportTitle: 'REKAPITULASI PANEN & KAS BULANAN',
      periode: '${monthly.monthName} ${monthly.year}',
      deltaText: '${monthly.deltaKgText} (${monthly.deltaPctText}) vs bulan lalu',
      totalKg: monthly.totalKg,
      totalIncome: monthly.totalIncome,
      avgPrice: monthly.avgPrice,
      managerName: farmerName,
      kumbungLabel: kumbungName,
      rows: entries
          .map((e) => PdfHarvestRow(kumbungLabel: kumbungName, entry: e))
          .toList(),
    );
  }

  /// Membagikan atau menyimpan dokumen PDF langsung ke penyimpanan perangkat / WhatsApp
  static Future<void> shareOrSavePdf({
    required Uint8List pdfBytes,
    required String filename,
  }) async {
    await Printing.sharePdf(
      bytes: pdfBytes,
      filename: filename,
    );
  }

  // --- KOMPONEN TATA LETAK PDF ---

  static pw.Widget _buildHeader(pw.Font fontBold, pw.Font fontSemiBold, String title) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'BUMDes MARGOMULYO',
                  style: pw.TextStyle(
                    font: fontBold,
                    fontSize: 16,
                    color: _primaryColor,
                    letterSpacing: 0.5,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'UNIT USAHA BUDIDAYA JAMUR TIRAM SEHAT',
                  style: pw.TextStyle(
                    font: fontSemiBold,
                    fontSize: 10,
                    color: _secondaryColor,
                  ),
                ),
              ],
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: pw.BoxDecoration(
                color: _lightBgColor,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(color: _accentColor, width: 0.8),
              ),
              child: pw.Text(
                title,
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 9,
                  color: _primaryColor,
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 1.5, color: _primaryColor),
      ],
    );
  }

  static pw.Widget _buildMetaInfo({
    required pw.Font fontBold,
    required String periode,
    required String farmerName,
    required String kumbungName,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                children: [
                  pw.Text('Periode Laporan: ', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
                  pw.Text(periode, style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: PdfColors.black)),
                ],
              ),
              pw.SizedBox(height: 3),
              pw.Row(
                children: [
                  pw.Text('Kumbung: ', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
                  pw.Text(kumbungName, style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: PdfColors.black)),
                ],
              ),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Row(
                children: [
                  pw.Text('Petani Pengelola: ', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
                  pw.Text(farmerName, style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: PdfColors.black)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildSummaryCards({
    required pw.Font fontBold,
    required double totalKg,
    required int totalIncome,
    required double avgPrice,
    required String deltaText,
  }) {
    return pw.Row(
      children: [
        _buildStatCard(
          fontBold: fontBold,
          label: 'TOTAL PANEN',
          value: FormatHelper.kg(totalKg),
          subtext: deltaText,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          fontBold: fontBold,
          label: 'TOTAL OMZET KAS',
          value: FormatHelper.rupiah(totalIncome),
          subtext: 'Penerimaan Penjualan',
          valueColor: _primaryColor,
        ),
        pw.SizedBox(width: 8),
        _buildStatCard(
          fontBold: fontBold,
          label: 'RATA-RATA HARGA',
          value: '${FormatHelper.rupiah(avgPrice.round())} /Kg',
          subtext: 'Rata-rata Harga Jual',
        ),
      ],
    );
  }

  static pw.Widget _buildStatCard({
    required pw.Font fontBold,
    required String label,
    required String value,
    required String subtext,
    PdfColor? valueColor,
  }) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: _lightBgColor,
          borderRadius: pw.BorderRadius.circular(6),
          border: pw.Border.all(color: _borderGrey, width: 0.8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                font: fontBold,
                fontSize: 14,
                color: valueColor ?? _primaryColor,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              subtext,
              style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _buildKumbungRecapTable({
    required pw.Font fontBold,
    required List<KumbungPdfRecap> recaps,
    required double grandTotalKg,
    required int grandTotalIncome,
  }) {
    final headers = ['No', 'Nama Kumbung', 'Kode', 'Total Panen', 'Total Kas', 'Kontribusi'];

    return pw.Table(
      border: pw.TableBorder.all(color: _borderGrey, width: 0.6),
      columnWidths: {
        0: const pw.FixedColumnWidth(26),
        1: const pw.FlexColumnWidth(2.4),
        2: const pw.FixedColumnWidth(46),
        3: const pw.FlexColumnWidth(1.3),
        4: const pw.FlexColumnWidth(1.6),
        5: const pw.FixedColumnWidth(62),
      },
      children: [
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _secondaryColor),
          children: headers.map((h) {
            final isLeft = h == 'Nama Kumbung';
            final isCenter = h == 'No' || h == 'Kode';
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: pw.Text(
                h,
                textAlign: isLeft
                    ? pw.TextAlign.left
                    : (isCenter ? pw.TextAlign.center : pw.TextAlign.right),
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 8.5,
                  color: PdfColors.white,
                ),
              ),
            );
          }).toList(),
        ),
        ...recaps.asMap().entries.map((item) {
          final index = item.key + 1;
          final r = item.value;
          final isEven = item.key % 2 == 0;
          final pct = grandTotalIncome > 0
              ? (r.totalIncome / grandTotalIncome * 100)
              : 0.0;
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: isEven ? PdfColors.white : _lightBgColor,
            ),
            children: [
              _cell('$index', align: pw.TextAlign.center),
              _cell(r.kumbungName, fontBold: fontBold),
              _cell(r.kumbungCode, align: pw.TextAlign.center),
              _cell(FormatHelper.kg(r.totalKg), align: pw.TextAlign.right),
              _cell(FormatHelper.rupiah(r.totalIncome), fontBold: fontBold, align: pw.TextAlign.right),
              _cell('${pct.toStringAsFixed(1)}%', align: pw.TextAlign.right),
            ],
          );
        }),
        pw.TableRow(
          decoration: pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            _cell(''),
            _cell('TOTAL SEMUA KUMBUNG', fontBold: fontBold),
            _cell('-'),
            _cell(FormatHelper.kg(grandTotalKg), fontBold: fontBold, align: pw.TextAlign.right),
            _cell(FormatHelper.rupiah(grandTotalIncome), fontBold: fontBold, align: pw.TextAlign.right),
            _cell('100%', fontBold: fontBold, align: pw.TextAlign.right),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildHarvestTable({
    required pw.Font fontBold,
    required List<PdfHarvestRow> rows,
    required double totalKg,
    required int totalIncome,
    bool showKumbungColumn = false,
  }) {
    if (rows.isEmpty) {
      return pw.Container(
        padding: const pw.EdgeInsets.all(20),
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: _borderGrey),
          borderRadius: pw.BorderRadius.circular(6),
        ),
        child: pw.Text(
          'Belum ada transaksi panen yang tercatat pada periode ini.',
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
        ),
      );
    }

    final headers = showKumbungColumn
        ? ['No', 'Kumbung', 'Waktu Petik', 'Bobot (Kg)', 'Harga /Kg', 'Total Kas', 'Catatan']
        : ['No', 'Waktu Petik', 'Bobot (Kg)', 'Harga /Kg', 'Total Kas', 'Catatan'];

    final columnWidths = showKumbungColumn
        ? <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(24),
            1: const pw.FlexColumnWidth(1.5),
            2: const pw.FlexColumnWidth(1.9),
            3: const pw.FlexColumnWidth(1.1),
            4: const pw.FlexColumnWidth(1.3),
            5: const pw.FlexColumnWidth(1.5),
            6: const pw.FlexColumnWidth(1.6),
          }
        : <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(28),
            1: const pw.FlexColumnWidth(2.2),
            2: const pw.FlexColumnWidth(1.2),
            3: const pw.FlexColumnWidth(1.4),
            4: const pw.FlexColumnWidth(1.6),
            5: const pw.FlexColumnWidth(2.0),
          };

    return pw.Table(
      border: pw.TableBorder.all(color: _borderGrey, width: 0.6),
      columnWidths: columnWidths,
      children: [
        // Header
        pw.TableRow(
          decoration: pw.BoxDecoration(color: _primaryColor),
          children: headers.map((h) {
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: pw.Text(
                h,
                textAlign: (h == 'No' || h == 'Kumbung' || h == 'Waktu Petik' || h == 'Catatan')
                    ? pw.TextAlign.left
                    : pw.TextAlign.right,
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 8.5,
                  color: PdfColors.white,
                ),
              ),
            );
          }).toList(),
        ),
        // Data Rows
        ...rows.asMap().entries.map((item) {
          final index = item.key + 1;
          final row = item.value;
          final entry = row.entry;
          final isEven = item.key % 2 == 0;
          final noteParts = <String>[
            if (entry.isHarvestRecord)
              'Panen (Stok)'
            else if (entry.buyer != null && entry.buyer!.isNotEmpty)
              'Pembeli: ${entry.buyer}',
            if (entry.note != null && entry.note!.trim().isNotEmpty)
              entry.note!.trim(),
          ];
          return pw.TableRow(
            decoration: pw.BoxDecoration(
              color: isEven ? PdfColors.white : _lightBgColor,
            ),
            children: [
              _cell('$index', align: pw.TextAlign.center),
              if (showKumbungColumn) _cell(row.kumbungLabel),
              _cell(entry.date),
              _cell(FormatHelper.kg(entry.weightKg), align: pw.TextAlign.right),
              _cell(
                entry.isHarvestRecord
                    ? 'Stok'
                    : FormatHelper.rupiah(entry.pricePerKg),
                align: pw.TextAlign.right,
              ),
              _cell(
                entry.isHarvestRecord ? '-' : FormatHelper.rupiah(entry.grossIncome),
                fontBold: fontBold,
                align: pw.TextAlign.right,
              ),
              _cell(noteParts.isEmpty ? '-' : noteParts.join(' • ')),
            ],
          );
        }),
        // Total Footer Row
        pw.TableRow(
          decoration: pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            _cell(''),
            if (showKumbungColumn) _cell(''),
            _cell('TOTAL AKUMULASI', fontBold: fontBold),
            _cell(FormatHelper.kg(totalKg), fontBold: fontBold, align: pw.TextAlign.right),
            _cell(''),
            _cell(FormatHelper.rupiah(totalIncome), fontBold: fontBold, align: pw.TextAlign.right),
            _cell(''),
          ],
        ),
      ],
    );
  }

  static pw.Widget _cell(
    String text, {
    pw.Font? fontBold,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          font: fontBold,
          fontSize: 8.5,
          color: PdfColors.black,
        ),
      ),
    );
  }

  static pw.Widget _buildSignatureSection(pw.Font fontBold, String farmerName) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text('Pengelola Kumbung,', style: const pw.TextStyle(fontSize: 9)),
            pw.SizedBox(height: 45),
            pw.Row(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.Text('(', style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
                pw.SizedBox(width: 125),
                pw.Text(')', style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
              ],
            ),
          ],
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text('Mengetahui,\nKetua Unit BUMDes Margomulyo,', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9)),
            pw.SizedBox(height: 38),
            pw.Row(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.Text('(', style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
                pw.SizedBox(width: 125),
                pw.Text(')', style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
