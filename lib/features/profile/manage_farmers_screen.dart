import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/auth/auth_session.dart';
import '../../core/components/farmer_cap_icon.dart';
import '../../core/components/neu_surface.dart';
import '../../core/network/api_providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/tour/tour_content.dart';
import '../../core/tour/tour_controller.dart';
import '../../core/tour/tour_id.dart';
import '../../core/tour/tour_step.dart';

class ManagedFarmerItem {
  final String id;
  final String name;
  final String phone;
  final String? farmerId;
  final String status;
  final bool isActive;
  final List<KumbungInfo> kumbungs;

  const ManagedFarmerItem({
    required this.id,
    required this.name,
    required this.phone,
    this.farmerId,
    this.status = 'active',
    this.isActive = true,
    this.kumbungs = const [],
  });

  factory ManagedFarmerItem.fromJson(Map<String, dynamic> json) {
    final rawKumbungs = json['kumbungs'] as List<dynamic>? ?? const [];
    final parsedStatus = json['status']?.toString() ?? 'active';
    final parsedActive = json['is_active'] is bool
        ? json['is_active'] as bool
        : parsedStatus == 'active';
    return ManagedFarmerItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Petani',
      phone: json['phone']?.toString() ?? '-',
      farmerId: json['farmer_id']?.toString(),
      status: parsedStatus,
      isActive: parsedActive,
      kumbungs: rawKumbungs
          .whereType<Map<String, dynamic>>()
          .map(KumbungInfo.fromJson)
          .toList(),
    );
  }
}

/// Halaman Kelola Akun Petani (Khusus Role Pengelola).
/// Menampilkan daftar akun petani di bawah naungan pengelola,
/// sekaligus menambah/menautkan akun petani ke kumbung.
class ManageFarmersScreen extends ConsumerStatefulWidget {
  const ManageFarmersScreen({super.key});

  @override
  ConsumerState<ManageFarmersScreen> createState() =>
      _ManageFarmersScreenState();
}

class _ManageFarmersScreenState extends ConsumerState<ManageFarmersScreen> {
  bool _loading = true;
  String? _error;
  List<ManagedFarmerItem> _farmers = const [];

  late final FeatureTourController _tourController;
  final GlobalKey _firstCardKey = GlobalKey();
  final GlobalKey _firstCardActionsKey = GlobalKey();
  final GlobalKey _addFarmerFabKey = GlobalKey();
  bool _tourScheduled = false;

  @override
  void initState() {
    super.initState();
    _tourController = ref.read(featureTourControllerProvider);
    _loadFarmers();
  }

  @override
  void dispose() {
    _tourController.dismissActiveTour();
    super.dispose();
  }

  List<TourStep> _buildTourSteps() {
    return TourContent.buildManageFarmersSteps(
      firstCardKey: _firstCardKey,
      cardActionsKey: _firstCardActionsKey,
      addFabKey: _addFarmerFabKey,
    );
  }

  void _scheduleTourIfReady() {
    if (_tourScheduled || _loading || _error != null) return;
    _tourScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.manageFarmers,
        steps: _buildTourSteps(),
      );
    });
  }

  Future<void> _loadFarmers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    if (!api.hasToken) {
      setState(() {
        _loading = false;
        _error = 'Silakan login sebagai Pengelola untuk melihat daftar petani.';
      });
      return;
    }
    try {
      final res = await api.get('/api/v1/kumbungs/farmers');
      if (!mounted) return;
      if (res.error != null) {
        setState(() {
          _loading = false;
          _error = res.error!.message;
        });
        return;
      }
      final list = (res.data as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ManagedFarmerItem.fromJson)
          .toList();
      setState(() {
        _farmers = list;
        _loading = false;
      });
      _scheduleTourIfReady();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat daftar akun petani dari server ($e).';
      });
    }
  }

  Future<void> _openAddFarmerDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: '123456');
    final kumbungs = ref.read(currentUserProvider)?.kumbungs ?? const [];
    final selectedKumbungIds = <String>{
      if (kumbungs.isNotEmpty) kumbungs.first.id,
    };
    String? dialogErr;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          title: Text(
            'Tambah / Tautkan Petani',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap Petani',
                    hintText: 'Contoh: Budi Santoso',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WhatsApp',
                    hintText: 'Contoh: 081234567890',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'PIN Awal (4–8 angka)',
                  ),
                ),
                if (kumbungs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Tugas di Kumbung (boleh lebih dari 1)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _KumbungMultiSelectDropdown(
                    kumbungs: kumbungs,
                    selectedIds: selectedKumbungIds,
                    onToggle: (kumbungId) {
                      setDialogState(() {
                        if (selectedKumbungIds.contains(kumbungId)) {
                          selectedKumbungIds.remove(kumbungId);
                        } else {
                          selectedKumbungIds.add(kumbungId);
                        }
                      });
                    },
                  ),
                ],
                if (dialogErr != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogErr!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.danger600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: AppColors.primary800),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final phone = phoneCtrl.text.trim();
                final pin = pinCtrl.text.trim();
                if (name.length < 2 || phone.length < 8 || pin.length < 4) {
                  setDialogState(
                    () => dialogErr = 'Lengkapi nama, nomor WA, dan PIN (min 4 angka).',
                  );
                  return;
                }
                try {
                  final api = ref.read(apiClientProvider);
                  final res = await api.post(
                    '/api/v1/kumbungs/farmers',
                    body: {
                      'name': name,
                      'phone': phone,
                      'pin': pin,
                      'kumbung_ids': selectedKumbungIds.toList(),
                    },
                  );
                  if (res.error != null) {
                    setDialogState(() => dialogErr = res.error!.message);
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } catch (_) {
                  setDialogState(() => dialogErr = 'Tidak dapat terhubung ke server.');
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      await _loadFarmers();
    }
  }

  Future<void> _openEditFarmerDialog(ManagedFarmerItem farmer) async {
    final nameCtrl = TextEditingController(text: farmer.name);
    final phoneCtrl = TextEditingController(
      text: farmer.phone == '-' ? '' : farmer.phone,
    );
    final pinCtrl = TextEditingController();
    final kumbungs = ref.read(currentUserProvider)?.kumbungs ?? const [];
    final selectedKumbungIds = farmer.kumbungs.map((k) => k.id).toSet();
    String? dialogErr;

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          title: Text(
            'Edit Akun Petani',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap Petani',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Nomor WA / HP',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 8,
                  decoration: const InputDecoration(
                    labelText: 'PIN / Password Baru (opsional)',
                    hintText: 'Kosongkan jika tidak mengubah PIN',
                    counterText: '',
                  ),
                ),
                if (kumbungs.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Tugas di Kumbung (akses pindah kumbung)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _KumbungMultiSelectDropdown(
                    kumbungs: kumbungs,
                    selectedIds: selectedKumbungIds,
                    onToggle: (kumbungId) {
                      setDialogState(() {
                        if (selectedKumbungIds.contains(kumbungId)) {
                          selectedKumbungIds.remove(kumbungId);
                        } else {
                          selectedKumbungIds.add(kumbungId);
                        }
                      });
                    },
                  ),
                ],
                if (dialogErr != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogErr!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.danger600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: AppColors.primary800),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final phone = phoneCtrl.text.trim();
                final pin = pinCtrl.text.trim();
                if (name.length < 2 || phone.length < 8) {
                  setDialogState(
                    () => dialogErr =
                        'Lengkapi nama (min 2 huruf) dan nomor WA (min 8 angka).',
                  );
                  return;
                }
                if (pin.isNotEmpty && (pin.length < 4 || pin.length > 8)) {
                  setDialogState(
                    () => dialogErr = 'PIN / Password baru harus 4–8 angka.',
                  );
                  return;
                }
                try {
                  final api = ref.read(apiClientProvider);
                  final body = <String, dynamic>{
                    'name': name,
                    'phone': phone,
                    if (farmer.farmerId != null) 'farmer_id': farmer.farmerId,
                    'kumbung_ids': selectedKumbungIds.toList(),
                  };
                  if (pin.isNotEmpty) {
                    body['pin'] = pin;
                  }
                  final res = await api.patch(
                    '/api/v1/kumbungs/farmers/${farmer.id}',
                    body: body,
                  );
                  if (res.error != null) {
                    setDialogState(() => dialogErr = res.error!.message);
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } catch (_) {
                  setDialogState(() => dialogErr = 'Tidak dapat terhubung ke server.');
                }
              },
              child: const Text('Simpan Perubahan'),
            ),
          ],
        ),
      ),
    );

    if (updated == true) {
      await _loadFarmers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Data petani ${nameCtrl.text.trim()} diperbarui.'),
        ),
      );
    }
  }

  Future<void> _toggleFarmerStatus(ManagedFarmerItem farmer) async {
    final targetActive = !farmer.isActive;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg,
        title: Text(
          targetActive ? 'Aktifkan Kembali Petani?' : 'Nonaktifkan Petani?',
        ),
        content: Text(
          targetActive
              ? 'Aktifkan kembali akun "${farmer.name}" agar dapat mengakses kumbung Anda?'
              : 'Nonaktifkan akun "${farmer.name}"? Akun tetap tercatat di daftar dan dapat diaktifkan kembali kapan saja.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  targetActive ? AppColors.primary800 : AppColors.danger600,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(targetActive ? 'Aktifkan' : 'Nonaktifkan'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final api = ref.read(apiClientProvider);
      final res = await api.patch(
        '/api/v1/kumbungs/farmers/${farmer.id}/status',
        body: {'is_active': targetActive},
      );
      if (res.error == null) {
        await _loadFarmers();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor:
                  targetActive ? AppColors.primary800 : AppColors.textSecondary,
              content: Text(
                targetActive
                    ? 'Akun "${farmer.name}" telah diaktifkan kembali.'
                    : 'Akun "${farmer.name}" telah dinonaktifkan.',
              ),
            ),
          );
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        elevation: 0,
        title: Text(
          'Kelola Akun Petani',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Panduan Halaman',
            onPressed: () => _tourController.replayTour(
              context: context,
              tourId: TourId.manageFarmers,
              steps: _buildTourSteps(),
            ),
            icon: const Icon(
              Icons.help_outline_rounded,
              color: AppColors.primary800,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: _addFarmerFabKey,
        backgroundColor: AppColors.primary800,
        foregroundColor: Colors.white,
        onPressed: _openAddFarmerDialog,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Tambah Petani'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _loadFarmers,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : _farmers.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Belum ada akun petani di bawah naungan Anda.\nKetuk "Tambah Petani" untuk mendaftarkan atau menautkan petani.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            color: AppColors.textMuted,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadFarmers,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
                        itemCount: _farmers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (ctx, i) {
                          final farmer = _farmers[i];
                          final isActive = farmer.isActive;
                          return Opacity(
                            opacity: isActive ? 1.0 : 0.72,
                            child: NeuSurface(
                              key: i == 0 ? _firstCardKey : null,
                              variant: isActive
                                  ? NeuVariant.raised
                                  : NeuVariant.inset,
                              radius: AppRadius.card,
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? AppColors.primary100
                                          : AppColors.surfaceInset,
                                      shape: BoxShape.circle,
                                    ),
                                    child: isActive
                                        ? const FarmerCapIcon(
                                            size: 24,
                                            color: AppColors.primary800,
                                          )
                                        : const Icon(
                                            Icons.person_off_rounded,
                                            color: AppColors.textMuted,
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                farmer.name,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts
                                                    .plusJakartaSans(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                  color: isActive
                                                      ? AppColors.textPrimary
                                                      : AppColors.textMuted,
                                                  decoration: isActive
                                                      ? null
                                                      : TextDecoration
                                                          .lineThrough,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isActive
                                                    ? AppColors.primary100
                                                    : AppColors.danger100,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                isActive ? 'Aktif' : 'Nonaktif',
                                                style: GoogleFonts
                                                    .plusJakartaSans(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isActive
                                                      ? AppColors.primary800
                                                      : AppColors.danger600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${farmer.phone}${farmer.farmerId != null ? ' • ${farmer.farmerId}' : ''}',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 12,
                                            color: isActive
                                                ? AppColors.textSecondary
                                                : AppColors.textMuted,
                                          ),
                                        ),
                                        if (farmer.kumbungs.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: farmer.kumbungs
                                                .map(
                                                  (k) => Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: isActive
                                                          ? AppColors.primary100
                                                          : AppColors
                                                              .surfaceInset,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                    ),
                                                    child: Text(
                                                      k.name,
                                                      style: GoogleFonts
                                                          .plusJakartaSans(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: isActive
                                                            ? AppColors
                                                                .primary800
                                                            : AppColors
                                                                .textMuted,
                                                      ),
                                                    ),
                                                  ),
                                                )
                                                .toList(),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  const Divider(
                                    height: 1,
                                    color: AppColors.surfaceInset,
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    key: i == 0 ? _firstCardActionsKey : null,
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () =>
                                              _openEditFarmerDialog(farmer),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                AppColors.primary800,
                                            backgroundColor: AppColors.bg,
                                            minimumSize:
                                                const Size.fromHeight(42),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            side: const BorderSide(
                                              color: AppColors.surfaceInset,
                                              width: 1.2,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 18,
                                          ),
                                          label: Text(
                                            'Edit',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: TextButton.icon(
                                          onPressed: () =>
                                              _toggleFarmerStatus(farmer),
                                          style: TextButton.styleFrom(
                                            foregroundColor: isActive
                                                ? AppColors.danger600
                                                : AppColors.primary800,
                                            backgroundColor: isActive
                                                ? AppColors.danger100
                                                : AppColors.primary100,
                                            minimumSize:
                                                const Size.fromHeight(42),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          icon: Icon(
                                            isActive
                                                ? Icons.person_off_outlined
                                                : Icons
                                                    .person_add_alt_1_outlined,
                                            size: 18,
                                          ),
                                          label: Text(
                                            isActive
                                                ? 'Nonaktifkan'
                                                : 'Aktifkan',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}

/// Dropdown multi-pilih dengan daftar gulir terbatas agar pemilihan kumbung
/// tetap ringkas di dalam modal meskipun jumlah kumbung banyak.
class _KumbungMultiSelectDropdown extends StatefulWidget {
  final List<KumbungInfo> kumbungs;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;

  const _KumbungMultiSelectDropdown({
    required this.kumbungs,
    required this.selectedIds,
    required this.onToggle,
  });

  @override
  State<_KumbungMultiSelectDropdown> createState() =>
      _KumbungMultiSelectDropdownState();
}

class _KumbungMultiSelectDropdownState
    extends State<_KumbungMultiSelectDropdown> {
  bool _isExpanded = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedList = widget.kumbungs
        .where((k) => widget.selectedIds.contains(k.id))
        .toList();

    final String summaryText;
    final bool hasSelection = selectedList.isNotEmpty;
    if (!hasSelection) {
      summaryText = 'Pilih kumbung...';
    } else if (selectedList.length == 1) {
      summaryText = '${selectedList.first.name} (${selectedList.first.code})';
    } else {
      summaryText =
          '${selectedList.first.name} (${selectedList.first.code}) +${selectedList.length - 1} lainnya';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const Key('kumbung-dropdown-trigger'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isExpanded
                      ? AppColors.primary800
                      : AppColors.textMuted.withValues(alpha: 0.35),
                  width: _isExpanded ? 1.4 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight:
                            hasSelection ? FontWeight.w600 : FontWeight.w500,
                        color: hasSelection
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                  if (selectedList.length > 1) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary100,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        '${selectedList.length}',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    _isExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AppColors.primary800,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_isExpanded) ...[
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primary100),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 190),
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: widget.kumbungs.length > 4,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < widget.kumbungs.length; i++) ...[
                          if (i > 0)
                            const Divider(
                              height: 1,
                              color: AppColors.surfaceInset,
                            ),
                          _buildOptionTile(widget.kumbungs[i]),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOptionTile(KumbungInfo k) {
    final isSelected = widget.selectedIds.contains(k.id);
    return Material(
      color: isSelected
          ? AppColors.primary100.withValues(alpha: 0.65)
          : Colors.transparent,
      child: InkWell(
        onTap: () => widget.onToggle(k.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 20,
                color: isSelected ? AppColors.primary800 : AppColors.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${k.name} (${k.code})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? AppColors.primary800
                        : AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
