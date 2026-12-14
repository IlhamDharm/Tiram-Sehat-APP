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
import 'widgets/buyer_breakdown_card.dart';

enum HarvestSort {
  newest('Terbaru', 'Tanggal transaksi paling mutakhir', Icons.schedule_rounded),
  highestIncome('Omzet Terbesar', 'Nilai rupiah penjualan tertinggi', Icons.payments_rounded),
  highestWeight('Bobot Terbanyak', 'Kilogram petik/jual terbanyak', Icons.scale_rounded);

  final String label;
  final String subtitle;
  final IconData icon;
  const HarvestSort(this.label, this.subtitle, this.icon);
}

enum _HistoryTypeFilter {
  all('Semua'),
  harvest('Panen'),
  sale('Penjualan');

  final String label;
  const _HistoryTypeFilter(this.label);
}

/// Layar Transaksi: Catat Panen (Kg) + Penjualan Multi-Buyer (limit stok panen) + Riwayat & Kas.
class HarvestScreen extends ConsumerStatefulWidget {
  const HarvestScreen({super.key, this.onSaved});

  final VoidCallback? onSaved;

  @override
  ConsumerState<HarvestScreen> createState() => _HarvestScreenState();
}

class _HarvestScreenState extends ConsumerState<HarvestScreen> {
  static const _quickPrices = <int>[14000, 15000, 16000];
  static const _tabs = ['Catat Panen', 'Penjualan', 'Riwayat & Kas'];
  static const _customBuyerOption = '__custom_buyer__';
  static const _allBuyersOption = '__all_buyers__';

  int _selectedTab = 0;
  HarvestSort _currentSort = HarvestSort.newest;
  _HistoryTypeFilter _historyTypeFilter = _HistoryTypeFilter.all;
  String? _historyBuyerFilter;

  // Form Tab 0: Catat Panen (hanya berat Kg & catatan)
  late DateTime _harvestDate;
  double _harvestWeight = 0;
  late final TextEditingController _harvestWeightCtrl;
  late final TextEditingController _harvestNoteCtrl;

  // Form Tab 1: Penjualan (buyer + harga berbeda tiap buyer + limit stok)
  late DateTime _saleDate;
  String _selectedBuyer = 'Tengkulak Margo';
  bool _useCustomBuyer = false;
  late final TextEditingController _customBuyerCtrl;
  double _saleWeight = 0;
  int _salePrice = 15000;
  late final TextEditingController _saleWeightCtrl;
  late final TextEditingController _saleNoteCtrl;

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
    _harvestDate = DateTime.now();
    _harvestWeightCtrl = TextEditingController(text: '0');
    _harvestNoteCtrl = TextEditingController();

    _saleDate = DateTime.now();
    _customBuyerCtrl = TextEditingController();
    _saleWeightCtrl = TextEditingController(text: '0');
    _saleNoteCtrl = TextEditingController();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduleTourForCurrentSubTab();
    });
  }

  @override
  void dispose() {
    _tourController.dismissActiveTour();
    _harvestWeightCtrl.dispose();
    _harvestNoteCtrl.dispose();
    _customBuyerCtrl.dispose();
    _saleWeightCtrl.dispose();
    _saleNoteCtrl.dispose();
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
    } else if (_selectedTab == 2 || role.isPetani) {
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

  String get _effectiveSaleBuyer =>
      _useCustomBuyer ? _customBuyerCtrl.text.trim() : _selectedBuyer.trim();

  int get _saleGrossIncome => (_saleWeight * _salePrice).round();

  double _totalHarvestedWeight(List<HarvestEntry> history) => history
      .where((item) => item.countsTowardHarvestStock)
      .fold(0.0, (acc, item) => acc + item.weightKg);

  double _totalSoldWeight(List<HarvestEntry> history) => history
      .where((item) => item.countsTowardSoldStock)
      .fold(0.0, (acc, item) => acc + item.weightKg);

  int _totalHistoryIncome(List<HarvestEntry> history) => history
      .where((item) => item.countsTowardSoldStock)
      .fold(0, (acc, item) => acc + item.grossIncome);

  int _avgHistoryPrice(List<HarvestEntry> history) {
    final soldWeight = _totalSoldWeight(history);
    return soldWeight > 0
        ? (_totalHistoryIncome(history) / soldWeight).round()
        : 0;
  }

  Future<void> _pickHarvestDate() async {
    final picked = await _pickValidHarvestDate(context, _harvestDate);
    if (picked != null) {
      setState(() => _harvestDate = picked);
    }
  }

  Future<void> _pickSaleDate() async {
    final picked = await _pickValidHarvestDate(context, _saleDate);
    if (picked != null) {
      setState(() => _saleDate = picked);
    }
  }

  void _saveHarvestOnly() {
    if (isHarvestDateInFuture(_harvestDate)) {
      _showSnackBar('Tanggal panen tidak boleh melebihi hari ini.', isError: true);
      return;
    }
    if (_harvestWeight <= 0) {
      _showSnackBar('Berat hasil panen harus lebih dari 0 Kg.', isError: true);
      return;
    }

    final now = DateTime.now();
    final harvestDateTime = DateTime(
      _harvestDate.year,
      _harvestDate.month,
      _harvestDate.day,
      now.hour,
      now.minute,
      now.second,
    );

    final entry = HarvestEntry(
      dateTime: harvestDateTime,
      transactionType: HarvestTransactionType.harvest,
      weightKg: _harvestWeight,
      pricePerKg: 0,
      grossIncome: 0,
      buyer: null,
      note: _harvestNoteCtrl.text.trim().isNotEmpty
          ? _harvestNoteCtrl.text.trim()
          : null,
    );

    ref.read(harvestControllerProvider.notifier).add(entry);

    final savedWeight = _harvestWeight;
    setState(() {
      _selectedTab = 1;
      _harvestWeight = 0;
      _harvestWeightCtrl.text = '0';
      _harvestNoteCtrl.clear();
    });

    _showSnackBar(
      'Hasil panen ${FormatHelper.kg(savedWeight)} dicatat! Lanjutkan pembagian penjualan ke pembeli.',
    );
    widget.onSaved?.call();
  }

  void _saveSale(HarvestStockSummary stock) {
    if (isHarvestDateInFuture(_saleDate)) {
      _showSnackBar('Tanggal penjualan tidak boleh melebihi hari ini.', isError: true);
      return;
    }
    final buyerName = _effectiveSaleBuyer;
    if (buyerName.isEmpty) {
      _showSnackBar('Pilih atau isi nama pembeli / tengkulak terlebih dahulu.', isError: true);
      return;
    }
    if (_saleWeight <= 0) {
      _showSnackBar('Berat penjualan harus lebih dari 0 Kg.', isError: true);
      return;
    }
    if (_saleWeight > stock.availableKg + 1e-6) {
      _showSnackBar(
        'Jumlah penjualan (${FormatHelper.kg(_saleWeight)}) melebihi sisa stok panen (${FormatHelper.kg(stock.availableKg)}).',
        isError: true,
      );
      return;
    }
    if (_salePrice <= 0) {
      _showSnackBar('Harga jual per Kg harus lebih dari Rp 0.', isError: true);
      return;
    }

    final now = DateTime.now();
    final saleDateTime = DateTime(
      _saleDate.year,
      _saleDate.month,
      _saleDate.day,
      now.hour,
      now.minute,
      now.second,
    );

    final entry = HarvestEntry(
      dateTime: saleDateTime,
      transactionType: HarvestTransactionType.sale,
      weightKg: _saleWeight,
      pricePerKg: _salePrice,
      grossIncome: _saleGrossIncome,
      buyer: buyerName,
      note: _saleNoteCtrl.text.trim().isNotEmpty
          ? _saleNoteCtrl.text.trim()
          : null,
    );

    ref.read(harvestControllerProvider.notifier).add(entry);

    final savedWeight = _saleWeight;
    final savedIncome = _saleGrossIncome;
    final remaining = (stock.availableKg - savedWeight).clamp(0.0, stock.availableKg);

    setState(() {
      _saleWeight = 0;
      _saleWeightCtrl.text = '0';
      _saleNoteCtrl.clear();
      if (remaining <= 0.001) {
        _selectedTab = 2;
      }
    });

    final msg = remaining > 0.001
        ? 'Terjual ${FormatHelper.kg(savedWeight)} ke $buyerName (${FormatHelper.rupiah(savedIncome)}). Sisa stok: ${FormatHelper.kg(remaining)}'
        : 'Terjual ${FormatHelper.kg(savedWeight)} ke $buyerName (${FormatHelper.rupiah(savedIncome)}). Seluruh stok terjual!';
    _showSnackBar(msg);
    widget.onSaved?.call();
    if (remaining <= 0.001) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduleTourForCurrentSubTab(delay: const Duration(milliseconds: 450));
      });
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: isError ? AppColors.danger600 : AppColors.primary800,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Future<void> _showEditHarvestSheet(HarvestEntry entry) async {
    final allEntries = ref.read(harvestControllerProvider);
    final stockExcludingThis =
        computeHarvestStockSummary(allEntries, excludeId: entry.id);
    final buyerDir = ref.read(harvestBuyerDirectoryProvider);
    final updated = await showModalBottomSheet<HarvestEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _EditTransactionSheet(
        entry: entry,
        quickPrices: _quickPrices,
        buyerOptions: buyerDir.buyers,
        stockExcludingThis: stockExcludingThis,
      ),
    );
    if (updated == null || !mounted) return;
    await ref.read(harvestControllerProvider.notifier).updateEntry(updated);
    if (!mounted) return;
    _showSnackBar(
      updated.isHarvestRecord
          ? 'Catatan panen ${FormatHelper.kg(updated.weightKg)} diperbarui.'
          : 'Penjualan ke ${updated.buyer ?? '-'} (${FormatHelper.kg(updated.weightKg)} · ${FormatHelper.rupiah(updated.grossIncome)}) diperbarui.',
    );
  }

  Future<void> _confirmDeleteHarvest(HarvestEntry entry) async {
    if (entry.isHarvestRecord) {
      final allEntries = ref.read(harvestControllerProvider);
      final stockWithoutThis =
          computeHarvestStockSummary(allEntries, excludeId: entry.id);
      if (stockWithoutThis.totalSoldKg >
          stockWithoutThis.totalHarvestedKg + 1e-6) {
        _showSnackBar(
          'Tidak dapat menghapus catatan panen ini karena stoknya sudah tercatat terjual.',
          isError: true,
        );
        return;
      }
    }

    final summaryText = entry.isHarvestRecord
        ? 'Catatan panen ${entry.date} (${FormatHelper.kg(entry.weightKg)})'
        : 'Penjualan ${entry.date} ke ${entry.buyer ?? '-'} (${FormatHelper.kg(entry.weightKg)} · ${FormatHelper.rupiah(entry.grossIncome)})';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: Text(
          'Hapus Transaksi?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          '$summaryText akan dihapus permanen.',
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
    _showSnackBar('Catatan transaksi berhasil dihapus.');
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
    final stock = ref.watch(harvestStockSummaryProvider);
    final buyerDir = ref.watch(harvestBuyerDirectoryProvider);
    final buyerStats = ref.watch(harvestBuyerAnalyticsProvider);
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
            isReadOnlyPetani ? 'Riwayat Transaksi & Kas' : 'Transaksi',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            isReadOnlyPetani
                ? 'Mode Lihat Saja • Pencatatan panen & penjualan dikelola oleh Pengelola'
                : 'Catat hasil panen harian dan distribusi penjualan ke tiap pembeli',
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
              _buildHarvestTab(stock)
            else if (_selectedTab == 1)
              _buildSaleTab(stock, buyerDir.buyers, buyerDir.lastPrices)
            else
              _buildHistoryTab(
                history,
                stock,
                buyerStats: buyerStats,
                buyerOptions: buyerDir.buyers,
                canModify: true,
              ),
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
                      'Anda masuk sebagai Petani (Mode Lihat Saja). Pencatatan transaksi dikelola oleh Pengelola.',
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
            _buildHistoryTab(
              history,
              stock,
              buyerStats: buyerStats,
              buyerOptions: buyerDir.buyers,
              canModify: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHarvestTab(HarvestStockSummary stock) {
    final previewTotalStock = stock.availableKg + _harvestWeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDateCard(
          label: 'TANGGAL PANEN',
          date: _harvestDate,
          onPick: _pickHarvestDate,
          buttonKey: const Key('harvest-date-button'),
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        KeyedSubtree(
          key: _dateWeightKey,
          child: _buildWeightInputCard(
            title: 'Berat Jamur Segar Dipanen',
            badgeLabel: 'Wajib',
            controller: _harvestWeightCtrl,
            inputKey: const ValueKey('harvest-weight-input'),
            helperText:
                'Catat total kilogram petik kumbung; pembagian ke pembeli dicatat di tab Penjualan.',
            onChangedWeight: (val) => setState(() => _harvestWeight = val),
          ),
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        KeyedSubtree(
          key: _priceEstimateKey,
          child: _buildHarvestStockPreviewCard(stock, previewTotalStock),
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        _buildNoteField(
          controller: _harvestNoteCtrl,
          label: 'Catatan Kumbung & Kondisi Petik',
          inputKey: const Key('harvest-note-input'),
        ),
        const SizedBox(height: AppSpacing.s5),
        KeyedSubtree(
          key: _saveButtonKey,
          child: ActionButton(
            key: const Key('save-harvest-button'),
            label: 'Simpan Hasil Panen',
            icon: Icons.save_rounded,
            variant: ActionVariant.primary,
            fullWidth: true,
            onPress: _harvestWeight > 0 ? _saveHarvestOnly : null,
          ),
        ),
        const SizedBox(height: AppSpacing.s4),
        _helper(
          Icons.check_circle_rounded,
          'Hasil panen langsung menambah stok siap jual di tab Penjualan',
        ),
      ],
    );
  }

  Widget _buildHarvestStockPreviewCard(
    HarvestStockSummary stock,
    double previewAvailable,
  ) {
    return NeuSurface(
      variant: NeuVariant.raised,
      radius: AppRadius.card,
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Stok Panen Siap Jual',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                label: 'Sisa: ${FormatHelper.kg(stock.availableKg)}',
                tone: stock.availableKg > 0
                    ? StatusTone.success
                    : StatusTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            '+ ${FormatHelper.kg(_harvestWeight)} masuk ke stok panen',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            FormatHelper.kg(previewAvailable),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 32,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: AppColors.primary800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Total stok tersedia setelah disimpan (siap dialokasikan per pembeli)',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaleTab(
    HarvestStockSummary stock,
    List<String> buyers,
    Map<String, int> lastPrices,
  ) {
    final available = stock.availableKg;
    final exceedsStock = _saleWeight > available + 1e-6;
    final buyerName = _effectiveSaleBuyer;
    final canSubmit =
        available > 0 &&
        buyerName.isNotEmpty &&
        _saleWeight > 0 &&
        !exceedsStock &&
        _salePrice > 0;
    final remainingAfter = (available - _saleWeight).clamp(0.0, available);
    final soldRatio = stock.totalHarvestedKg > 0
        ? (stock.totalSoldKg / stock.totalHarvestedKg).clamp(0.0, 1.0)
        : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Banner Stok Tersedia + Batas Penjualan
        NeuSurface(
          key: const Key('sale-stock-summary-card'),
          variant: NeuVariant.raised,
          radius: AppRadius.card,
          padding: const EdgeInsets.all(AppSpacing.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'STOK PANEN TERSEDIA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.04 * 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(
                    label: available > 0 ? 'Siap Dijual' : 'Stok Kosong',
                    tone: available > 0 ? StatusTone.success : StatusTone.warning,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                FormatHelper.kg(available),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: available > 0
                      ? AppColors.primary800
                      : AppColors.warning500,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Total Panen: ${FormatHelper.kg(stock.totalHarvestedKg)} • Terjual: ${FormatHelper.kg(stock.totalSoldKg)}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Container(
                  height: 6,
                  width: double.infinity,
                  color: const Color(0xFFDCE2DB),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: soldRatio,
                    child: Container(color: AppColors.primary600),
                  ),
                ),
              ),
              if (available <= 0) ...[
                const SizedBox(height: AppSpacing.s3),
                GestureDetector(
                  onTap: () => setState(() => _selectedTab = 0),
                  child: Text(
                    'Catat hasil panen terlebih dahulu di tab Catat Panen →',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        _buildDateCard(
          label: 'TANGGAL PENJUALAN',
          date: _saleDate,
          onPick: _pickSaleDate,
          buttonKey: const Key('sale-date-button'),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        // Pemilihan Buyer / Tengkulak menggunakan Dropdown
        Text(
          'Pilih Pembeli / Tengkulak',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.s2),
        NeuSurface(
          variant: NeuVariant.inset,
          radius: AppRadius.tile,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const Key('sale-buyer-dropdown'),
              isExpanded: true,
              dropdownColor: AppColors.bg,
              icon: const Icon(
                Icons.expand_more_rounded,
                color: AppColors.primary800,
              ),
              value: _useCustomBuyer
                  ? _customBuyerOption
                  : (buyers.contains(_selectedBuyer)
                      ? _selectedBuyer
                      : (buyers.isNotEmpty ? buyers.first : _customBuyerOption)),
              items: [
                for (final buyer in buyers)
                  DropdownMenuItem<String>(
                    value: buyer,
                    child: Text(
                      buyer,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                DropdownMenuItem<String>(
                  value: _customBuyerOption,
                  child: Text(
                    'Pembeli Lainnya (Tambah Baru)...',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary800,
                    ),
                  ),
                ),
              ],
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  if (val == _customBuyerOption) {
                    _useCustomBuyer = true;
                  } else {
                    _useCustomBuyer = false;
                    _selectedBuyer = val;
                    final suggestedPrice = lastPrices[val];
                    if (suggestedPrice != null && suggestedPrice > 0) {
                      _salePrice = suggestedPrice;
                    }
                  }
                });
              },
            ),
          ),
        ),
        if (_useCustomBuyer) ...[
          const SizedBox(height: AppSpacing.s3),
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: TextField(
              key: const Key('sale-custom-buyer-input'),
              controller: _customBuyerCtrl,
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: 'Masukkan nama pembeli / mitra baru...',
                hintStyle: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sectionGap),

        // Berat Terjual dengan limit sisa stok
        _buildWeightInputCard(
          title: 'Berat Dijual ke ${buyerName.isEmpty ? "Pembeli" : buyerName}',
          badgeLabel: 'Maks ${FormatHelper.kg(available)}',
          badgeTone: exceedsStock ? StatusTone.danger : StatusTone.info,
          controller: _saleWeightCtrl,
          inputKey: const Key('sale-weight-input'),
          helperText: exceedsStock
              ? 'Melebihi sisa stok panen (${FormatHelper.kg(available)})! Kurangi berat atau tambah catatan panen.'
              : 'Membatasi penjualan agar tidak melebihi total hasil panen tersisa.',
          isErrorHelper: exceedsStock,
          onChangedWeight: (val) => setState(() => _saleWeight = val),
        ),
        if (available > 0) ...[
          const SizedBox(height: AppSpacing.s2),
          Wrap(
            spacing: AppSpacing.s2,
            runSpacing: AppSpacing.s2,
            children: [
              for (final preset in const [10.0, 20.0, 30.0])
                if (preset <= available + 1e-6)
                  AppChip(
                    label: '${preset.toInt()} Kg',
                    selected: (_saleWeight - preset).abs() < 0.01,
                    onPress: () {
                      setState(() {
                        _saleWeight = preset;
                        _saleWeightCtrl.text = preset.toInt().toString();
                      });
                    },
                  ),
              AppChip(
                key: const Key('sale-use-remaining-chip'),
                label: 'Semua Sisa (${FormatHelper.kg(available)})',
                selected: (_saleWeight - available).abs() < 0.01 && available > 0,
                onPress: () {
                  setState(() {
                    _saleWeight = available;
                    _saleWeightCtrl.text =
                        available == available.roundToDouble()
                            ? available.toInt().toString()
                            : available.toString();
                  });
                },
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sectionGap),

        // Harga Jual per Kg khusus buyer terpilih
        Row(
          children: [
            Expanded(
              child: Text(
                'Harga untuk ${buyerName.isEmpty ? "Pembeli" : buyerName}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              'Per Kg',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),
        CurrencyField(
          value: _salePrice,
          onChange: (value) => setState(() => _salePrice = value),
        ),
        const SizedBox(height: AppSpacing.s3),
        Wrap(
          spacing: AppSpacing.s2,
          runSpacing: AppSpacing.s2,
          children: [
            for (final price in _quickPrices)
              AppChip(
                label: '${price ~/ 1000}k',
                selected: _salePrice == price,
                onPress: () => setState(() => _salePrice = price),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        // Estimasi Kas Masuk
        NeuSurface(
          variant: NeuVariant.raised,
          radius: AppRadius.card,
          padding: const EdgeInsets.all(AppSpacing.cardPadding),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estimasi Kas Penjualan',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  '${FormatHelper.kg(_saleWeight)} × ${FormatHelper.rupiah(_salePrice)} (${buyerName.isEmpty ? "Pembeli" : buyerName})',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  FormatHelper.rupiah(_saleGrossIncome),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 34,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary800,
                  ),
                ),
                const SizedBox(height: AppSpacing.s2),
                Text(
                  'Sisa stok setelah penjualan ini: ${FormatHelper.kg(remainingAfter)}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sectionGap),

        _buildNoteField(
          controller: _saleNoteCtrl,
          label: 'Catatan Penjualan',
          inputKey: const Key('sale-note-input'),
        ),
        const SizedBox(height: AppSpacing.s5),
        ActionButton(
          key: const Key('save-sale-button'),
          label: 'Catat Penjualan',
          icon: Icons.point_of_sale_rounded,
          variant: ActionVariant.primary,
          fullWidth: true,
          onPress: canSubmit ? () => _saveSale(stock) : null,
        ),
      ],
    );
  }

  Widget _buildHistoryTab(
    List<HarvestEntry> history,
    HarvestStockSummary stock, {
    required List<BuyerSalesStat> buyerStats,
    required List<String> buyerOptions,
    required bool canModify,
  }) {
    final activeBuyerFilter = _historyBuyerFilter;
    final availableBuyerFilterNames = <String>[
      for (final s in buyerStats) s.buyerName,
      for (final b in buyerOptions)
        if (!buyerStats
            .any((s) => s.buyerName.toLowerCase() == b.toLowerCase()))
          b,
    ];
    final safeBuyerFilter = (activeBuyerFilter != null &&
            availableBuyerFilterNames.any(
              (b) => b.toLowerCase() == activeBuyerFilter.toLowerCase(),
            ))
        ? availableBuyerFilterNames.firstWhere(
            (b) => b.toLowerCase() == activeBuyerFilter.toLowerCase(),
          )
        : null;

    final visibleHistory = history.where((entry) {
      final matchesType = switch (_historyTypeFilter) {
        _HistoryTypeFilter.all => true,
        _HistoryTypeFilter.harvest => entry.isHarvestRecord,
        _HistoryTypeFilter.sale => !entry.isHarvestRecord,
      };
      if (!matchesType) return false;
      if (safeBuyerFilter != null) {
        if (!entry.countsTowardSoldStock) return false;
        final bName = (entry.buyer?.trim().isNotEmpty == true)
            ? entry.buyer!.trim()
            : 'Tengkulak Margo';
        return bName.toLowerCase() == safeBuyerFilter.toLowerCase();
      }
      return true;
    }).toList();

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
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _totalHarvestedWeight(history)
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
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sisa stok: ${FormatHelper.kg(stock.availableKg)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary600,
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
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        FormatHelper.rupiah(_totalHistoryIncome(history)),
                        maxLines: 1,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Terjual: ${FormatHelper.kg(_totalSoldWeight(history))}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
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
                  '${history.length} transaksi • Rata-rata jual: ${FormatHelper.rupiahPerKg(_avgHistoryPrice(history))}',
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

        if (buyerStats.isNotEmpty) ...[
          BuyerBreakdownCard(
            title: 'Hasil & Rasio per Pembeli',
            trailingText: '${buyerStats.length} Pembeli',
            stats: buyerStats,
            selectedBuyer: safeBuyerFilter,
            onSelectBuyer: (buyer) {
              setState(() {
                _historyBuyerFilter = buyer;
                if (buyer != null && _historyTypeFilter == _HistoryTypeFilter.harvest) {
                  _historyTypeFilter = _HistoryTypeFilter.all;
                }
              });
            },
          ),
          const SizedBox(height: AppSpacing.sectionGap),
        ],

        // Header Daftar Transaksi + Tombol Sortir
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
                    '${visibleHistory.length} Entri tercatat',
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

        // Filter jenis transaksi (Semua / Panen / Penjualan) & Dropdown Pembeli
        Wrap(
          spacing: AppSpacing.s2,
          runSpacing: AppSpacing.s2,
          children: [
            for (final filter in _HistoryTypeFilter.values)
              AppChip(
                key: Key('history-type-filter-${filter.name}'),
                label: filter.label,
                selected: _historyTypeFilter == filter,
                onPress: () => setState(() {
                  _historyTypeFilter = filter;
                  if (filter == _HistoryTypeFilter.harvest) {
                    _historyBuyerFilter = null;
                  }
                }),
              ),
          ],
        ),
        if (availableBuyerFilterNames.isNotEmpty &&
            _historyTypeFilter != _HistoryTypeFilter.harvest) ...[
          const SizedBox(height: AppSpacing.s3),
          NeuSurface(
            variant: NeuVariant.inset,
            radius: AppRadius.tile,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('history-buyer-filter-dropdown'),
                isExpanded: true,
                dropdownColor: AppColors.bg,
                icon: const Icon(
                  Icons.filter_list_rounded,
                  color: AppColors.primary800,
                ),
                value: safeBuyerFilter ?? _allBuyersOption,
                items: [
                  DropdownMenuItem<String>(
                    value: _allBuyersOption,
                    child: Text(
                      'Semua Pembeli / Tengkulak',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  for (final b in availableBuyerFilterNames)
                    DropdownMenuItem<String>(
                      value: b,
                      child: Text(
                        'Pembeli: $b',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary800,
                        ),
                      ),
                    ),
                ],
                onChanged: (val) {
                  setState(() {
                    _historyBuyerFilter =
                        (val == null || val == _allBuyersOption) ? null : val;
                  });
                },
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.s3),

        if (visibleHistory.isEmpty)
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
                    'Belum ada catatan transaksi.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    'Gunakan tab Catat Panen atau Penjualan untuk menambah data.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          ..._sortHistory(visibleHistory)
              .map((entry) => _buildHistoryCard(entry, canModify: canModify)),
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
                      'Pilih susunan tampilan catatan transaksi',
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
                            Icon(
                              option == _currentSort
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: option == _currentSort
                                  ? AppColors.primary600
                                  : AppColors.textMuted,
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
    final isHarvestOnly = entry.isHarvestRecord;
    final badgeLabel =
        isHarvestOnly ? 'Panen (Stok)' : (entry.buyer ?? 'Penjualan');

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s3),
      child: NeuSurface(
        variant: NeuVariant.raised,
        radius: AppRadius.card,
        padding: const EdgeInsets.all(AppSpacing.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                StatusBadge(
                  label: badgeLabel,
                  tone: isHarvestOnly ? StatusTone.info : StatusTone.success,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s3),

            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isHarvestOnly
                            ? '+ ${FormatHelper.kg(entry.weightKg)}'
                            : FormatHelper.rupiah(entry.grossIncome),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isHarvestOnly
                            ? 'Masuk stok hasil panen siap jual'
                            : '${FormatHelper.kg(entry.weightKg)} × ${FormatHelper.rupiah(entry.pricePerKg)}',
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
                    color: isHarvestOnly
                        ? AppColors.primary100
                        : const Color(0xFFEAF3FF),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isHarvestOnly
                            ? Icons.add_rounded
                            : Icons.local_shipping_outlined,
                        size: 14,
                        color: AppColors.primary800,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isHarvestOnly
                            ? FormatHelper.kg(entry.weightKg)
                            : 'Terjual ${FormatHelper.kg(entry.weightKg)}',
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

  Widget _buildDateCard({
    required String label,
    required DateTime date,
    required VoidCallback onPick,
    Key? buttonKey,
  }) {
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
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatTanggalPanjang(date),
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
              key: buttonKey,
              customBorder: const CircleBorder(),
              onTap: onPick,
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

  Widget _buildWeightInputCard({
    required String title,
    required String badgeLabel,
    StatusTone badgeTone = StatusTone.info,
    required TextEditingController controller,
    required Key inputKey,
    required String helperText,
    bool isErrorHelper = false,
    required ValueChanged<double> onChangedWeight,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            StatusBadge(label: badgeLabel, tone: badgeTone),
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
                    if (focused && controller.text.trim() == '0') {
                      controller.clear();
                    } else if (!focused && controller.text.trim().isEmpty) {
                      controller.text = '0';
                      onChangedWeight(0);
                    }
                  },
                  child: TextField(
                    key: inputKey,
                    controller: controller,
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
                      onChangedWeight(parsed < 0 ? 0.0 : parsed);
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
          isErrorHelper ? Icons.warning_amber_rounded : Icons.scale_rounded,
          helperText,
          color: isErrorHelper ? AppColors.danger600 : AppColors.textMuted,
        ),
      ],
    );
  }

  Widget _buildNoteField({
    required TextEditingController controller,
    required String label,
    Key? inputKey,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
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
            key: inputKey,
            controller: controller,
            maxLines: 3,
            cursorColor: AppColors.primary600,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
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

  Widget _helper(IconData icon, String text, {Color? color}) {
    final c = color ?? AppColors.textMuted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: c),
        const SizedBox(width: AppSpacing.s2),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: color != null ? FontWeight.w600 : FontWeight.w400,
              color: c,
            ),
          ),
        ),
      ],
    );
  }
}

/// Memastikan tanggal tidak melebihi hari kalender saat ini (tidak di masa depan).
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

class _EditTransactionSheet extends StatefulWidget {
  final HarvestEntry entry;
  final List<int> quickPrices;
  final List<String> buyerOptions;
  final HarvestStockSummary stockExcludingThis;

  const _EditTransactionSheet({
    required this.entry,
    required this.quickPrices,
    required this.buyerOptions,
    required this.stockExcludingThis,
  });

  @override
  State<_EditTransactionSheet> createState() => _EditTransactionSheetState();
}

class _EditTransactionSheetState extends State<_EditTransactionSheet> {
  static const _customBuyerOption = '__custom_edit_buyer__';
  late DateTime _dateTime;
  late double _weight;
  late int _price;
  late String _buyer;
  late bool _useCustomBuyer;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _buyerCtrl;
  late final TextEditingController _noteCtrl;
  String? _errorText;

  bool get _isHarvestOnly => widget.entry.isHarvestRecord;

  @override
  void initState() {
    super.initState();
    _dateTime = widget.entry.dateTime;
    _weight = widget.entry.weightKg;
    _price = widget.entry.pricePerKg;
    _buyer = widget.entry.buyer ?? 'Tengkulak Margo';
    _useCustomBuyer =
        _buyer.isNotEmpty && !widget.buyerOptions.contains(_buyer);
    _weightCtrl = TextEditingController(
      text: widget.entry.weightKg == widget.entry.weightKg.roundToDouble()
          ? widget.entry.weightKg.toStringAsFixed(0)
          : widget.entry.weightKg.toString(),
    );
    _buyerCtrl = TextEditingController(text: _buyer);
    _noteCtrl = TextEditingController(text: widget.entry.note ?? '');
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _buyerCtrl.dispose();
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
        () => _errorText = 'Tanggal tidak boleh melebihi hari ini.',
      );
      return;
    }
    if (_weight <= 0) {
      setState(() => _errorText = 'Berat harus lebih dari 0 Kg.');
      return;
    }

    if (_isHarvestOnly) {
      final minRequired = (widget.stockExcludingThis.totalSoldKg -
              widget.stockExcludingThis.totalHarvestedKg)
          .clamp(0.0, double.infinity);
      if (_weight + 1e-6 < minRequired) {
        setState(
          () => _errorText =
              'Berat panen minimal ${FormatHelper.kg(minRequired)} sesuai jumlah yang sudah terjual.',
        );
        return;
      }
    } else if (widget.entry.isSaleRecord) {
      final maxAllowed = widget.stockExcludingThis.availableKg;
      if (_weight > maxAllowed + 1e-6) {
        setState(
          () => _errorText =
              'Jumlah penjualan melebihi sisa stok panen (${FormatHelper.kg(maxAllowed)}).',
        );
        return;
      }
    }

    final cleanBuyer = _buyerCtrl.text.trim();
    if (!_isHarvestOnly && cleanBuyer.isEmpty) {
      setState(() => _errorText = 'Nama pembeli wajib diisi.');
      return;
    }
    if (!_isHarvestOnly && _price <= 0) {
      setState(() => _errorText = 'Harga jual per Kg harus lebih dari Rp 0.');
      return;
    }

    final trimmedNote = _noteCtrl.text.trim();
    final updated = widget.entry.copyWith(
      dateTime: _dateTime,
      weightKg: _weight,
      pricePerKg: _isHarvestOnly ? 0 : _price,
      grossIncome: _isHarvestOnly ? 0 : _previewIncome,
      buyer: _isHarvestOnly ? null : cleanBuyer,
      clearBuyer: _isHarvestOnly,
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
                          _isHarvestOnly
                              ? 'Ubah Catatan Panen'
                              : 'Ubah Catatan Penjualan',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          _isHarvestOnly
                              ? 'Koreksi tanggal, berat panen, atau catatan'
                              : 'Koreksi pembeli, tanggal, berat, harga, atau catatan',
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
              if (!_isHarvestOnly) ...[
                const SizedBox(height: AppSpacing.s3),
                Text(
                  'Pembeli / Tengkulak',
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
                    horizontal: AppSpacing.s3,
                    vertical: 2,
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: const Key('edit-harvest-buyer-dropdown'),
                      isExpanded: true,
                      dropdownColor: AppColors.bg,
                      icon: const Icon(
                        Icons.expand_more_rounded,
                        color: AppColors.primary800,
                      ),
                      value: _useCustomBuyer
                          ? _customBuyerOption
                          : (widget.buyerOptions.contains(_buyer)
                              ? _buyer
                              : _customBuyerOption),
                      items: [
                        for (final b in widget.buyerOptions)
                          DropdownMenuItem<String>(
                            value: b,
                            child: Text(
                              b,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        DropdownMenuItem<String>(
                          value: _customBuyerOption,
                          child: Text(
                            'Pembeli Lainnya...',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary800,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        if (val == null) return;
                        setState(() {
                          _errorText = null;
                          if (val == _customBuyerOption) {
                            _useCustomBuyer = true;
                          } else {
                            _useCustomBuyer = false;
                            _buyer = val;
                            _buyerCtrl.text = val;
                          }
                        });
                      },
                    ),
                  ),
                ),
                if (_useCustomBuyer) ...[
                  const SizedBox(height: 8),
                  NeuSurface(
                    variant: NeuVariant.inset,
                    radius: AppRadius.tile,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.s3,
                      vertical: 4,
                    ),
                    child: TextField(
                      key: const Key('edit-harvest-buyer-input'),
                      controller: _buyerCtrl,
                      onChanged: (_) => setState(() => _errorText = null),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Nama pembeli...',
                      ),
                    ),
                  ),
                ],
              ],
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
              if (!_isHarvestOnly) ...[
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
                Wrap(
                  spacing: AppSpacing.s2,
                  runSpacing: AppSpacing.s2,
                  children: [
                    for (final price in widget.quickPrices)
                      AppChip(
                        label: '${price ~/ 1000}k',
                        selected: _price == price,
                        onPress: () => setState(() => _price = price),
                      ),
                  ],
                ),
              ],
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
                    hintText: 'Tulis catatan...',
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
              if (!_isHarvestOnly) ...[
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
              ],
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

/// "Kamis, 24 Okt 2024" (DESIGN.md §7).
String _formatTanggalPanjang(DateTime date) {
  final hari = _namaHari[date.weekday - 1];
  final bulan = _namaBulan[date.month - 1];
  return '$hari, ${date.day} $bulan ${date.year}';
}
