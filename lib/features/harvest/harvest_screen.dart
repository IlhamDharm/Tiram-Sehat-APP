import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/components/action_button.dart';
import '../../core/components/app_chip.dart';
import '../../core/components/bottom_nav.dart';
import '../../core/components/currency_field.dart';
import '../../core/components/neu_surface.dart';
import '../../core/components/segmented_tabs.dart';
import '../../core/components/status_badge.dart';
import '../../core/format/format_helper.dart';
import '../../core/network/api_providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/tour/tour_content.dart';
import '../../core/tour/tour_controller.dart';
import '../../core/tour/tour_id.dart';
import 'domain/models/harvest_entry.dart';
import 'presentation/providers/harvest_provider.dart';

enum HarvestSort {
  newest('Terbaru', 'Tanggal transaksi paling mutakhir', Icons.schedule_rounded),
  highestIncome('Omzet Terbesar', 'Nilai rupiah penjualan tertinggi', Icons.payments_rounded),
  highestWeight('Bobot Terbanyak', 'Kilogram petik jamur terbanyak', Icons.scale_rounded);

  final String label;
  final String subtitle;
  final IconData icon;
  const HarvestSort(this.label, this.subtitle, this.icon);
}

/// Buku Panen — DESIGN.md §8.2 (Anggota A) + Riwayat Panen & Penjualan.
/// AppHeader disediakan AppShell; layar ini hanya konten scroll tab.
class HarvestScreen extends ConsumerStatefulWidget {
  const HarvestScreen({super.key, this.onSaved});

  final VoidCallback? onSaved;

  @override
  ConsumerState<HarvestScreen> createState() => _HarvestScreenState();
}

class _HarvestScreenState extends ConsumerState<HarvestScreen> {
  static const _quickPrices = <int>[14000, 15000, 16000];
  static const _tabs = ['Catat Panen', 'Riwayat & Kas'];

  int _selectedTab = 0;
  HarvestSort _currentSort = HarvestSort.newest;

  late DateTime _date;
  late double _weight;
  late int _price;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _note;
  late final FeatureTourController _tourController;

  final GlobalKey _tabsKey = GlobalKey();
  final GlobalKey _dateWeightKey = GlobalKey();
  final GlobalKey _priceEstimateKey = GlobalKey();
  final GlobalKey _saveButtonKey = GlobalKey();
  final GlobalKey _readOnlyBannerKey = GlobalKey();
  final GlobalKey _summaryRowKey = GlobalKey();
  final GlobalKey _sortButtonKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _tourController = ref.read(featureTourControllerProvider);
    _date = DateTime.now();
    _weight = 0;
    _price = 15000;
    _weightCtrl = TextEditingController(text: '0');
    _note = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduleTourForCurrentSubTab();
    });
  }

  @override
  void dispose() {
    _tourController.dismissActiveTour();
    _weightCtrl.dispose();
    _note.dispose();
    super.dispose();
  }

  void _scheduleTourForCurrentSubTab({
    Duration delay = const Duration(milliseconds: 350),
  }) {
    if (!mounted) return;
    if (ref.read(activeTabProvider) != BottomNavTab.harvest) return;

    final role = ref.read(userRoleProvider);
    if (role.isPengelola && _selectedTab == 0) {
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.harvestForm,
        steps: TourContent.buildHarvestFormSteps(
          tabsKey: _tabsKey,
          dateWeightKey: _dateWeightKey,
          priceEstimateKey: _priceEstimateKey,
          saveButtonKey: _saveButtonKey,
        ),
        delay: delay,
      );
    } else {
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.harvestHistory,
        steps: TourContent.buildHarvestHistorySteps(
          role: role,
          readOnlyBannerKey: _readOnlyBannerKey,
          summaryKey: _summaryRowKey,
          sortButtonKey: _sortButtonKey,
        ),
        delay: delay,
      );
    }
  }

  int get _grossIncome => (_weight * _price).round();

  bool get _isValid => _weight > 0;

  double _totalHistoryWeight(List<HarvestEntry> history) =>
      history.fold(0.0, (acc, item) => acc + item.weightKg);

  int _totalHistoryIncome(List<HarvestEntry> history) =>
      history.fold(0, (acc, item) => acc + item.grossIncome);

  int _avgHistoryPrice(List<HarvestEntry> history) {
    final totalWeight = _totalHistoryWeight(history);
    return totalWeight > 0
        ? (_totalHistoryIncome(history) / totalWeight).round()
        : 0;
  }

  Future<void> _pickDate() async {
    final picked = await _pickValidHarvestDate(context, _date);
    if (picked != null) {
      setState(() => _date = picked);
    }
  }

  void _save() {
    if (isHarvestDateInFuture(_date)) {
      _showErrorSnackBar('Tanggal panen tidak boleh melebihi hari ini.');
      return;
    }

    final now = DateTime.now();
    final harvestDateTime = DateTime(
      _date.year,
      _date.month,
      _date.day,
      now.hour,
      now.minute,
      now.second,
    );

    final entry = HarvestEntry(
      dateTime: harvestDateTime,
      weightKg: _weight,
      pricePerKg: _price,
      grossIncome: _grossIncome,
      buyer: 'Tengkulak Margomulyo',
      note: _note.text.trim().isNotEmpty ? _note.text.trim() : null,
    );

    ref.read(harvestControllerProvider.notifier).add(entry);

    final savedWeight = _weight;
    final savedIncome = _grossIncome;

    setState(() {
      _selectedTab = 1;
      _weight = 0;
      _weightCtrl.text = '0';
      _note.clear();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Data panen ${FormatHelper.kg(savedWeight)} (${FormatHelper.rupiah(savedIncome)}) berhasil dicatat!',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.primary800,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
    widget.onSaved?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduleTourForCurrentSubTab(delay: const Duration(milliseconds: 450));
    });
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.danger600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Future<void> _showEditHarvestSheet(HarvestEntry entry) async {
    final updated = await showModalBottomSheet<HarvestEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditHarvestSheet(
        entry: entry,
        quickPrices: _quickPrices,
      ),
    );
    if (updated == null || !mounted) return;
    await ref.read(harvestControllerProvider.notifier).updateEntry(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Data panen ${FormatHelper.kg(updated.weightKg)} (${FormatHelper.rupiah(updated.grossIncome)}) diperbarui.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.primary800,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteHarvest(HarvestEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: Text(
          'Hapus Catatan Panen?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Catatan panen ${entry.date} (${FormatHelper.kg(entry.weightKg)} · ${FormatHelper.rupiah(entry.grossIncome)}) akan dihapus permanen.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            key: const Key('confirm-delete-harvest-button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Hapus',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.danger600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(harvestControllerProvider.notifier).remove(entry.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Catatan panen berhasil dihapus.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.primary800,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BottomNavTab>(activeTabProvider, (prev, next) {
      if (next == BottomNavTab.harvest && prev != BottomNavTab.harvest) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scheduleTourForCurrentSubTab();
        });
      }
    });

    final history = ref.watch(harvestControllerProvider);
    final role = ref.watch(userRoleProvider);
    final isReadOnlyPetani = role.isPetani;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pagePaddingX,
        AppSpacing.s4,
        AppSpacing.pagePaddingX,
        96,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          Text(
            isReadOnlyPetani ? 'Riwayat Panen & Kas' : 'Catat Hasil Panen',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            isReadOnlyPetani
                ? 'Mode Lihat Saja • Input pencatatan panen dilakukan oleh Pengelola'
                : 'Buku kas panen digital harian mandiri tanpa internet',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.s4),
          if (!isReadOnlyPetani) ...[
            KeyedSubtree(
              key: _tabsKey,
              child: SegmentedTabs(
                items: _tabs,
                value: _selectedTab,
                onChange: (index) {
                  _tourController.dismissActiveTour();
                  setState(() => _selectedTab = index);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _scheduleTourForCurrentSubTab(
                      delay: const Duration(milliseconds: 250),
                    );
                  });
                },
              ),
            ),
            const SizedBox(height: AppSpacing.sectionGap),
            if (_selectedTab == 0)
              _buildFormTab()
            else
              _buildHistoryTab(history, canModify: true),
          ] else ...[
            Container(
              key: _readOnlyBannerKey,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary100.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: AppColors.primary800,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Anda masuk sebagai Petani (Mode Lihat Saja). Pencatatan panen dikelola oleh Pengelola.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sectionGap),
            _buildHistoryTab(history, canModify: false),
          ],
        ],
      ),
    );
  }

  Widget _buildFormTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDateCard(),
        const SizedBox(height: AppSpacing.sectionGap),
        KeyedSubtree(
          key: _dateWeightKey,
          child: _buildWeightField(),
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        KeyedSubtree(
          key: _priceEstimateKey,
          child: _buildPriceField(),
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        _buildEstimateCard(),
        const SizedBox(height: AppSpacing.sectionGap),
        _buildNoteField(),
        const SizedBox(height: AppSpacing.s5),
        KeyedSubtree(
          key: _saveButtonKey,
          child: ActionButton(
            label: 'Simpan Data Panen',
            icon: Icons.save_rounded,
            variant: ActionVariant.primary,
            fullWidth: true,
            onPress: _isValid ? _save : null,
          ),
        ),
        const SizedBox(height: AppSpacing.s4),
        Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 16,
              color: AppColors.primary600,
            ),
            const SizedBox(width: AppSpacing.s2),
            Expanded(
              child: Text(
                'Tersimpan di basis data lokal HP (Aman tanpa sinyal internet)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHistoryTab(
    List<HarvestEntry> history, {
    required bool canModify,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Ringkasan Akumulasi Panen & Penjualan
        Row(
          key: _summaryRowKey,
          children: [
            Expanded(
              child: NeuSurface(
                variant: NeuVariant.raised,
                radius: AppRadius.tile,
                padding: const EdgeInsets.all(AppSpacing.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.primary100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.eco_rounded,
                            color: AppColors.primary800,
                            size: 18,
                          ),
                        ),
                        const Spacer(),
                        const StatusBadge(
                          label: 'Total Petik',
                          tone: StatusTone.success,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s3),
                    Text(
                      'TOTAL PANEN',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.04 * 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          _totalHistoryWeight(history)
                              .toStringAsFixed(1)
                              .replaceAll('.', ','),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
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
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s3),
            Expanded(
              child: NeuSurface(
                variant: NeuVariant.raised,
                radius: AppRadius.tile,
                padding: const EdgeInsets.all(AppSpacing.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.primary100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.payments_rounded,
                            color: AppColors.primary800,
                            size: 18,
                          ),
                        ),
                        const Spacer(),
                        const StatusBadge(
                          label: 'Kas Masuk',
                          tone: StatusTone.info,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s3),
                    Text(
                      'TOTAL PENJUALAN',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.04 * 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      FormatHelper.rupiah(_totalHistoryIncome(history)),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),

        // Catatan harga rata-rata
        NeuSurface(
          variant: NeuVariant.inset,
          radius: AppRadius.tile,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(
                Icons.insights_rounded,
                size: 16,
                color: AppColors.primary600,
              ),
              const SizedBox(width: AppSpacing.s2),
              Expanded(
                child: Text(
                  '${history.length} transaksi tercatat • Rata-rata: ${FormatHelper.rupiahPerKg(_avgHistoryPrice(history))}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        // Header Daftar Transaksi + Tombol Sortir (Opsi 2)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Catatan Riwayat Petik & Kas',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${history.length} Entri tercatat',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            NeuSurface(
              key: _sortButtonKey,
              variant: NeuVariant.raised,
              radius: AppRadius.pill,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  onTap: _showSortBottomSheet,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.swap_vert_rounded,
                          size: 16,
                          color: AppColors.primary600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _currentSort.label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary800,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.expand_more_rounded,
                          size: 16,
                          color: AppColors.primary800,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),

        // List item riwayat
        if (history.isEmpty)
          NeuSurface(
            variant: NeuVariant.raised,
            radius: AppRadius.card,
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            child: Center(
              child: Column(
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 40,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  Text(
                    'Belum ada catatan panen.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    'Gunakan tab Catat Panen untuk menambah data.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ..._sortHistory(history)
              .map((entry) => _buildHistoryCard(entry, canModify: canModify)),

        const SizedBox(height: AppSpacing.s4),
        Row(
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 16,
              color: AppColors.textMuted,
            ),
            const SizedBox(width: AppSpacing.s2),
            Expanded(
              child: Text(
                'Data panen tersimpan di sesi ini dan siap disinkronkan ke server',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<HarvestEntry> _sortHistory(List<HarvestEntry> list) {
    final copy = List<HarvestEntry>.from(list);
    switch (_currentSort) {
      case HarvestSort.newest:
        copy.sort((a, b) => b.dateTime.compareTo(a.dateTime));
        break;
      case HarvestSort.highestIncome:
        copy.sort((a, b) => b.grossIncome.compareTo(a.grossIncome));
        break;
      case HarvestSort.highestWeight:
        copy.sort((a, b) => b.weightKg.compareTo(a.weightKg));
        break;
    }
    return copy;
  }

  void _showSortBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePaddingX,
          AppSpacing.s3,
          AppSpacing.pagePaddingX,
          AppSpacing.s6,
        ),
        decoration: const BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.card),
          ),
        ),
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
            const SizedBox(height: AppSpacing.s4),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primary100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.swap_vert_rounded,
                    color: AppColors.primary800,
                    size: 22,
                  ),
                ),
                const SizedBox(width: AppSpacing.s3),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Urutkan Riwayat',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Pilih susunan tampilan catatan panen & kas',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s4),
            for (final option in HarvestSort.values) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s2),
                child: NeuSurface(
                  variant: option == _currentSort
                      ? NeuVariant.raised
                      : NeuVariant.flat,
                  radius: AppRadius.tile,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      onTap: () {
                        setState(() => _currentSort = option);
                        Navigator.of(ctx).pop();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s3,
                          vertical: AppSpacing.s3,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: option == _currentSort
                                    ? AppColors.primary100
                                    : AppColors.surfaceInset,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                option.icon,
                                size: 18,
                                color: option == _currentSort
                                    ? AppColors.primary800
                                    : AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.s3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    option.label,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: option == _currentSort
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: option == _currentSort
                                          ? AppColors.primary800
                                          : AppColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    option.subtitle,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w400,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (option == _currentSort)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.primary600,
                                size: 20,
                              )
                            else
                              const Icon(
                                Icons.radio_button_unchecked_rounded,
                                color: AppColors.textMuted,
                                size: 20,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryCard(
    HarvestEntry entry, {
    required bool canModify,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s3),
      child: NeuSurface(
        variant: NeuVariant.raised,
        radius: AppRadius.card,
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Baris atas: Tanggal + Pembeli/Badge
            Row(
              children: [
                const Icon(
                  Icons.event_note_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: AppSpacing.s1),
                Expanded(
                  child: Text(
                    entry.date,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                if (entry.buyer != null)
                  StatusBadge(
                    label: entry.buyer!,
                    tone: StatusTone.success,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.s3),

            // Baris tengah: Nilai rupiah + rincian berat x harga
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        FormatHelper.rupiah(entry.grossIncome),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${FormatHelper.kg(entry.weightKg)} × ${FormatHelper.rupiah(entry.pricePerKg)}',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primary100,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: AppColors.primary800,
                      ),
                      Text(
                        FormatHelper.kg(entry.weightKg),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Catatan (jika ada)
            if (entry.note != null && entry.note!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.s3),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.s3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceInset,
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.sticky_note_2_rounded,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.s2),
                    Expanded(
                      child: Text(
                        entry.note!,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (canModify) ...[
              const SizedBox(height: AppSpacing.s3),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _CardActionPill(
                    key: Key('edit-harvest-${entry.id}'),
                    icon: Icons.edit_outlined,
                    label: 'Ubah',
                    color: AppColors.primary800,
                    backgroundColor: AppColors.primary100.withValues(alpha: 0.65),
                    onTap: () => _showEditHarvestSheet(entry),
                  ),
                  const SizedBox(width: AppSpacing.s2),
                  _CardActionPill(
                    key: Key('delete-harvest-${entry.id}'),
                    icon: Icons.delete_outline_rounded,
                    label: 'Hapus',
                    color: AppColors.danger600,
                    backgroundColor: const Color(0xFFFDE8E8),
                    onTap: () => _confirmDeleteHarvest(entry),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDateCard() {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.card,
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary100,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.calendar_month_rounded,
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
                  'TANGGAL PANEN',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatTanggalPanjang(_date),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.s2),
          Material(
            color: AppColors.surfaceInset,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _pickDate,
              child: const SizedBox(
                width: AppSpacing.tapTargetMin,
                height: AppSpacing.tapTargetMin,
                child: Icon(
                  Icons.expand_more_rounded,
                  color: AppColors.primary800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeightField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Berat Jamur Segar Dipanen',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const StatusBadge(label: 'Wajib', tone: StatusTone.info),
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
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Focus(
                  onFocusChange: (focused) {
                    if (focused && _weightCtrl.text.trim() == '0') {
                      _weightCtrl.clear();
                    } else if (!focused && _weightCtrl.text.trim().isEmpty) {
                      _weightCtrl.text = '0';
                      setState(() => _weight = 0);
                    }
                  },
                  child: TextField(
                    key: const ValueKey('harvest-weight-input'),
                    controller: _weightCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: '0',
                      hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                      ),
                    ),
                    onChanged: (val) {
                      final normalized = val.trim().replaceAll(',', '.');
                      final parsed = double.tryParse(normalized) ?? 0.0;
                      setState(() => _weight = parsed < 0 ? 0.0 : parsed);
                    },
                  ),
                ),
              ),
              Text(
                'Kg',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.s2),
        _helper(
          Icons.scale_rounded,
          'Timbang bersih hasil petik keranjang pagi ini',
        ),
      ],
    );
  }

  Widget _buildPriceField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Harga Jual per Kg',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              'Tengkulak / Pasar',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),
        CurrencyField(
          value: _price,
          onChange: (value) => setState(() => _price = value),
        ),
        const SizedBox(height: AppSpacing.s3),
        Row(
          children: [
            for (final price in _quickPrices)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.s2),
                child: AppChip(
                  label: '${price ~/ 1000}k',
                  selected: _price == price,
                  onPress: () => setState(() => _price = price),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.s2),
        _helper(
          Icons.sell_rounded,
          'Rata-rata harga borongan saat ini Rp 14.000 - Rp 16.500',
        ),
      ],
    );
  }

  Widget _buildEstimateCard() {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.card,
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Estimasi Pendapatan Kotor',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            '${FormatHelper.kg(_weight)} × ${FormatHelper.rupiah(_price)}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          Text(
            FormatHelper.rupiah(_grossIncome),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 36,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: AppColors.primary800,
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          Text(
            'Estimasi langsung dikonversi ke riwayat laba panen',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Catatan Kumbung & Kondisi Petik',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              '(Opsional)',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),
        NeuSurface(
          variant: NeuVariant.inset,
          radius: AppRadius.tile,
          padding: const EdgeInsets.all(AppSpacing.s4),
          child: TextField(
            controller: _note,
            maxLines: 4,
            cursorColor: AppColors.primary600,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
            decoration: const InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
            ),
          ),
        ),
      ],
    );
  }

  Widget _helper(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.textMuted),
        const SizedBox(width: AppSpacing.s2),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

const _namaHari = <String>[
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

const _namaBulan = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

/// Memastikan tanggal panen tidak melebihi hari kalender saat ini (tidak di masa depan).
bool isHarvestDateInFuture(DateTime date, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final targetDay = DateTime(date.year, date.month, date.day);
  final today = DateTime(ref.year, ref.month, ref.day);
  return targetDay.isAfter(today);
}

Future<DateTime?> _pickValidHarvestDate(
  BuildContext context,
  DateTime current,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final currentDay = DateTime(current.year, current.month, current.day);
  final initial = currentDay.isAfter(today) ? today : currentDay;
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: today,
  );
}

class _CardActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color backgroundColor;
  final VoidCallback onTap;

  const _CardActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.backgroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditHarvestSheet extends StatefulWidget {
  final HarvestEntry entry;
  final List<int> quickPrices;

  const _EditHarvestSheet({
    required this.entry,
    required this.quickPrices,
  });

  @override
  State<_EditHarvestSheet> createState() => _EditHarvestSheetState();
}

class _EditHarvestSheetState extends State<_EditHarvestSheet> {
  late DateTime _dateTime;
  late double _weight;
  late int _price;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _noteCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _dateTime = widget.entry.dateTime;
    _weight = widget.entry.weightKg;
    _price = widget.entry.pricePerKg;
    _weightCtrl = TextEditingController(
      text: widget.entry.weightKg == widget.entry.weightKg.roundToDouble()
          ? widget.entry.weightKg.toStringAsFixed(0)
          : widget.entry.weightKg.toString(),
    );
    _noteCtrl = TextEditingController(text: widget.entry.note ?? '');
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int get _previewIncome => (_weight * _price).round();

  Future<void> _pickDate() async {
    final picked = await _pickValidHarvestDate(context, _dateTime);
    if (picked != null) {
      setState(() {
        _dateTime = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _dateTime.hour,
          _dateTime.minute,
          _dateTime.second,
        );
        _errorText = null;
      });
    }
  }

  void _submit() {
    if (isHarvestDateInFuture(_dateTime)) {
      setState(
        () => _errorText = 'Tanggal panen tidak boleh melebihi hari ini.',
      );
      return;
    }
    if (_weight <= 0) {
      setState(() => _errorText = 'Berat panen harus lebih dari 0 Kg.');
      return;
    }

    final trimmedNote = _noteCtrl.text.trim();
    final updated = widget.entry.copyWith(
      dateTime: _dateTime,
      weightKg: _weight,
      pricePerKg: _price,
      grossIncome: _previewIncome,
      note: trimmedNote,
      clearNote: trimmedNote.isEmpty,
    );
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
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
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.edit_note_rounded,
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
                          'Ubah Catatan Panen',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'Koreksi tanggal, berat, harga, atau catatan panen',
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
                child: InkWell(
                  key: const Key('edit-harvest-date-button'),
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  onTap: _pickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s4,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_month_rounded,
                          size: 20,
                          color: AppColors.primary800,
                        ),
                        const SizedBox(width: AppSpacing.s3),
                        Expanded(
                          child: Text(
                            _formatTanggalPanjang(_dateTime),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.expand_more_rounded,
                          color: AppColors.primary800,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s3),
              Text(
                'Berat (Kg)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              NeuSurface(
                variant: NeuVariant.inset,
                radius: AppRadius.tile,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s4,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('edit-harvest-weight-input'),
                        controller: _weightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onChanged: (val) {
                          final normalized = val.trim().replaceAll(',', '.');
                          final parsed = double.tryParse(normalized) ?? 0.0;
                          setState(() {
                            _weight = parsed < 0 ? 0.0 : parsed;
                            _errorText = null;
                          });
                        },
                      ),
                    ),
                    Text(
                      'Kg',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.s3),
              Text(
                'Harga Jual per Kg',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              CurrencyField(
                value: _price,
                onChange: (value) => setState(() => _price = value),
              ),
              const SizedBox(height: AppSpacing.s2),
              Row(
                children: [
                  for (final price in widget.quickPrices)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.s2),
                      child: AppChip(
                        label: '${price ~/ 1000}k',
                        selected: _price == price,
                        onPress: () => setState(() => _price = price),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.s3),
              Text(
                'Catatan (Opsional)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              NeuSurface(
                variant: NeuVariant.inset,
                radius: AppRadius.tile,
                padding: const EdgeInsets.all(AppSpacing.s3),
                child: TextField(
                  key: const Key('edit-harvest-note-input'),
                  controller: _noteCtrl,
                  maxLines: 2,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Tulis catatan panen...',
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.s2),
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
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.s3),
                decoration: BoxDecoration(
                  color: AppColors.primary100.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Estimasi Pendapatan',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      FormatHelper.rupiah(_previewIncome),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.s4),
              ActionButton(
                key: const Key('save-edit-harvest-button'),
                label: 'Simpan Perubahan',
                icon: Icons.check_rounded,
                variant: ActionVariant.primary,
                fullWidth: true,
                onPress: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Kamis, 24 Okt 2024" (DESIGN.md §7).
String _formatTanggalPanjang(DateTime date) {
  final hari = _namaHari[date.weekday - 1];
  final bulan = _namaBulan[date.month - 1];
  return '$hari, ${date.day} $bulan ${date.year}';
}
