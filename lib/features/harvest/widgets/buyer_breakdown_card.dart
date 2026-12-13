import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/components/neu_surface.dart';
import '../../../core/components/section_card.dart';
import '../../../core/format/format_helper.dart';
import '../../../core/theme/tokens.dart';
import '../domain/models/harvest_entry.dart';

/// Kartu visualisasi pie chart interaktif rasio penjualan per pembeli.
/// Saat salah satu pembeli dipilih (ketuk slice chart atau legenda),
/// potongan dan item pembeli lain otomatis berubah abu-abu agar fokus terjaga.
class BuyerBreakdownCard extends StatefulWidget {
  final String title;
  final String? trailingText;
  final List<BuyerSalesStat> stats;
  final String? selectedBuyer;
  final ValueChanged<String?>? onSelectBuyer;
  final String emptyMessage;

  const BuyerBreakdownCard({
    super.key,
    required this.title,
    this.trailingText,
    required this.stats,
    this.selectedBuyer,
    this.onSelectBuyer,
    this.emptyMessage = 'Belum ada transaksi penjualan.',
  });

  @override
  State<BuyerBreakdownCard> createState() => _BuyerBreakdownCardState();
}

class _BuyerBreakdownCardState extends State<BuyerBreakdownCard> {
  static const _chartPalette = <Color>[
    AppColors.primary600,
    Color(0xFF2E7D9B),
    Color(0xFFD9822B),
    Color(0xFF6B5CE7),
    Color(0xFF0E9F6E),
  ];

  static const _mutedGray = Color(0xFFD1D5DB);
  static const _mutedTextGray = Color(0xFF9CA3AF);

  String? _localSelectedBuyer;

  String? get _activeBuyer =>
      widget.onSelectBuyer != null ? widget.selectedBuyer : _localSelectedBuyer;

  void _toggleBuyer(String buyerName) {
    final active = _activeBuyer;
    final next = (active != null &&
            active.toLowerCase() == buyerName.toLowerCase())
        ? null
        : buyerName;
    if (widget.onSelectBuyer != null) {
      widget.onSelectBuyer!(next);
    } else {
      setState(() => _localSelectedBuyer = next);
    }
  }

  void _clearSelection() {
    if (_activeBuyer == null) return;
    if (widget.onSelectBuyer != null) {
      widget.onSelectBuyer!(null);
    } else {
      setState(() => _localSelectedBuyer = null);
    }
  }

  void _handleChartTap(Offset localPos, double size) {
    if (widget.stats.isEmpty) return;
    final center = Offset(size / 2, size / 2);
    final dx = localPos.dx - center.dx;
    final dy = localPos.dy - center.dy;
    final distance = math.sqrt(dx * dx + dy * dy);
    final outerRadius = size / 2 - 4;
    final innerRadius = outerRadius * 0.56;

    if (distance < innerRadius) {
      _clearSelection();
      return;
    }
    if (distance > outerRadius + 6) return;

    // Sudut searah jarum jam dimulai dari jam 12 (-pi/2)
    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;

    var cursor = 0.0;
    for (final stat in widget.stats) {
      final sweep = stat.shareRatio.clamp(0.0, 1.0) * 2 * math.pi;
      if (angle >= cursor && angle <= cursor + sweep) {
        _toggleBuyer(stat.buyerName);
        return;
      }
      cursor += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final activeBuyer = _activeBuyer;
    final selectedIndex = activeBuyer == null
        ? -1
        : stats.indexWhere(
            (s) => s.buyerName.toLowerCase() == activeBuyer.toLowerCase(),
          );
    final selectedStat = selectedIndex >= 0 ? stats[selectedIndex] : null;

    final totalSoldKg = stats.fold<double>(0.0, (acc, s) => acc + s.totalKg);
    final totalIncome = stats.fold<int>(0, (acc, s) => acc + s.totalIncome);

    const chartSize = 168.0;

    return SectionCard(
      icon: Icons.pie_chart_outline_rounded,
      title: widget.title,
      trailing: widget.trailingText != null
          ? Text(
              widget.trailingText!,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            )
          : null,
      children: stats.isEmpty
          ? Text(
              widget.emptyMessage,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Donut / Pie Chart interaktif
                GestureDetector(
                  key: const Key('buyer-pie-chart'),
                  onTapDown: (details) =>
                      _handleChartTap(details.localPosition, chartSize),
                  child: SizedBox(
                    width: chartSize,
                    height: chartSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(chartSize, chartSize),
                          painter: _BuyerPiePainter(
                            stats: stats,
                            selectedIndex: selectedIndex,
                            palette: _chartPalette,
                            mutedColor: _mutedGray,
                            gapColor: AppColors.surface,
                          ),
                        ),
                        SizedBox(
                          width: chartSize * 0.50,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                selectedStat != null
                                    ? '${selectedStat.sharePct.toStringAsFixed(1).replaceAll('.', ',')}%'
                                    : FormatHelper.kg(totalSoldKg),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: selectedStat != null ? 20 : 17,
                                  fontWeight: FontWeight.w800,
                                  color: selectedStat != null
                                      ? _chartPalette[
                                          selectedIndex % _chartPalette.length]
                                      : AppColors.primary800,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                selectedStat != null
                                    ? selectedStat.buyerName
                                    : FormatHelper.rupiah(totalIncome),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.s3),

                // Ringkasan singkat fokus (hanya tampil detail buyer jika dipilih)
                if (selectedStat != null) ...[
                  NeuSurface(
                    variant: NeuVariant.inset,
                    radius: AppRadius.tile,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${FormatHelper.kg(selectedStat.totalKg)} • ${FormatHelper.rupiah(selectedStat.totalIncome)}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary800,
                            ),
                          ),
                        ),
                        _CompactTrendBadge(stat: selectedStat),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s3),
                ],

                // Legenda bersih 1 baris per buyer
                for (int i = 0; i < stats.length; i++)
                  _PieLegendRow(
                    stat: stats[i],
                    color: (selectedIndex >= 0 && i != selectedIndex)
                        ? _mutedGray
                        : _chartPalette[i % _chartPalette.length],
                    isDimmed: selectedIndex >= 0 && i != selectedIndex,
                    isSelected: i == selectedIndex,
                    mutedTextColor: _mutedTextGray,
                    onTap: () => _toggleBuyer(stats[i].buyerName),
                  ),
              ],
            ),
    );
  }
}

class _BuyerPiePainter extends CustomPainter {
  final List<BuyerSalesStat> stats;
  final int selectedIndex;
  final List<Color> palette;
  final Color mutedColor;
  final Color gapColor;

  _BuyerPiePainter({
    required this.stats,
    required this.selectedIndex,
    required this.palette,
    required this.mutedColor,
    required this.gapColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseOuter = size.width / 2 - 8;
    final hasSelection = selectedIndex >= 0;
    final singleSlice = stats.length == 1;

    var startAngle = -math.pi / 2;
    for (int i = 0; i < stats.length; i++) {
      final ratio = stats[i].shareRatio.clamp(0.0, 1.0);
      if (ratio <= 0) continue;

      final isSelected = i == selectedIndex;
      final sweepAngle = singleSlice ? (2 * math.pi) : (ratio * 2 * math.pi);
      final sliceColor = (!hasSelection || isSelected)
          ? palette[i % palette.length]
          : mutedColor;

      final outerRadius = isSelected ? baseOuter + 4 : baseOuter;
      final innerRadius = baseOuter * 0.56;
      final strokeWidth = outerRadius - innerRadius;
      final midRadius = innerRadius + strokeWidth / 2;

      final paint = Paint()
        ..color = sliceColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: midRadius),
        startAngle,
        sweepAngle,
        false,
        paint,
      );

      // Pemisah tipis antar potongan jika lebih dari 1 buyer
      if (!singleSlice) {
        final sepPaint = Paint()
          ..color = gapColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2;
        final cosA = math.cos(startAngle);
        final sinA = math.sin(startAngle);
        canvas.drawLine(
          Offset(
            center.dx + (innerRadius - 1) * cosA,
            center.dy + (innerRadius - 1) * sinA,
          ),
          Offset(
            center.dx + (outerRadius + 2) * cosA,
            center.dy + (outerRadius + 2) * sinA,
          ),
          sepPaint,
        );
      }

      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant _BuyerPiePainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.stats != stats;
  }
}

class _PieLegendRow extends StatelessWidget {
  final BuyerSalesStat stat;
  final Color color;
  final bool isDimmed;
  final bool isSelected;
  final Color mutedTextColor;
  final VoidCallback onTap;

  const _PieLegendRow({
    required this.stat,
    required this.color,
    required this.isDimmed,
    required this.isSelected,
    required this.mutedTextColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pctText =
        '${stat.sharePct.toStringAsFixed(1).replaceAll('.', ',')}%';

    return InkWell(
      key: Key('buyer-legend-${stat.buyerName}'),
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                stat.buyerName,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isDimmed ? mutedTextColor : AppColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              FormatHelper.kg(stat.totalKg),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDimmed ? mutedTextColor : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 48,
              child: Text(
                pctText,
                textAlign: TextAlign.right,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: isDimmed ? mutedTextColor : color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactTrendBadge extends StatelessWidget {
  final BuyerSalesStat stat;

  const _CompactTrendBadge({required this.stat});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (stat.trendDirection) {
      BuyerTrendDirection.up => (
          AppColors.primary100,
          AppColors.primary800,
          Icons.trending_up_rounded,
        ),
      BuyerTrendDirection.down => (
          AppColors.danger100,
          AppColors.danger600,
          Icons.trending_down_rounded,
        ),
      BuyerTrendDirection.steady => (
          AppColors.surface,
          AppColors.textSecondary,
          Icons.trending_flat_rounded,
        ),
      BuyerTrendDirection.isNew => (
          const Color(0xFFEAF3FF),
          const Color(0xFF1D4ED8),
          Icons.fiber_new_rounded,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 3),
          Text(
            stat.trendLabel,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
