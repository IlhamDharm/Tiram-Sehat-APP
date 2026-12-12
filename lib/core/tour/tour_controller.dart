import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_session.dart';
import '../components/bottom_nav.dart';
import '../network/api_providers.dart';
import 'tour_id.dart';
import 'tour_overlay.dart';
import 'tour_step.dart';
import 'tour_storage.dart';

/// Penyimpanan status tour aktif. Di-override di `main.dart` memakai
/// [SharedPreferencesTourStorage]; default memakai [MemoryTourStorage] agar
/// pengujian tetap terisolasi.
final tourStorageProvider = Provider<TourStorage>((ref) => MemoryTourStorage());

/// Flag global agar pemicu tour otomatis hanya aktif saat app berjalan normal
/// (atau pada test Feature Tour), sehingga widget test lama tidak terganggu.
final tourAutoTriggerEnabledProvider = Provider<bool>((ref) => false);

/// Tab aktif pada [AppShell] agar layar di dalam `IndexedStack` hanya memicu
/// tour kontekstual ketika benar-benar sedang tampil.
final activeTabProvider = StateProvider<BottomNavTab>((ref) => BottomNavTab.home);

/// Sinyal increment saat pengguna menekan "Panduan Fitur Aplikasi" di Profil.
final tourReplaySignalProvider = StateProvider<int>((ref) => 0);

/// Controller terpusat untuk menjamin hanya ada 1 Feature Tour aktif pada satu
/// waktu serta mengelola skip/complete/replay dan pembersihan overlay.
final featureTourControllerProvider = Provider<FeatureTourController>((ref) {
  final controller = FeatureTourController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});

class FeatureTourController {
  final Ref _ref;

  OverlayEntry? _activeEntry;
  TourId? _activeTourId;
  final ValueNotifier<TourId?> activeTourNotifier = ValueNotifier<TourId?>(null);
  ModalRoute<dynamic>? _attachedRoute;
  LocalHistoryEntry? _localHistoryEntry;
  bool _isDismissingProgrammatically = false;
  bool _isPreparing = false;
  int _sessionToken = 0;

  FeatureTourController(this._ref);

  bool get isActive => _activeEntry != null;
  TourId? get activeTourId => _activeTourId;

  ({String userId, UserRole role}) _currentIdentity() {
    final user = _ref.read(currentUserProvider);
    final role = _ref.read(userRoleProvider);
    return (userId: user?.id ?? '', role: role);
  }

  /// Memulai [tourId] jika belum pernah diselesaikan untuk `(userId, role)`
  /// aktif (atau jika [force] bernilai `true`).
  Future<void> maybeStartTour({
    required BuildContext context,
    required TourId tourId,
    required List<TourStep> steps,
    bool force = false,
    Duration delay = const Duration(milliseconds: 350),
  }) async {
    if (!force && !_ref.read(tourAutoTriggerEnabledProvider)) return;
    if (_activeEntry != null || _isPreparing) return;

    final identity = _currentIdentity();
    final storage = _ref.read(tourStorageProvider);
    if (!force &&
        storage.isCompleted(
          userId: identity.userId,
          role: identity.role,
          tourId: tourId,
        )) {
      return;
    }

    _isPreparing = true;
    final token = ++_sessionToken;

    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }

    if (!context.mounted || token != _sessionToken) {
      _isPreparing = false;
      return;
    }

    // Jika selama jeda ada tour lain yang sudah aktif, batalkan.
    if (_activeEntry != null) {
      _isPreparing = false;
      return;
    }

    final mountedSteps = steps
        .where((step) => step.targetKey.currentContext != null)
        .toList();
    if (mountedSteps.isEmpty) {
      _isPreparing = false;
      return;
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || !overlay.mounted) {
      _isPreparing = false;
      return;
    }

    final capturedRoute = ModalRoute.of(context);

    late OverlayEntry entry;
    Future<void> finishTour() async {
      _removeEntry();
      await storage.markCompleted(
        userId: identity.userId,
        role: identity.role,
        tourId: tourId,
      );
    }

    entry = OverlayEntry(
      builder: (_) => FeatureTourOverlay(
        steps: mountedSteps,
        role: identity.role,
        onComplete: () => finishTour(),
        onSkip: () => finishTour(),
      ),
    );

    _activeEntry = entry;
    _activeTourId = tourId;
    activeTourNotifier.value = tourId;
    _isPreparing = false;

    // Daftarkan LocalHistoryEntry agar tombol Back Android menutup panduan.
    if (capturedRoute != null && capturedRoute.isActive) {
      final historyEntry = LocalHistoryEntry(
        onRemove: () {
          if (_isDismissingProgrammatically) return;
          _localHistoryEntry = null;
          _attachedRoute = null;
          finishTour();
        },
      );
      _attachedRoute = capturedRoute;
      _localHistoryEntry = historyEntry;
      capturedRoute.addLocalHistoryEntry(historyEntry);
    }

    overlay.insert(entry);
  }

  /// Memutar ulang tour tertentu pada halaman saat ini secara langsung.
  Future<void> replayTour({
    required BuildContext context,
    required TourId tourId,
    required List<TourStep> steps,
  }) async {
    dismissActiveTour();
    final identity = _currentIdentity();
    await _ref.read(tourStorageProvider).resetTour(
          userId: identity.userId,
          role: identity.role,
          tourId: tourId,
        );
    if (!context.mounted) return;
    await maybeStartTour(
      context: context,
      tourId: tourId,
      steps: steps,
      force: true,
      delay: Duration.zero,
    );
  }

  /// Menghapus seluruh progres tour untuk user & role aktif dan memicu
  /// ulang tour Beranda.
  Future<void> resetAllForCurrentUser() async {
    dismissActiveTour();
    final identity = _currentIdentity();
    await _ref.read(tourStorageProvider).resetAllForUser(
          userId: identity.userId,
          role: identity.role,
        );
    _ref.read(tourReplaySignalProvider.notifier).state++;
  }

  /// Menutup overlay tour yang sedang berjalan dan membatalkan penjadwalan
  /// async yang tertunda (misal saat berpindah tab atau logout).
  void dismissActiveTour() {
    _sessionToken++;
    _isPreparing = false;
    _removeEntry();
  }

  void _removeEntry() {
    final historyEntry = _localHistoryEntry;
    final route = _attachedRoute;
    _localHistoryEntry = null;
    _attachedRoute = null;

    if (historyEntry != null && route != null && route.isActive) {
      _isDismissingProgrammatically = true;
      try {
        historyEntry.remove();
      } catch (_) {
        // Abaikan jika route sudah di-pop sebelum pembersihan.
      } finally {
        _isDismissingProgrammatically = false;
      }
    }

    final entry = _activeEntry;
    _activeEntry = null;
    _activeTourId = null;
    if (activeTourNotifier.value != null) {
      activeTourNotifier.value = null;
    }
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  void dispose() {
    dismissActiveTour();
    activeTourNotifier.dispose();
  }
}
