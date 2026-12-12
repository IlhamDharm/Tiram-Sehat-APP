import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/network/api_providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/tour/tour_content.dart';
import '../../core/tour/tour_controller.dart';
import '../../core/tour/tour_id.dart';
import '../../core/components/bottom_nav.dart';
import '../../core/format/format_helper.dart';
import '../../core/components/action_button.dart';
import '../../core/components/app_chip.dart';
import '../../core/components/neu_surface.dart';
import '../../core/components/section_card.dart';
import 'data/models/home_summary.dart';
import 'presentation/providers/home_provider.dart';

// ─── HomeScreen ──────────────────────────────────────────────────────────────

class HomeScreen extends ConsumerStatefulWidget {
  /// Dipanggil saat user menekan "Mulai Scan Kumbung" untuk berpindah ke tab scan.
  final VoidCallback? onGoToScan;
  final GlobalKey? kumbungSwitcherKey;
  final GlobalKey? profileButtonKey;
  final GlobalKey? scanFabKey;

  const HomeScreen({
    super.key,
    this.onGoToScan,
    this.kumbungSwitcherKey,
    this.profileButtonKey,
    this.scanFabKey,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  late final FeatureTourController _tourController;

  final GlobalKey _allKumbungIncomeKey = GlobalKey();
  final GlobalKey _incomeCardKey = GlobalKey();
  final GlobalKey _baglogAturKey = GlobalKey();
  final GlobalKey _selfCheckCardKey = GlobalKey();
  String? _scheduledTourSignature;

  @override
  void initState() {
    super.initState();
    _tourController = ref.read(featureTourControllerProvider);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _tryStartHomeTour({required HomeSummary summary, bool force = false}) {
    if (!mounted) return;
    if (ref.read(activeTabProvider) != BottomNavTab.home) return;

    final role = ref.read(userRoleProvider);
    final user = ref.read(currentUserProvider);
    final sig = '${user?.id ?? ''}_${role.apiValue}';
    if (!force && _scheduledTourSignature == sig) return;
    _scheduledTourSignature = sig;

    final kumbungKey = widget.kumbungSwitcherKey ?? GlobalKey();
    final profileKey = widget.profileButtonKey ?? GlobalKey();
    final scanFabKey = widget.scanFabKey ?? GlobalKey();
    final primaryIncomeKey =
        (role.isPengelola && summary.kumbungIncomes.isNotEmpty)
            ? _allKumbungIncomeKey
            : _incomeCardKey;

    final steps = TourContent.buildHomeSteps(
      role: role,
      kumbungKey: kumbungKey,
      profileKey: profileKey,
      primaryIncomeKey: primaryIncomeKey,
      baglogAturKey: _baglogAturKey,
      selfCheckKey: _selfCheckCardKey,
      scanFabKey: scanFabKey,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(activeTabProvider) != BottomNavTab.home) return;
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.homeOverview,
        steps: steps,
        force: force,
        delay: force ? Duration.zero : const Duration(milliseconds: 400),
      );
    });
  }

  void _startAnimation() {
    if (_controller.status == AnimationStatus.dismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.forward();
      });
    }
  }

  Future<void> _openEditTotalBaglogSheet(HomeSummary summary) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditKumbungTotalSheet(summary: summary),
    );
  }

  Future<void> _openEditSelfCheckTargetSheet(HomeSummary summary) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditSelfCheckTargetSheet(summary: summary),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BottomNavTab>(activeTabProvider, (prev, next) {
      if (next == BottomNavTab.home && prev != BottomNavTab.home) {
        final summary = ref.read(homeSummaryProvider).valueOrNull;
        if (summary != null) {
          _tryStartHomeTour(summary: summary);
        }
      }
    });

    ref.listen<int>(tourReplaySignalProvider, (prev, next) {
      if (next != prev) {
        final summary = ref.read(homeSummaryProvider).valueOrNull;
        if (summary != null) {
          _tryStartHomeTour(summary: summary, force: true);
        }
      }
    });

    final summaryAsync = ref.watch(homeSummaryProvider);
    final role = ref.watch(userRoleProvider);
    final user = ref.watch(currentUserProvider);

    return summaryAsync.when(
      loading: () => const _HomeShimmerLoading(),
      error: (error, stack) => _HomeErrorState(
        error: error.toString(),
        onRetry: () => ref.read(homeCycleActionProvider).refresh(),
      ),
      data: (summary) {
        _startAnimation();
        _tryStartHomeTour(summary: summary);
        return RefreshIndicator(
          color: AppColors.primary600,
          onRefresh: () async {
            ref.read(homeCycleActionProvider).refresh();
            await ref.read(homeSummaryProvider.future);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pagePaddingX,
              AppSpacing.s2,
              AppSpacing.pagePaddingX,
              110,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HomeGreetingHeader(
                  userName: user?.name,
                  kumbungName: (user != null && user.kumbungs.isEmpty)
                      ? 'Kumbung...'
                      : (user?.activeKumbung?.name.isNotEmpty == true
                          ? user!.activeKumbung!.name
                          : (summary.kumbungName.trim().isNotEmpty
                              ? summary.kumbungName
                              : 'Kumbung...')),
                ),
                if (role.isPengelola && summary.kumbungIncomes.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sectionGap),
                  _AllKumbungsIncomeCard(
                    key: _allKumbungIncomeKey,
                    summary: summary,
                  ),
                ],
                const SizedBox(height: AppSpacing.sectionGap),
                _IncomeCard(
                  key: _incomeCardKey,
                  animation: _animation,
                  summary: summary,
                ),
                const SizedBox(height: AppSpacing.sectionGap),
                _BaglogCard(
                  animation: _animation,
                  summary: summary,
                  editButtonKey: _baglogAturKey,
                  onEditTotal: role.isPengelola
                      ? () => _openEditTotalBaglogSheet(summary)
                      : null,
                ),
                const SizedBox(height: AppSpacing.sectionGap),
                _SelfCheckCard(
                  key: _selfCheckCardKey,
                  animation: _animation,
                  summary: summary,
                  onGoToScan: widget.onGoToScan,
                  onEditTarget: () => _openEditSelfCheckTargetSheet(summary),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ─── Shimmer Loading State ───────────────────────────────────────────────────

class _HomeShimmerLoading extends StatefulWidget {
  const _HomeShimmerLoading();

  @override
  State<_HomeShimmerLoading> createState() => _HomeShimmerLoadingState();
}

class _HomeShimmerLoadingState extends State<_HomeShimmerLoading>
    with SingleTickerProviderStateMixin {
  late AnimationController _shimmerController;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shimmerController,
      builder: (context, _) {
        final shimmerOpacity = (0.3 + 0.4 * (0.5 + 0.5 * math.cos(_shimmerController.value * 2 * math.pi))).clamp(0.0, 1.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pagePaddingX,
            AppSpacing.s2,
            AppSpacing.pagePaddingX,
            110,
          ),
          child: Opacity(
            opacity: shimmerOpacity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header skeleton
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 14,
                            width: 180,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5EAE4),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            height: 26,
                            width: 140,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5EAE4),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5EAE4),
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sectionGap),
                // Income card skeleton
                _buildSkeletonCard(height: 200),
                const SizedBox(height: AppSpacing.sectionGap),
                // Baglog card skeleton
                _buildSkeletonCard(height: 300),
                const SizedBox(height: AppSpacing.sectionGap),
                // Self check card skeleton
                _buildSkeletonCard(height: 150),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSkeletonCard({required double height}) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.card,
      padding: const EdgeInsets.all(AppSpacing.s4),
      child: Container(
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFFE5EAE4).withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
      ),
    );
  }
}

// ─── Error State ─────────────────────────────────────────────────────────────

class _HomeErrorState extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;

  const _HomeErrorState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingX),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NeuSurface(
              variant: NeuVariant.raised,
              radius: 24,
              child: Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.danger600,
                  size: 36,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Gagal memuat data',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 24),
            NeuSurface(
              variant: NeuVariant.raised,
              radius: AppRadius.tile,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  onTap: onRetry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.primary800,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Coba Lagi',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeGreetingHeader extends StatelessWidget {
  final String? userName;
  final String kumbungName;
  const _HomeGreetingHeader({this.userName, required this.kumbungName});

  @override
  Widget build(BuildContext context) {
    final greetingName =
        (userName != null && userName!.trim().isNotEmpty)
            ? userName!.trim()
            : 'Pengguna';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Selamat Datang, $greetingName',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                kumbungName,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Count-Up Helper ─────────────────────────────────────────────────────────

/// Teks yang beranimasi count-up dari 0 ke [target].
class _CountUpText extends AnimatedWidget {
  final double target;
  final TextStyle style;
  final String Function(double value) formatter;

  const _CountUpText({
    required Animation<double> animation,
    required this.target,
    required this.style,
    required this.formatter,
  }) : super(listenable: animation);

  @override
  Widget build(BuildContext context) {
    final anim = listenable as Animation<double>;
    return Text(formatter(anim.value * target), style: style);
  }
}

// ─── Income Card ─────────────────────────────────────────────────────────────

class _IncomeCard extends StatelessWidget {
  final Animation<double> animation;
  final HomeSummary summary;
  const _IncomeCard({
    super.key,
    required this.animation,
    required this.summary,
  });

  // Format ribuan sederhana tanpa library external
  static String _rupiah(double v) {
    final s = v.toInt().toString();
    final buf = StringBuffer('Rp ');
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  String _formatHarvestDate() {
    if (summary.recentHarvests.isNotEmpty) {
      final dt = summary.recentHarvests.first.harvestedAt.toLocal();
      const days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
        'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
      ];
      final day = days[dt.weekday - 1];
      final month = months[dt.month - 1];
      final hour = dt.hour.toString().padLeft(2, '0');
      final minute = dt.minute.toString().padLeft(2, '0');
      return '$day, ${dt.day} $month ${dt.year} - $hour:$minute WIB';
    }
    return '-';
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.payments_outlined,
      title: 'Estimasi Pendapatan Panen',
      children: Column(
        children: [
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            padding: const EdgeInsets.all(AppSpacing.s4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'ESTIMASI PANEN HARI INI',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.04 * 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                          if (summary.deltaPct != 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: summary.deltaPct > 0
                                    ? const Color(0xFFDDEBDC)
                                    : const Color(0xFFF8DADA),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${summary.deltaPct > 0 ? '↑' : '↓'}${summary.deltaPct.abs().toStringAsFixed(0)}%',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: summary.deltaPct > 0
                                      ? AppColors.primary800
                                      : AppColors.danger600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _CountUpText(
                          animation: animation,
                          target: summary.todayIncome.toDouble(),
                          formatter: _rupiah,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.s3),
                NeuSurface(
                  variant: NeuVariant.raised,
                  radius: 16,
                  child: Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppColors.primary800,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Text(
                          r'$',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Row(
            children: [
              Expanded(
                child: NeuSurface(
                  variant: NeuVariant.raised,
                  radius: AppRadius.tile,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Berat Panen Terakhir',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            _CountUpText(
                              animation: animation,
                              target: summary.todayKg,
                              formatter: (v) => v.toStringAsFixed(1),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary800,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Kg',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: NeuSurface(
                  variant: NeuVariant.raised,
                  radius: AppRadius.tile,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Harga Jual Rata-rata',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            _CountUpText(
                              animation: animation,
                              target: summary.pricePerKg.toDouble(),
                              formatter: _rupiah,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary800,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '/Kg',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s4,
              vertical: AppSpacing.s3,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.access_time_rounded,
                  size: 20,
                  color: AppColors.primary800,
                ),
                const SizedBox(width: AppSpacing.s3),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hasil Panen Terakhir:',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatHarvestDate(),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary800,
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

// ─── Baglog Card ─────────────────────────────────────────────────────────────

class _BaglogCard extends StatelessWidget {
  final Animation<double> animation;
  final HomeSummary summary;
  final VoidCallback? onEditTotal;
  final GlobalKey? editButtonKey;

  const _BaglogCard({
    required this.animation,
    required this.summary,
    this.onEditTotal,
    this.editButtonKey,
  });

  static String _fmtInt(double v) {
    final s = v.toInt().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final healthy = summary.healthyBaglogs;
    final treatable = summary.treatableBaglogs;
    final discarded = summary.discardedBaglogs;
    final totalKumbung = summary.totalKumbungBaglogs;
    final denom = summary.effectiveTotalKumbung;
    final healthRatio = summary.healthRatio;

    return SectionCard(
      icon: Icons.inventory_2_outlined,
      title: 'Ringkasan Siklus Baglog',
      trailing: onEditTotal == null
          ? null
          : NeuSurface(
              key: editButtonKey,
              variant: NeuVariant.raised,
              radius: AppRadius.pill,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('edit_kumbung_total_button'),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  onTap: onEditTotal,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: AppColors.primary800,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Atur',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      children: Column(
        children: [
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('active_baglog_total_tile'),
                borderRadius: BorderRadius.circular(AppRadius.tile),
                onTap: onEditTotal,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'TOTAL BAGLOG AWAL',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.04 * 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  _CountUpText(
                                    animation: animation,
                                    target: denom.toDouble(),
                                    formatter: _fmtInt,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 32,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary800,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'baglog',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (totalKumbung == 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Stok kumbung belum diatur • Ketuk untuk isi',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textMuted,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s2),
                      NeuSurface(
                        variant: NeuVariant.raised,
                        radius: 16,
                        child: Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.eco_rounded,
                            color: AppColors.primary800,
                            size: 26,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Row(
            children: [
              Expanded(
                child: _CycleMetricTile(
                  animation: animation,
                  label: 'Sehat Produktif',
                  target: healthy.toDouble(),
                  unit: 'baglog',
                  valueColor: AppColors.primary800,
                  badgeIcon: Icons.check_circle_rounded,
                  badgeColor: const Color(0xFFDDEBDC),
                  iconColor: AppColors.primary800,
                  progress: denom > 0 ? healthy / denom : 0,
                  progressBarColor: AppColors.primary800,
                  formatter: _fmtInt,
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: _CycleMetricTile(
                  animation: animation,
                  label: 'Bisa Diobati',
                  target: treatable.toDouble(),
                  unit: 'baglog',
                  valueColor: AppColors.warning500,
                  badgeIcon: Icons.healing_rounded,
                  badgeColor: const Color(0xFFFCEBCB),
                  iconColor: AppColors.warning500,
                  progress: denom > 0 ? treatable / denom : 0,
                  progressBarColor: AppColors.warning500,
                  formatter: _fmtInt,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Row(
            children: [
              Expanded(
                child: _CycleMetricTile(
                  animation: animation,
                  label: 'Afkir / Dibuang',
                  target: discarded.toDouble(),
                  unit: 'baglog',
                  valueColor: AppColors.danger600,
                  badgeIcon: Icons.delete_outline_rounded,
                  badgeColor: const Color(0xFFF8DADA),
                  iconColor: AppColors.danger600,
                  progress: denom > 0 ? discarded / denom : 0,
                  progressBarColor: AppColors.danger600,
                  formatter: _fmtInt,
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: _CycleMetricTile(
                  animation: animation,
                  label: 'Tingkat Sehat',
                  target: healthRatio * 100,
                  unit: 'rasio',
                  valueColor: AppColors.primary800,
                  badgeIcon: Icons.query_stats_rounded,
                  badgeColor: const Color(0xFFDDEBDC),
                  iconColor: AppColors.primary800,
                  progress: healthRatio,
                  progressBarColor: AppColors.primary800,
                  formatter: (v) => '${v.toStringAsFixed(1)}%',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Cycle Metric Tile ───────────────────────────────────────────────────────────

class _CycleMetricTile extends StatelessWidget {
  final Animation<double> animation;
  final String label;
  final double target;
  final String unit;
  final Color valueColor;
  final IconData badgeIcon;
  final Color badgeColor;
  final Color iconColor;
  final double progress;
  final Color progressBarColor;
  final String Function(double) formatter;

  const _CycleMetricTile({
    required this.animation,
    required this.label,
    required this.target,
    required this.unit,
    required this.valueColor,
    required this.badgeIcon,
    required this.badgeColor,
    required this.iconColor,
    required this.progress,
    required this.progressBarColor,
    required this.formatter,
  });

  @override
  Widget build(BuildContext context) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.tile,
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(badgeIcon, size: 14, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                _CountUpText(
                  animation: animation,
                  target: target,
                  formatter: formatter,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: valueColor,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: animation,
            builder: (context, _) => ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: Container(
                height: 5,
                width: double.infinity,
                color: const Color(0xFFE5EAE4),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: (progress * animation.value).clamp(0.04, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: progressBarColor,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Self Check Card ───────────────────────────────────────────────────────────

class _SelfCheckCard extends StatelessWidget {
  final Animation<double> animation;
  final HomeSummary summary;
  final VoidCallback? onGoToScan;
  final VoidCallback? onEditTarget;

  const _SelfCheckCard({
    super.key,
    required this.animation,
    required this.summary,
    this.onGoToScan,
    this.onEditTarget,
  });

  @override
  Widget build(BuildContext context) {
    final checked = summary.selfCheck.checked;
    final target = summary.selfCheck.target;
    final progress = target > 0 ? checked / target : 0.0;

    return SectionCard(
      icon: Icons.checklist_rounded,
      title: 'Pengecekan Mandiri Hari Ini',
      trailing: NeuSurface(
        variant: NeuVariant.raised,
        radius: AppRadius.pill,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('edit_self_check_target_button'),
            borderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: onEditTarget,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Target: $target',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary800,
                    ),
                  ),
                  if (onEditTarget != null) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.edit_outlined,
                      size: 14,
                      color: AppColors.primary800,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      children: Column(
        children: [
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            padding: const EdgeInsets.all(AppSpacing.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) {
                        final cur = (animation.value * checked).toInt();
                        return Text(
                          '$cur dari $target baglog dicek',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        );
                      },
                    ),
                    AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) {
                        final pct = (animation.value * progress * 100).round();
                        return Text(
                          '$pct% Selesai',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary800,
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s3),
                AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: Container(
                      height: 8,
                      width: double.infinity,
                      color: const Color(0xFFDCE2DB),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor:
                            (progress * animation.value).clamp(0.0, 1.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.primary400,
                            borderRadius:
                                BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          // ── Tombol Mulai Scan Kumbung ─────────────────────────────────────────
          NeuSurface(
            variant: NeuVariant.raised,
            radius: AppRadius.tile,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.tile),
                onTap: onGoToScan, // ←─ tersambung ke halaman scan
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s4,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.photo_camera_outlined,
                        color: AppColors.primary800,
                        size: 24,
                      ),
                      const SizedBox(width: AppSpacing.s3),
                      Expanded(
                        child: Text(
                          'Mulai Scan Kumbung',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary800,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Shared Numeric Modal Sheet (Total Baglog & Target Harian) ─────────────

class _EditKumbungTotalSheet extends ConsumerWidget {
  final HomeSummary summary;

  const _EditKumbungTotalSheet({required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final treatable = summary.treatableBaglogs;
    final discarded = summary.discardedBaglogs;
    return _HomeNumericInputSheet(
      initialValue: summary.totalKumbungBaglogs,
      minValue: 0,
      stepAmount: 100,
      quickPresets: const [500, 1000, 1240, 1500, 2000, 2500],
      headerIcon: Icons.inventory_2_outlined,
      title: 'Atur Total Baglog Kumbung',
      subtitle: 'Input stok awal untuk ${summary.kumbungName}',
      inputKey: const Key('total_baglog_input'),
      saveButtonKey: const Key('save_kumbung_total_button'),
      hintText: 'Contoh: 1240',
      buttonLabel: 'Simpan Total Baglog',
      validationErrorText: 'Masukkan angka jumlah baglog yang valid.',
      onSave: (value) => ref
          .read(homeCycleActionProvider)
          .saveKumbungTotalBaglogs(
            totalBaglog: value,
            kumbungId: summary.kumbungId,
          ),
      formatSavedMessage: (value, synced) {
        final formatted = _BaglogCard._fmtInt(value.toDouble());
        return synced
            ? 'Total baglog ${summary.kumbungName} diperbarui ($formatted baglog)'
            : 'Total baglog disimpan lokal ($formatted baglog)';
      },
      previewBuilder: (total) {
        final previewHealthy = (total - treatable - discarded).clamp(0, total);
        final previewRatio = total > 0 ? (previewHealthy / total) * 100.0 : 0.0;
        return [
          _PreviewCalcRow(
            label: 'Stok Awal Kumbung',
            value: '${_BaglogCard._fmtInt(total.toDouble())} baglog',
            valueColor: AppColors.textPrimary,
          ),
          const SizedBox(height: 6),
          _PreviewCalcRow(
            label: 'Bisa Diobati (dari Riwayat)',
            value: '- ${_BaglogCard._fmtInt(treatable.toDouble())}',
            valueColor: AppColors.warning500,
          ),
          const SizedBox(height: 6),
          _PreviewCalcRow(
            label: 'Afkir / Dibuang (dari Riwayat)',
            value: '- ${_BaglogCard._fmtInt(discarded.toDouble())}',
            valueColor: AppColors.danger600,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: AppColors.surfaceInset),
          ),
          _PreviewCalcRow(
            label: 'Total Baglog Aktif (Sehat Produksi)',
            value:
                '${_BaglogCard._fmtInt(previewHealthy.toDouble())} (${previewRatio.toStringAsFixed(1)}%)',
            valueColor: AppColors.primary800,
            isBold: true,
          ),
        ];
      },
    );
  }
}

class _EditSelfCheckTargetSheet extends ConsumerWidget {
  final HomeSummary summary;

  const _EditSelfCheckTargetSheet({required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checked = summary.selfCheck.checked;
    return _HomeNumericInputSheet(
      initialValue: summary.selfCheck.target > 0 ? summary.selfCheck.target : 100,
      minValue: 1,
      stepAmount: 10,
      quickPresets: const [25, 50, 100, 200, 500],
      headerIcon: Icons.checklist_rounded,
      title: 'Atur Target Pengecekan Harian',
      subtitle: 'Target cek mandiri harian di ${summary.kumbungName}',
      inputKey: const Key('self_check_target_input'),
      saveButtonKey: const Key('save_self_check_target_button'),
      hintText: 'Contoh: 100',
      buttonLabel: 'Simpan Target Harian',
      validationErrorText: 'Masukkan target harian minimal 1 baglog.',
      onSave: (value) => ref
          .read(homeCycleActionProvider)
          .saveSelfCheckTarget(
            target: value,
            kumbungId: summary.kumbungId,
          ),
      formatSavedMessage: (value, synced) {
        final formatted = _BaglogCard._fmtInt(value.toDouble());
        return synced
            ? 'Target harian diperbarui ($formatted baglog/hari)'
            : 'Target harian disimpan lokal ($formatted baglog/hari)';
      },
      previewBuilder: (target) {
        final pct = target > 0 ? ((checked / target) * 100).round() : 0;
        return [
          _PreviewCalcRow(
            label: 'Sudah Dicek Hari Ini',
            value: '${_BaglogCard._fmtInt(checked.toDouble())} baglog',
            valueColor: AppColors.textPrimary,
          ),
          const SizedBox(height: 6),
          _PreviewCalcRow(
            label: 'Target Pengecekan Harian',
            value: '${_BaglogCard._fmtInt(target.toDouble())} baglog',
            valueColor: AppColors.primary800,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: AppColors.surfaceInset),
          ),
          _PreviewCalcRow(
            label: 'Estimasi Progres Hari Ini',
            value: '$pct% Selesai',
            valueColor: AppColors.primary800,
            isBold: true,
          ),
        ];
      },
    );
  }
}

class _HomeNumericInputSheet extends StatefulWidget {
  final int initialValue;
  final int minValue;
  final int stepAmount;
  final List<int> quickPresets;
  final IconData headerIcon;
  final String title;
  final String subtitle;
  final Key inputKey;
  final Key saveButtonKey;
  final String hintText;
  final String buttonLabel;
  final String validationErrorText;
  final Future<bool> Function(int value) onSave;
  final String Function(int value, bool synced) formatSavedMessage;
  final List<Widget> Function(int value) previewBuilder;

  const _HomeNumericInputSheet({
    required this.initialValue,
    required this.minValue,
    required this.stepAmount,
    required this.quickPresets,
    required this.headerIcon,
    required this.title,
    required this.subtitle,
    required this.inputKey,
    required this.saveButtonKey,
    required this.hintText,
    required this.buttonLabel,
    required this.validationErrorText,
    required this.onSave,
    required this.formatSavedMessage,
    required this.previewBuilder,
  });

  @override
  State<_HomeNumericInputSheet> createState() => _HomeNumericInputSheetState();
}

class _HomeNumericInputSheetState extends State<_HomeNumericInputSheet> {
  late final TextEditingController _controller;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue > 0 ? widget.initialValue.toString() : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int get _parsedValue => int.tryParse(_controller.text.trim()) ?? 0;

  void _setValue(int value) {
    final safe = value < widget.minValue ? widget.minValue : value;
    _controller.text = safe.toString();
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
    setState(() => _errorText = null);
  }

  Future<void> _submit() async {
    final raw = _controller.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < widget.minValue) {
      setState(() => _errorText = widget.validationErrorText);
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final synced = await widget.onSave(parsed);

    if (!mounted) return;
    Navigator.of(context).pop();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          widget.formatSavedMessage(parsed, synced),
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor:
            synced ? AppColors.primary800 : const Color(0xFF5D2E14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final current = _parsedValue;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.card),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePaddingX,
          14,
          AppSpacing.pagePaddingX,
          24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceInset,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primary100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      widget.headerIcon,
                      color: AppColors.primary800,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          widget.subtitle,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s4),
              NeuSurface(
                variant: NeuVariant.inset,
                radius: AppRadius.tile,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s4,
                  vertical: AppSpacing.s2,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: widget.inputKey,
                        controller: _controller,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (_) => setState(() => _errorText = null),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary800,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: widget.hintText,
                          hintStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 18,
                            color: AppColors.textMuted,
                          ),
                          suffixText: 'baglog',
                          suffixStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => _setValue(current - widget.stepAmount),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      color: AppColors.primary800,
                      tooltip: '-${widget.stepAmount}',
                    ),
                    IconButton(
                      onPressed: () => _setValue(current + widget.stepAmount),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      color: AppColors.primary800,
                      tooltip: '+${widget.stepAmount}',
                    ),
                  ],
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 6),
                Text(
                  _errorText!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.danger600,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.s3),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.quickPresets.map((preset) {
                  final selected = current == preset;
                  return AppChip(
                    label: _BaglogCard._fmtInt(preset.toDouble()),
                    selected: selected,
                    onPress: () => _setValue(preset),
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.s4),
              NeuSurface(
                variant: NeuVariant.inset,
                radius: AppRadius.tile,
                padding: const EdgeInsets.all(AppSpacing.s4),
                child: Column(
                  children: widget.previewBuilder(current),
                ),
              ),
              const SizedBox(height: AppSpacing.s4),
              ActionButton(
                key: widget.saveButtonKey,
                label: _isSaving ? 'Menyimpan...' : widget.buttonLabel,
                icon: Icons.check_rounded,
                variant: ActionVariant.primary,
                fullWidth: true,
                onPress: _isSaving ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewCalcRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final bool isBold;

  const _PreviewCalcRow({
    required this.label,
    required this.value,
    required this.valueColor,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: isBold ? 13 : 12,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

/// Kartu Total Pendapatan Semua Kumbung (khusus Pengelola yang memiliki >= 1 kumbung).
class _AllKumbungsIncomeCard extends StatelessWidget {
  final HomeSummary summary;

  const _AllKumbungsIncomeCard({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.card,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.account_balance_wallet_rounded,
                  color: AppColors.primary800,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Pendapatan Semua Kumbung',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '${summary.kumbungIncomes.length} kumbung aktif • Total ${FormatHelper.kg(summary.allKumbungsTotalKg)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            FormatHelper.rupiah(summary.allKumbungsTotalIncome),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.primary800,
            ),
          ),
          const SizedBox(height: 10),
          ...summary.kumbungIncomes.map(
            (item) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${item.kumbungName} (${FormatHelper.kg(item.totalKg)})',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    FormatHelper.rupiah(item.totalIncome),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
