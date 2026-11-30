import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/components/neu_surface.dart';
import '../../../core/components/section_card.dart';
import '../../../core/components/status_badge.dart';
import '../../../core/components/step_list.dart';
import '../../../core/components/action_button.dart';
import '../../../core/format/format_helper.dart';
import '../data/services/on_device_classifier_service.dart';
import '../domain/models/scan_result.dart';

class ScanResultSheetContent extends StatefulWidget {
  final ScanResult result;
  final void Function(String rack, int column) onSaveToHistory;
  final VoidCallback onScanAgain;

  const ScanResultSheetContent({
    super.key,
    required this.result,
    required this.onSaveToHistory,
    required this.onScanAgain,
  });

  @override
  State<ScanResultSheetContent> createState() =>
      _ScanResultSheetContentState();
}

class _ScanResultSheetContentState extends State<ScanResultSheetContent> {
  final TextEditingController _rackController = TextEditingController();
  int _column = 1;
  bool _showError = false;
  bool _isSaved = false;

  @override
  void dispose() {
    _rackController.dispose();
    super.dispose();
  }

  bool get _isRackValid => RegExp(r'^[A-Z]{1,2}$').hasMatch(_rackController.text);

  void _handleSave() {
    if (_isSaved) return;
    if (!_isRackValid) {
      setState(() => _showError = true);
      return;
    }
    setState(() => _isSaved = true);
    widget.onSaveToHistory(_rackController.text, _column);
  }

  @override
  Widget build(BuildContext context) {
    final isUnknown = widget.result.severity == ScanSeverity.unknown;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePaddingX,
        0,
        AppSpacing.pagePaddingX,
        AppSpacing.s6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DiagnosisHeader(result: widget.result),
          const SizedBox(height: AppSpacing.s4),
          _ConfidenceCard(result: widget.result),
          if (!isUnknown) ...[
            const SizedBox(height: AppSpacing.sectionGap),
            _VisualComparison(result: widget.result),
          ],
          const SizedBox(height: AppSpacing.sectionGap),
          _MitigationCard(result: widget.result),
          const SizedBox(height: AppSpacing.sectionGap),
          if (isUnknown)
            ActionButton(
              label: 'Foto Ulang',
              icon: Icons.photo_camera_rounded,
              variant: ActionVariant.primary,
              fullWidth: true,
              onPress: widget.onScanAgain,
            )
          else ...[
            _LocationForm(
              rackController: _rackController,
              column: _column,
              showError: _showError,
              onRackChanged: () {
                if (_showError) setState(() => _showError = false);
              },
              onColumnChanged: (value) => setState(() => _column = value),
            ),
            const SizedBox(height: AppSpacing.s4),
            ActionButton(
              label: _isSaved
                  ? 'Sudah Disimpan ke Riwayat'
                  : 'Simpan ke Riwayat Scan',
              icon: _isSaved
                  ? Icons.check_circle_rounded
                  : Icons.bookmark_add_rounded,
              variant: _isSaved ? ActionVariant.secondary : ActionVariant.primary,
              fullWidth: true,
              onPress: _isSaved ? null : _handleSave,
            ),
            const SizedBox(height: AppSpacing.s3),
            ActionButton(
              label: 'Scan Baglog Lainnya',
              icon: Icons.photo_camera_rounded,
              variant: ActionVariant.secondary,
              fullWidth: true,
              onPress: widget.onScanAgain,
            ),
          ],
        ],
      ),
    );
  }
}

class _LocationForm extends StatelessWidget {
  final TextEditingController rackController;
  final int column;
  final bool showError;
  final VoidCallback onRackChanged;
  final ValueChanged<int> onColumnChanged;

  const _LocationForm({
    required this.rackController,
    required this.column,
    required this.showError,
    required this.onRackChanged,
    required this.onColumnChanged,
  });

  void _changeColumn(int delta) {
    final next = (column + delta).clamp(1, 999);
    if (next == column) return;
    onColumnChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.tile,
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.my_location_rounded,
                  size: 20,
                  color: AppColors.primary800,
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lokasi Baglog',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tentukan rak dan kolom sebelum menyimpan.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const _RequiredBadge(),
            ],
          ),
          const SizedBox(height: AppSpacing.s4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel('Rak'),
                    const SizedBox(height: AppSpacing.s2),
                    TextField(
                      controller: rackController,
                      onChanged: (_) => onRackChanged(),
                      textAlign: TextAlign.center,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
                        LengthLimitingTextInputFormatter(2),
                        _UpperCaseTextFormatter(),
                      ],
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'A',
                        hintStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                        filled: true,
                        fillColor: showError
                            ? AppColors.danger100
                            : AppColors.surfaceInset,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel('Kolom'),
                    const SizedBox(height: AppSpacing.s2),
                    Row(
                      children: [
                        _StepButton(
                          icon: Icons.remove_rounded,
                          onTap: () => _changeColumn(-1),
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              '$column',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        _StepButton(
                          icon: Icons.add_rounded,
                          onTap: () => _changeColumn(1),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showError) ...[
            const SizedBox(height: AppSpacing.s2),
            Text(
              'Rak wajib diisi (huruf A-Z).',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.danger600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RequiredBadge extends StatelessWidget {
  const _RequiredBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.warning100,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        'Wajib',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _StepButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: AppSpacing.tapTargetMin,
        height: AppSpacing.tapTargetMin,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.tile),
          boxShadow: AppShadows.raisedSm,
        ),
        child: Icon(icon, color: AppColors.primary800, size: 22),
      ),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _DiagnosisHeader extends StatelessWidget {
  final ScanResult result;

  const _DiagnosisHeader({required this.result});

  @override
  Widget build(BuildContext context) {
    final isUnknown = result.severity == ScanSeverity.unknown;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isUnknown ? 'HASIL PEMINDAIAN' : 'HASIL DIAGNOSA VISUAL',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.04 * 12,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.s2),
              Text(
                result.diagnosisName,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 28,
                  height: 34 / 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              if (result.scientificName.isNotEmpty)
                Text(
                  '(${result.scientificName})',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            StatusBadge(
              label: isUnknown
                  ? 'Tidak Teridentifikasi'
                  : result.severity == ScanSeverity.healthy
                      ? 'Sehat Produktif'
                      : result.severity == ScanSeverity.mustDiscard
                          ? 'Harus Dibuang'
                          : 'Bisa Diobati',
              tone: isUnknown
                  ? StatusTone.neutral
                  : result.severity == ScanSeverity.healthy
                      ? StatusTone.success
                      : result.severity == ScanSeverity.mustDiscard
                          ? StatusTone.danger
                          : StatusTone.warning,
              solid: true,
            ),
            const SizedBox(height: AppSpacing.s6),
            Text(
              isUnknown ? 'Tindakan' : 'Lokasi Infeksi',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppColors.textMuted,
              ),
            ),
            Text(
              result.infectionLocation,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: isUnknown
                    ? AppColors.textPrimary
                    : AppColors.primary800,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConfidenceCard extends StatelessWidget {
  final ScanResult result;

  const _ConfidenceCard({required this.result});

  /// Skrining visual, bukan diagnosis: label diturunkan dari keyakinan model
  /// supaya tidak menjanjikan akurasi yang tidak bisa diukur di aplikasi.
  String get _qualityLabel {
    if (result.confidence >= 0.85) return 'Keyakinan Tinggi';
    if (result.confidence >= kMinDetectionConfidence) return 'Keyakinan Sedang';
    return 'Keyakinan Rendah';
  }

  Color get _qualityColor {
    if (result.confidence >= 0.85) return AppColors.success600;
    if (result.confidence >= kMinDetectionConfidence) {
      return AppColors.warning500;
    }
    return AppColors.danger600;
  }

  @override
  Widget build(BuildContext context) {
    final percent = FormatHelper.persen(result.confidence * 100);
    final qualityColor = _qualityColor;

    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.tile,
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary100,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.psychology_alt_rounded,
              size: 24,
              color: AppColors.primary800,
            ),
          ),
          const SizedBox(width: AppSpacing.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Skrining $percent',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      _qualityLabel,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: qualityColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VisualComparison extends StatelessWidget {
  final ScanResult result;

  const _VisualComparison({required this.result});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Perbandingan Visual Lapangan',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  height: 24 / 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              'Ketuk untuk zoom',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),
        Row(
          children: [
            Expanded(
              child: _ComparisonCard(
                label: 'Spora Hijau',
                title: 'Bercak Terdeteksi',
                subtitle: 'Diameter 1,8 cm aktif',
                tone: StatusTone.warning,
                spore: true,
                imageUrl: result.imageUrl,
              ),
            ),
            const SizedBox(width: AppSpacing.s3),
            const Expanded(
              child: _ComparisonCard(
                label: 'Miselium Sehat',
                title: 'Target Normal',
                subtitle: 'Putih kapas tebal merata',
                tone: StatusTone.success,
                spore: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ComparisonCard extends StatelessWidget {
  final String label;
  final String title;
  final String subtitle;
  final StatusTone tone;
  final bool spore;
  final String? imageUrl;

  const _ComparisonCard({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.tone,
    required this.spore,
    this.imageUrl,
  });

  Color get _accent =>
      tone == StatusTone.warning ? AppColors.warning500 : AppColors.success600;

  @override
  Widget build(BuildContext context) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.tile,
      padding: const EdgeInsets.all(AppSpacing.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 96,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null && imageUrl!.isNotEmpty && spore)
                    Image.network(
                      imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          CustomPaint(painter: _SamplePainter(spore: spore)),
                    )
                  else
                    CustomPaint(painter: _SamplePainter(spore: spore)),
                  Positioned(
                    left: AppSpacing.s2,
                    bottom: AppSpacing.s2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _accent,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textOnPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _accent,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SamplePainter extends CustomPainter {
  final bool spore;

  const _SamplePainter({required this.spore});

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()..color = spore ? const Color(0xFF3E4A32) : const Color(0xFFF4F6F0);
    canvas.drawRect(Offset.zero & size, base);

    final blob = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    if (spore) {
      for (int i = 0; i < 26; i++) {
        final x = (i * 37) % size.width;
        final y = (i * 53) % size.height;
        blob.color = Color.fromRGBO(80, 150, 70, 0.25 + (i % 5) * 0.12);
        canvas.drawCircle(Offset(x, y), 5.0 + (i % 4) * 2.0, blob);
      }
    } else {
      for (int i = 0; i < 18; i++) {
        final x = (i * 41) % size.width;
        final y = (i * 29) % size.height;
        blob.color = Color.fromRGBO(255, 255, 255, 0.35 + (i % 4) * 0.1);
        canvas.drawCircle(Offset(x, y), 7.0 + (i % 3) * 3.0, blob);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MitigationCard extends StatelessWidget {
  final ScanResult result;

  const _MitigationCard({required this.result});

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.medical_services_rounded,
      title: 'Panduan Tindakan Cepat Petani',
      trailing: Text(
        '${result.steps.length} Langkah',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.textMuted,
        ),
      ),
      children: StepList(
        steps: result.steps
            .map((s) => StepItem(title: s.title, description: s.description))
            .toList(),
      ),
    );
  }
}
