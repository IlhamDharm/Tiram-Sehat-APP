import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/auth/auth_session.dart';
import '../../core/network/api_providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/tour/tour_controller.dart';
import '../../core/components/app_header.dart';
import '../../core/components/bottom_nav.dart';
import '../home/home_screen.dart';
import '../home/presentation/providers/home_provider.dart';
import '../scan/scan_screen.dart';
import '../harvest/harvest_screen.dart';
import '../history/history_screen.dart';
import '../history/presentation/providers/history_provider.dart';
import '../profile/profile_sheet.dart';
import '../report/report_screen.dart';
import '../auth/login_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _lifecycleChannel =
      MethodChannel('com.example.tiram_sehat/app_lifecycle');
  static const _stackTabs = <BottomNavTab>[
    BottomNavTab.home,
    BottomNavTab.harvest,
    BottomNavTab.report,
    BottomNavTab.history,
  ];

  BottomNavTab _activeTab = BottomNavTab.home;
  final Set<BottomNavTab> _visitedTabs = {BottomNavTab.home};
  final GlobalKey _kumbungSwitcherKey = GlobalKey();
  final GlobalKey _profileButtonKey = GlobalKey();
  final GlobalKey _scanFabKey = GlobalKey();
  late final FeatureTourController _tourController;

  @override
  void initState() {
    super.initState();
    _tourController = ref.read(featureTourControllerProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(activeTabProvider.notifier).state = _activeTab;
      }
    });
  }

  @override
  void dispose() {
    _tourController.dismissActiveTour();
    super.dispose();
  }

  void _selectTab(BottomNavTab tab) {
    _tourController.dismissActiveTour();
    ref.read(activeTabProvider.notifier).state = tab;
    setState(() {
      _activeTab = tab;
      _visitedTabs.add(tab);
    });
  }

  Future<void> _handleReplayTour() async {
    if (_activeTab != BottomNavTab.home) {
      _selectTab(BottomNavTab.home);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    await _tourController.resetAllForCurrentUser();
  }

  Future<void> _openKumbungSwitcher() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final activeId = ref.read(activeKumbungIdProvider);
    final api = ref.read(apiClientProvider);

    List<KumbungInfo> kumbungs = user.kumbungs;
    if (api.hasToken) {
      try {
        final res = await api.get('/api/v1/kumbungs/mine');
        if (res.error == null && res.data is List<dynamic>) {
          kumbungs = (res.data as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(KumbungInfo.fromJson)
              .toList();
          await ref.read(authSessionManagerProvider).updateUserSession(
            user.copyWith(kumbungs: kumbungs),
          );
        }
      } catch (_) {}
    }

    if (!mounted) return;
    final scrollController = ScrollController();
    try {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.bg,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) {
          final maxSheetHeight = MediaQuery.sizeOf(ctx).height * 0.78;
          final isScrollableList = kumbungs.length > 4;

          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxSheetHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceInset,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          user.role.isPengelola
                              ? 'Kelola dan Pilih Kumbung'
                              : 'Pindah Kumbung (${user.role.label})',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user.role.isPengelola
                              ? 'Pilih kumbung untuk melihat pencatatan atau tambah kumbung baru.'
                              : 'Anda hanya dapat berpindah ke kumbung yang ditugaskan oleh Pengelola.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (kumbungs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Text(
                        'Belum ada kumbung terdaftar.',
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textMuted,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: isScrollableList ? 304 : double.infinity,
                        ),
                        child: Scrollbar(
                          controller: scrollController,
                          thumbVisibility: isScrollableList,
                          child: ListView.builder(
                            controller: scrollController,
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemCount: kumbungs.length,
                            itemBuilder: (context, index) {
                              final k = kumbungs[index];
                              final isSelected = k.id == activeId;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  isSelected
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: isSelected
                                      ? AppColors.primary600
                                      : AppColors.textMuted,
                                ),
                                title: Text(
                                  k.name,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                subtitle: Text('Kode: ${k.code}'),
                                trailing: user.role.isPengelola
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Edit Kumbung',
                                            onPressed: () {
                                              Navigator.of(ctx).pop();
                                              _openEditKumbungDialog(k);
                                            },
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 20,
                                            ),
                                            color: AppColors.primary800,
                                          ),
                                          IconButton(
                                            tooltip: 'Hapus Kumbung',
                                            onPressed: () {
                                              Navigator.of(ctx).pop();
                                              _confirmDeleteKumbung(k);
                                            },
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 20,
                                            ),
                                            color: AppColors.danger600,
                                          ),
                                        ],
                                      )
                                    : null,
                                onTap: () async {
                                  Navigator.of(ctx).pop();
                                  if (k.id == activeId) return;
                                  if (api.hasToken) {
                                    try {
                                      await api.post(
                                        '/api/v1/kumbungs/switch',
                                        body: {'kumbung_id': k.id},
                                      );
                                    } catch (_) {}
                                  }
                                  await ref
                                      .read(authSessionManagerProvider)
                                      .updateUserSession(
                                        user,
                                        activeKumbungId: k.id,
                                      );
                                  await ref
                                      .read(historyControllerProvider.notifier)
                                      .refreshFromRemote();
                                },
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  if (user.role.isPengelola)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _openCreateKumbungDialog();
                          },
                          icon: const Icon(Icons.add_home_work_rounded),
                          label: const Text('Tambah Kumbung Baru'),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      );
    } finally {
      scrollController.dispose();
    }
  }

  Future<void> _openCreateKumbungDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    String? dialogErr;
    bool isSubmitting = false;

    final createdKumbung = await showDialog<KumbungInfo>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.bg,
          title: Text(
            'Tambah Kumbung Baru',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Kumbung',
                  hintText: 'Contoh: Kumbung Blok B',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Kode Kumbung',
                  hintText: 'Contoh: B',
                ),
              ),
              if (dialogErr != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.danger100,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.danger600,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          dialogErr!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.danger600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final code = codeCtrl.text.trim().toUpperCase();
                      if (name.isEmpty || code.isEmpty) {
                        setDialogState(
                          () => dialogErr =
                              'Nama kumbung dan kode kumbung wajib diisi.',
                        );
                        return;
                      }

                      final user = ref.read(currentUserProvider);
                      final alreadyExists = user?.kumbungs.any(
                            (k) => k.code.trim().toUpperCase() == code,
                          ) ??
                          false;
                      if (alreadyExists) {
                        final msg =
                            'Kode kumbung "$code" sudah digunakan. Gunakan kode lain.';
                        setDialogState(() => dialogErr = msg);
                        if (mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                backgroundColor: AppColors.danger600,
                                content: Text(msg),
                              ),
                            );
                        }
                        return;
                      }

                      setDialogState(() {
                        isSubmitting = true;
                        dialogErr = null;
                      });

                      try {
                        final api = ref.read(apiClientProvider);
                        final res = await api.post(
                          '/api/v1/kumbungs',
                          body: {'name': name, 'code': code},
                        );
                        if (res.error != null) {
                          final msg = res.error!.message.isNotEmpty
                              ? res.error!.message
                              : 'Kode kumbung "$code" sudah digunakan.';
                          setDialogState(() {
                            isSubmitting = false;
                            dialogErr = msg;
                          });
                          if (mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  backgroundColor: AppColors.danger600,
                                  content: Text(msg),
                                ),
                              );
                          }
                          return;
                        }
                        if (res.data is Map<String, dynamic>) {
                          final created = KumbungInfo.fromJson(res.data);
                          if (ctx.mounted) Navigator.of(ctx).pop(created);
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = false;
                          dialogErr = 'Gagal menambahkan kumbung.';
                        });
                      } catch (_) {
                        setDialogState(() {
                          isSubmitting = false;
                          dialogErr = 'Tidak dapat terhubung ke server.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (createdKumbung == null || !mounted) return;
    final user = ref.read(currentUserProvider);
    if (user != null) {
      final isFirst = user.kumbungs.isEmpty;
      final nextActiveId = isFirst ? createdKumbung.id : user.activeKumbungId;
      await ref.read(authSessionManagerProvider).updateUserSession(
        user.copyWith(kumbungs: [...user.kumbungs, createdKumbung]),
        activeKumbungId: nextActiveId,
        clearActiveKumbung: nextActiveId == null,
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Kumbung "${createdKumbung.name}" berhasil ditambahkan!'),
        ),
      );
  }

  Future<void> _openEditKumbungDialog(KumbungInfo kumbung) async {
    final nameCtrl = TextEditingController(text: kumbung.name);
    final codeCtrl = TextEditingController(text: kumbung.code);
    String? dialogErr;
    bool isSubmitting = false;

    final updatedKumbung = await showDialog<KumbungInfo>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.bg,
          title: Text(
            'Edit Kumbung',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Kumbung',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Kode Kumbung',
                ),
              ),
              if (dialogErr != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.danger100,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.danger600,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          dialogErr!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.danger600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final code = codeCtrl.text.trim().toUpperCase();
                      if (name.isEmpty || code.isEmpty) {
                        setDialogState(
                          () => dialogErr =
                              'Nama kumbung dan kode kumbung wajib diisi.',
                        );
                        return;
                      }

                      final user = ref.read(currentUserProvider);
                      final duplicate = user?.kumbungs.any(
                            (k) =>
                                k.id != kumbung.id &&
                                k.code.trim().toUpperCase() == code,
                          ) ??
                          false;
                      if (duplicate) {
                        final msg =
                            'Kode kumbung "$code" sudah digunakan. Gunakan kode lain.';
                        setDialogState(() => dialogErr = msg);
                        return;
                      }

                      final api = ref.read(apiClientProvider);
                      if (!api.hasToken) {
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop(
                            KumbungInfo(
                              id: kumbung.id,
                              code: code,
                              name: name,
                              managerId: kumbung.managerId,
                              isPrimary: kumbung.isPrimary,
                            ),
                          );
                        }
                        return;
                      }

                      setDialogState(() {
                        isSubmitting = true;
                        dialogErr = null;
                      });

                      try {
                        final res = await api.patch(
                          '/api/v1/kumbungs/${kumbung.id}',
                          body: {'name': name, 'code': code},
                        );
                        if (res.error != null) {
                          setDialogState(() {
                            isSubmitting = false;
                            dialogErr = res.error!.message.isNotEmpty
                                ? res.error!.message
                                : 'Gagal memperbarui kumbung.';
                          });
                          return;
                        }
                        if (res.data is Map<String, dynamic>) {
                          final updated = KumbungInfo.fromJson(res.data);
                          if (ctx.mounted) Navigator.of(ctx).pop(updated);
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = false;
                          dialogErr = 'Gagal memperbarui kumbung.';
                        });
                      } catch (_) {
                        setDialogState(() {
                          isSubmitting = false;
                          dialogErr = 'Tidak dapat terhubung ke server.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (updatedKumbung == null || !mounted) return;
    final user = ref.read(currentUserProvider);
    if (user != null) {
      final updatedList = user.kumbungs
          .map((k) => k.id == updatedKumbung.id ? updatedKumbung : k)
          .toList();
      await ref.read(authSessionManagerProvider).updateUserSession(
        user.copyWith(kumbungs: updatedList),
      );
    }
    if (!mounted) return;
    ref.read(homeCycleActionProvider).refresh();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Kumbung "${updatedKumbung.name}" berhasil diperbarui!'),
        ),
      );
  }

  Future<void> _confirmDeleteKumbung(KumbungInfo kumbung) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg,
        title: Text(
          'Hapus Kumbung?',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Kumbung "${kumbung.name}" (Kode: ${kumbung.code}) beserta data pencatatan terkait akan dihapus.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger600),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final api = ref.read(apiClientProvider);
    if (api.hasToken) {
      try {
        final res = await api.delete('/api/v1/kumbungs/${kumbung.id}');
        if (res.error != null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                backgroundColor: AppColors.danger600,
                content: Text(res.error!.message),
              ),
            );
          return;
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              backgroundColor: AppColors.danger600,
              content: Text('Tidak dapat terhubung ke server saat menghapus kumbung.'),
            ),
          );
        return;
      }
    }

    if (!mounted) return;
    final user = ref.read(currentUserProvider);
    final activeId = ref.read(activeKumbungIdProvider);
    if (user != null) {
      final remaining =
          user.kumbungs.where((k) => k.id != kumbung.id).toList();
      final nextActive = (activeId == kumbung.id)
          ? (remaining.isNotEmpty ? remaining.first.id : null)
          : activeId;
      await ref.read(authSessionManagerProvider).updateUserSession(
        user.copyWith(kumbungs: remaining),
        activeKumbungId: nextActive,
        clearActiveKumbung: nextActive == null,
      );
    }
    if (!mounted) return;
    ref.read(homeCycleActionProvider).refresh();
    await ref.read(historyControllerProvider.notifier).refreshFromRemote();

    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Kumbung "${kumbung.name}" berhasil dihapus.')),
      );
  }

  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: Text(
          'Keluar dari Akun?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Sesi login saat ini akan diakhiri dan Anda akan kembali ke halaman masuk.',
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
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger600,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Keluar',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final refreshToken = ref.read(refreshTokenProvider);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      try {
        await ref.read(apiClientProvider).post(
          '/api/v1/auth/logout',
          body: {'refresh_token': refreshToken},
          retryOnUnauthorized: false,
        );
      } catch (_) {
        // Tetap lanjut keluar secara lokal bila server tidak terjangkau.
      }
    }

    if (!mounted) return;
    _tourController.dismissActiveTour();
    ref.read(activeTabProvider.notifier).state = BottomNavTab.home;
    await ref.read(authSessionManagerProvider).clearSession();
    ref.read(localKumbungTotalProvider.notifier).state = null;
    ref.read(historySyncStatusProvider.notifier).state = HistorySyncStatus.idle;

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _screenFor(BottomNavTab tab) {
    switch (tab) {
      case BottomNavTab.home:
        return HomeScreen(
          onGoToScan: () => _selectTab(BottomNavTab.scan),
          kumbungSwitcherKey: _kumbungSwitcherKey,
          profileButtonKey: _profileButtonKey,
          scanFabKey: _scanFabKey,
        );
      case BottomNavTab.harvest:
        return const HarvestScreen();
      case BottomNavTab.report:
        return const ReportScreen();
      case BottomNavTab.history:
        return const HistoryScreen();
      case BottomNavTab.scan:
        return const SizedBox.shrink();
    }
  }

  Widget _buildBody() {
    // Scan bersifat fullscreen dan tidak ikut disimpan di IndexedStack agar
    // kamera benar-benar dilepas saat pengguna keluar dari layar scan.
    if (_activeTab == BottomNavTab.scan) {
      return ScanScreen(
        onBack: () => _selectTab(BottomNavTab.home),
        onSavedToHistory: () => _selectTab(BottomNavTab.history),
      );
    }

    return IndexedStack(
      index: _stackTabs.indexOf(_activeTab),
      children: [
        for (final tab in _stackTabs)
          _visitedTabs.contains(tab)
              ? _screenFor(tab)
              : const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(sessionExpiredProvider, (prev, next) {
      if (next && prev != true) {
        ref.read(sessionExpiredProvider.notifier).state = false;
        _tourController.dismissActiveTour();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Sesi login telah berakhir. Silakan masuk kembali.',
              ),
            ),
          );
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    });

    final user = ref.watch(currentUserProvider);
    final activeKumbungId = ref.watch(activeKumbungIdProvider);

    String? activeKumbungName;
    if (user != null && user.kumbungs.isNotEmpty) {
      final match = user.kumbungs.firstWhere(
        (k) => k.id == activeKumbungId,
        orElse: () => user.kumbungs.first,
      );
      activeKumbungName = match.name;
    } else if (user != null && user.role.isPengelola) {
      activeKumbungName = 'Tambah Kumbung';
    }

    // Layar scan bersifat fullscreen immersif (DESIGN §8.3, §10 #2):
    // tanpa AppHeader dan tanpa BottomNav.
    final bool immersive = _activeTab == BottomNavTab.scan;

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: immersive ? Brightness.light : Brightness.dark,
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_activeTab != BottomNavTab.home) {
          _selectTab(BottomNavTab.home);
          return;
        }
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          try {
            await _lifecycleChannel.invokeMethod<bool>('moveTaskToBack');
          } on MissingPluginException {
            // Di lingkungan test/non-Android, abaikan bila channel belum terdaftar.
          } on PlatformException {
            // Abaikan error platform saat memindahkan task ke background.
          }
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: immersive
            ? null
            : AppHeader(
                statusText: user?.role.label,
                activeKumbungName: activeKumbungName,
                onKumbungTap: _openKumbungSwitcher,
                kumbungSwitcherKey: _kumbungSwitcherKey,
                profileButtonKey: _profileButtonKey,
                onProfilePress: () => showProfileBottomSheet(
                  context: context,
                  ref: ref,
                  onLogoutConfirm: _handleLogout,
                  onReplayTour: _handleReplayTour,
                ),
              ),
        body: _buildBody(),
        bottomNavigationBar: immersive
            ? null
            : BottomNav(
                active: _activeTab,
                onChange: (tab) => _selectTab(tab),
                scanFabKey: _scanFabKey,
              ),
      ),
    );
  }
}
