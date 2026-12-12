import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/tokens.dart';
import '../../core/tour/tour_content.dart';
import '../../core/tour/tour_controller.dart';
import '../../core/tour/tour_id.dart';
import '../../core/components/app_bottom_sheet.dart';
import '../../core/format/format_helper.dart';
import '../../core/network/api_providers.dart';
import '../../core/services/scan_api_service.dart';
import '../history/presentation/providers/history_provider.dart';
import 'data/services/offline_sync_manager.dart';
import 'data/services/on_device_classifier_service.dart';
import 'domain/models/baglog_location.dart';
import 'domain/models/scan_result.dart';
import 'widgets/app_camera_preview.dart';
import 'widgets/scan_viewfinder_screen.dart';
import 'widgets/scan_result_sheet.dart';

enum ScanPhase { viewfinder, analyzing, result }

class ScanScreen extends ConsumerStatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSavedToHistory;
  final Future<List<CameraDescription>> Function()? availableCamerasLoader;

  const ScanScreen({
    super.key,
    required this.onBack,
    required this.onSavedToHistory,
    this.availableCamerasLoader,
  });

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  bool _isInitializing = true;
  String? _cameraError;
  bool _flashOn = false;
  bool _macroOn = false;

  Uint8List? _capturedBytes;
  ScanResult? _scanResult;
  String? _scanError;
  bool _isSavingHistory = false;

  ScanPhase _phase = ScanPhase.viewfinder;
  late final FeatureTourController _tourController;

  final GlobalKey _distancePillKey = GlobalKey();
  final GlobalKey _flashButtonKey = GlobalKey();
  final GlobalKey _macroButtonKey = GlobalKey();
  final GlobalKey _shutterGalleryKey = GlobalKey();

  final GlobalKey _diagnosisHeaderKey = GlobalKey();
  final GlobalKey _mitigationCardKey = GlobalKey();
  final GlobalKey _locationFormKey = GlobalKey();
  final GlobalKey _saveResultButtonKey = GlobalKey();

  bool _viewfinderTourScheduled = false;
  bool _resultTourScheduled = false;

  @override
  void initState() {
    super.initState();
    _tourController = ref.read(featureTourControllerProvider);
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
    unawaited(_warmUpOnDeviceModel());
  }

  Future<void> _warmUpOnDeviceModel() async {
    try {
      await OnDeviceClassifierService.init();
    } catch (e) {
      debugPrint('On-device TFLite warmup skipped: $e');
    }
  }

  @override
  void dispose() {
    _tourController.dismissActiveTour();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  void _scheduleViewfinderTourIfReady() {
    if (_viewfinderTourScheduled || _isInitializing) return;
    if (_phase != ScanPhase.viewfinder) return;
    _viewfinderTourScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _phase != ScanPhase.viewfinder || _isInitializing) return;
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.scanViewfinder,
        steps: TourContent.buildScanViewfinderSteps(
          distancePillKey: _distancePillKey,
          flashButtonKey: _flashButtonKey,
          macroButtonKey: _macroButtonKey,
          shutterGalleryKey: _shutterGalleryKey,
        ),
        delay: const Duration(milliseconds: 400),
      );
    });
  }

  void _scheduleResultTourIfReady(ScanResult activeResult) {
    if (_resultTourScheduled) return;
    if (_phase != ScanPhase.result) return;
    if (!activeResult.isBaglog || activeResult.severity == ScanSeverity.unknown) {
      return;
    }
    _resultTourScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _phase != ScanPhase.result) return;
      _tourController.maybeStartTour(
        context: context,
        tourId: TourId.scanResult,
        steps: TourContent.buildScanResultSteps(
          diagnosisHeaderKey: _diagnosisHeaderKey,
          mitigationKey: _mitigationCardKey,
          locationFormKey: _locationFormKey,
          saveButtonKey: _saveResultButtonKey,
        ),
        delay: const Duration(milliseconds: 450),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cameraController = _controller;

    // Abaikan jika controller belum siap
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      cameraController.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    setState(() {
      _isInitializing = true;
      _cameraError = null;
    });

    try {
      if (_cameras.isEmpty) {
        _cameras = await (widget.availableCamerasLoader ?? availableCameras)();
      }

      if (_cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _cameraError =
                'Tidak ada perangkat kamera yang terdeteksi di perangkat ini.';
          });
        }
        return;
      }

      // Prioritaskan kamera belakang untuk pemindaian baglog jamur
      final selectedCamera = _cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );

      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      _controller = controller;

      await controller.initialize();

      if (mounted) {
        setState(() {
          _isInitializing = false;
          _flashOn = false;
          _macroOn = false;
        });
      }
    } on CameraException catch (e) {
      debugPrint('CameraException [${e.code}]: ${e.description}');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _cameraError = _mapCameraErrorCode(e.code);
        });
      }
    } catch (e) {
      debugPrint('Error initializing camera: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _cameraError =
              'Terjadi kendala saat mengakses kamera perangkat ($e).';
        });
      }
    }
  }

  String _mapCameraErrorCode(String code) {
    switch (code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return 'Izin akses kamera belum diberikan. Harap aktifkan izin kamera di Pengaturan perangkat Anda.';
      case 'CameraAccessRestricted':
        return 'Akses kamera dibatasi oleh kebijakan keamanan perangkat.';
      case 'cameraAccess':
      case 'CameraAccess':
      case 'CameraNotReadable':
        return 'Kamera tidak dapat diakses karena kendala perangkat keras. Pastikan kamera tidak sedang dipakai aplikasi lain, lalu coba lagi.';
      default:
        return 'Kamera belum dapat digunakan ($code). Pastikan kamera tidak sedang dipakai aplikasi lain, lalu coba lagi.';
    }
  }

  Future<void> _toggleFlash() async {
    final nextFlash = !_flashOn;
    if (_controller != null && _controller!.value.isInitialized) {
      try {
        await _controller!.setFlashMode(
          nextFlash ? FlashMode.torch : FlashMode.off,
        );
        if (mounted) {
          setState(() => _flashOn = nextFlash);
        }
      } catch (e) {
        debugPrint('Flash mode toggle error: $e');
      }
    } else {
      setState(() => _flashOn = nextFlash);
    }
  }

  Future<void> _toggleMacro() async {
    final nextMacro = !_macroOn;
    if (_controller != null && _controller!.value.isInitialized) {
      try {
        final minZoom = await _controller!.getMinZoomLevel();
        final maxZoom = await _controller!.getMaxZoomLevel();
        final targetZoom = nextMacro ? (2.0).clamp(minZoom, maxZoom) : minZoom;
        await _controller!.setZoomLevel(targetZoom);
        if (mounted) {
          setState(() => _macroOn = nextMacro);
        }
      } catch (e) {
        debugPrint('Macro zoom toggle error: $e');
      }
    } else {
      setState(() => _macroOn = nextMacro);
    }
  }

  Future<void> _capture() async {
    Uint8List? bytes;
    if (_controller != null && _controller!.value.isInitialized) {
      try {
        final xFile = await _controller!.takePicture();
        bytes = await xFile.readAsBytes();
      } catch (e) {
        debugPrint('Take picture error: $e');
      }
    }

    // Jika di lingkungan emulator kamera tidak mengembalikan bytes, gunakan sampel gambar JPEG
    // agar proses upload ke Cloudinary & Neon DB tetap berjalan nyata.
    bytes ??= _generateSampleImageBytes();

    if (mounted) {
      setState(() {
        _capturedBytes = bytes;
      });
    }

    await _analyzeBytes(bytes);
  }

  static Uint8List _generateSampleImageBytes() {
    // 1x1 PNG valid (RFC 2083) sebagai fallback jika kamera emulator tidak
    // mengembalikan bytes foto.
    return Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
      0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
      0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
      0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
      0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
      0x44, 0xAE, 0x42, 0x60, 0x82,
    ]);
  }

  Future<void> _pickFromGallery() async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        if (mounted) {
          setState(() {
            _capturedBytes = bytes;
          });
        }
        await _analyzeBytes(bytes);
      }
    } catch (e) {
      debugPrint('Pick image gallery error: $e');
    }
  }

  Future<void> _analyzeBytes(Uint8List? bytes) async {
    _tourController.dismissActiveTour();
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _scanResult = null;
        _scanError = 'Gambar tidak ditemukan. Silakan ambil foto ulang.';
        _phase = ScanPhase.result;
      });
      return;
    }

    setState(() {
      _phase = ScanPhase.analyzing;
      _scanError = null;
    });

    try {
      ScanResult result;
      try {
        result = await OnDeviceClassifierService.classify(
          imageBytes: bytes,
          rack: 'Rak Kumbung',
          column: 0,
        );
      } on TfliteRuntimeUnavailableException catch (e) {
        debugPrint('On-device TFLite tidak tersedia, fallback ke backend: $e');
        final api = ref.read(apiClientProvider);
        result = await ScanApiService.instance.predictImage(
          bytes: bytes,
          api: api,
          filename: 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg',
          rack: 'Rak Kumbung',
          column: 0,
        );
      }

      if (!mounted || _phase != ScanPhase.analyzing) return;
      setState(() {
        _scanResult = result;
        _phase = ScanPhase.result;
      });
    } on FormatException catch (e) {
      debugPrint('Image decode error: $e');
      if (!mounted) return;
      setState(() {
        _scanResult = null;
        _scanError =
            'Format gambar tidak dapat dibaca. Silakan ambil foto ulang.';
        _phase = ScanPhase.result;
      });
    } catch (e) {
      debugPrint('TFLite inference error: $e');
      if (!mounted) return;
      setState(() {
        _scanResult = null;
        _scanError =
            'Gagal menganalisis gambar. Pastikan foto jelas atau koneksi server AI aktif.';
        _phase = ScanPhase.result;
      });
    }
  }

  /// Sinkronisasi antrean offline ke backend baru. Dilewati selama sesi login
  /// masih simulasi (belum ada token).
  Future<void> _triggerBackgroundSync() async {
    try {
      final api = ref.read(apiClientProvider);
      if (!api.hasToken) return;
      final synced = await OfflineSyncManager().syncPending(api);
      if (synced > 0 && mounted) {
        ref.read(scanMutationTickProvider.notifier).state++;
      }
    } catch (_) {
      // Offline di kumbung: antrean tetap tersimpan sampai ada internet.
    }
  }

  void _reset() {
    _tourController.dismissActiveTour();
    setState(() {
      _capturedBytes = null;
      _scanResult = null;
      _scanError = null;
      _isSavingHistory = false;
      _resultTourScheduled = false;
      _phase = ScanPhase.viewfinder;
    });
  }

  Future<void> _handleSaveToHistory(
    ScanResult activeResult,
    BaglogLocation location,
  ) async {
    if (activeResult.severity == ScanSeverity.unknown) return;
    if (_isSavingHistory) return;
    _isSavingHistory = true;

    final formattedRack = location.code;
    var finalResult = ScanResult(
      id: 'scan-${DateTime.now().millisecondsSinceEpoch}',
      diagnosisName: activeResult.diagnosisName,
      scientificName: activeResult.scientificName,
      confidence: activeResult.confidence,
      infectionLocation: activeResult.infectionLocation,
      severity: activeResult.severity,
      steps: activeResult.steps,
      rack: formattedRack,
      column: location.kolom,
      location: location,
      scannedAt: activeResult.scannedAt,
      imageUrl: activeResult.imageUrl,
      mlLabel: activeResult.mlLabel,
      modelVersion: activeResult.modelVersion,
      probabilities: activeResult.probabilities,
      description: activeResult.description,
    );

    final api = ref.read(apiClientProvider);
    final user = ref.read(currentUserProvider);
    final activeKumbungId = ref.read(activeKumbungIdProvider);
    final userKumbungs = user?.kumbungs ?? const [];
    final matchedKumbung = userKumbungs.where((k) => k.id == activeKumbungId).firstOrNull ??
        (userKumbungs.isNotEmpty ? userKumbungs.first : null);
    final fallbackKumbung = ref.read(activeKumbungProvider);
    final resolvedKumbungId = matchedKumbung?.id ?? fallbackKumbung.id;
    final resolvedKumbungCode = matchedKumbung?.code ?? fallbackKumbung.code;

    final severityStr = switch (activeResult.severity) {
      ScanSeverity.healthy => 'healthy',
      ScanSeverity.mustDiscard => 'must_discard',
      ScanSeverity.treatable => 'treatable',
      ScanSeverity.unknown =>
        throw StateError('Hasil tidak teridentifikasi tidak boleh disimpan'),
    };

    var uploadedToServer = false;
    if (api.hasToken && _capturedBytes != null && _capturedBytes!.isNotEmpty) {
      try {
        final uploaded = await ScanApiService.instance.uploadScan(
          bytes: _capturedBytes!,
          api: api,
          filename: 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg',
          rack: formattedRack,
          column: location.kolom,
          kumbungId: resolvedKumbungId,
          kumbungCode: resolvedKumbungCode,
          kumbungNo: location.kumbung,
          rakNo: location.rak,
          baris: location.normalizedBaris,
          rowNo: location.barisNumber,
          diagnosisName: activeResult.diagnosisName,
          scientificName: activeResult.scientificName,
          confidenceScore: activeResult.confidence,
          infectionLocation: activeResult.infectionLocation.trim().isNotEmpty
              ? activeResult.infectionLocation.trim()
              : null,
          severity: severityStr,
          steps: activeResult.steps,
          mlLabel: activeResult.mlLabel,
          modelVersion: activeResult.modelVersion,
        );
        finalResult = uploaded;
        uploadedToServer = true;
      } catch (e) {
        debugPrint('Save to history upload error: $e');
      }
    }

    // Fallback foto lokal agar thumbnail di Riwayat tetap muncul meski upload gambar/offline gagal
    if ((finalResult.imageUrl == null || finalResult.imageUrl!.isEmpty) &&
        !kIsWeb &&
        _capturedBytes != null &&
        _capturedBytes!.isNotEmpty) {
      try {
        final localFile = File(
          '${Directory.systemTemp.path}/tiram_scan_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await localFile.writeAsBytes(_capturedBytes!, flush: true);
        finalResult = ScanResult(
          id: finalResult.id,
          diagnosisName: finalResult.diagnosisName,
          scientificName: finalResult.scientificName,
          confidence: finalResult.confidence,
          infectionLocation: finalResult.infectionLocation,
          severity: finalResult.severity,
          steps: finalResult.steps,
          rack: finalResult.rack,
          column: finalResult.column,
          location: finalResult.location,
          scannedAt: finalResult.scannedAt,
          imageUrl: localFile.path,
          mlLabel: finalResult.mlLabel,
          modelVersion: finalResult.modelVersion,
          probabilities: finalResult.probabilities,
          description: finalResult.description,
        );
      } catch (e) {
        debugPrint('Save local scan thumbnail error: $e');
      }
    }

    if (!mounted) return;

    if (!uploadedToServer) {
      OfflineSyncManager().recordScan(finalResult);
      _triggerBackgroundSync();
    }
    ref.read(scanMutationTickProvider.notifier).state++;
    ref.read(historyControllerProvider.notifier).addFromScan(finalResult);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                uploadedToServer
                    ? Icons.cloud_done_rounded
                    : Icons.cloud_off_rounded,
                color: uploadedToServer ? AppColors.primary400 : Colors.amberAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  uploadedToServer
                      ? 'Hasil scan disimpan ke server.'
                      : 'Mode offline - hasil scan tersimpan di riwayat lokal',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: uploadedToServer
              ? AppColors.primary800
              : const Color(0xFF5D2E14),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }

    widget.onSavedToHistory();
  }

  @override
  Widget build(BuildContext context) {
    final isCameraReady =
        _controller != null &&
        _controller!.value.isInitialized &&
        !_isInitializing &&
        _cameraError == null;

    final cameraPreviewWidget = AppCameraPreview(
      controller: _controller,
      isInitialized: _controller != null && _controller!.value.isInitialized,
      isLoading: _isInitializing,
      errorMessage: _cameraError,
      capturedBytes: _capturedBytes,
      onRetry: _initializeCamera,
      onPickGallery: _pickFromGallery,
    );

    switch (_phase) {
      case ScanPhase.viewfinder:
        _scheduleViewfinderTourIfReady();
        return ScanViewfinderScreen(
          onBack: widget.onBack,
          onShutter: _capture,
          onGallery: _pickFromGallery,
          flashOn: _flashOn,
          onToggleFlash: _toggleFlash,
          macroOn: _macroOn,
          onToggleMacro: _toggleMacro,
          cameraPreview: cameraPreviewWidget,
          showReticle: isCameraReady,
          distancePillKey: _distancePillKey,
          flashButtonKey: _flashButtonKey,
          macroButtonKey: _macroButtonKey,
          shutterGalleryKey: _shutterGalleryKey,
        );
      case ScanPhase.analyzing:
        return _AnalyzingOverlay(cameraPreview: cameraPreviewWidget);
      case ScanPhase.result:
        final activeResult = _scanResult;
        if (activeResult == null) {
          return _ScanFailureView(
            message: _scanError ?? 'Hasil scan tidak tersedia.',
            onRetry: _reset,
            onBack: widget.onBack,
          );
        }
        if (!activeResult.isBaglog) {
          return _NonBaglogRejectedView(
            result: activeResult,
            capturedBytes: _capturedBytes,
            onRetry: _reset,
            onPickGallery: _pickFromGallery,
            onBack: widget.onBack,
          );
        }
        final activeKumbung = ref.watch(activeKumbungProvider);
        _scheduleResultTourIfReady(activeResult);
        return _ResultView(
          result: activeResult,
          capturedBytes: _capturedBytes,
          cameraPreview: cameraPreviewWidget,
          flashOn: _flashOn,
          activeKumbungNumber: activeKumbung.number,
          activeKumbungName: activeKumbung.name,
          onToggleFlash: _toggleFlash,
          onClose: _reset,
          onScanAgain: _reset,
          onSaveToHistory: (location) =>
              _handleSaveToHistory(activeResult, location),
          diagnosisHeaderKey: _diagnosisHeaderKey,
          mitigationCardKey: _mitigationCardKey,
          locationFormKey: _locationFormKey,
          saveResultButtonKey: _saveResultButtonKey,
        );
    }
  }
}

class _NonBaglogRejectedView extends StatelessWidget {
  final ScanResult result;
  final Uint8List? capturedBytes;
  final VoidCallback onRetry;
  final VoidCallback onPickGallery;
  final VoidCallback onBack;

  const _NonBaglogRejectedView({
    required this.result,
    this.capturedBytes,
    required this.onRetry,
    required this.onPickGallery,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final detPct = result.baglogConfidence != null
        ? FormatHelper.persen(result.baglogConfidence! * 100)
        : null;

    return ColoredBox(
      color: AppColors.primary800,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.pagePaddingX),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.s5),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (capturedBytes != null && capturedBytes!.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: 150,
                        width: double.infinity,
                        child: Image.memory(capturedBytes!, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s4),
                  ] else ...[
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppColors.danger100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Icon(
                        Icons.center_focus_weak_rounded,
                        color: AppColors.danger600,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s3),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.danger100,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      'Objek Ditolak',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.danger600,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s3),
                  Text(
                    'Bukan Baglog Jamur Tiram',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  Text(
                    'Sistem tidak mendeteksi bentuk baglog jamur tiram pada foto ini. Arahkan kamera tepat ke 1 baglog (jarak 15–30 cm) lalu coba lagi.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (detPct != null) ...[
                    const SizedBox(height: AppSpacing.s3),
                    Text(
                      'Skor Deteksi Baglog: $detPct',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.s5),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.photo_camera_rounded),
                      label: const Text('Scan Ulang Baglog'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s2),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onPickGallery,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Pilih Foto dari Galeri'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  TextButton(
                    onPressed: onBack,
                    child: const Text('Kembali ke Beranda'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanFailureView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  const _ScanFailureView({
    required this.message,
    required this.onRetry,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.primary800,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.pagePaddingX),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Colors.white,
                  size: 56,
                ),
                const SizedBox(height: AppSpacing.s3),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: AppSpacing.s5),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Coba Lagi'),
                ),
                TextButton(
                  onPressed: onBack,
                  child: const Text(
                    'Kembali ke Beranda',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnalyzingOverlay extends StatelessWidget {
  final Widget cameraPreview;

  const _AnalyzingOverlay({required this.cameraPreview});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        cameraPreview,
        Container(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(
                  color: AppColors.primary400,
                  strokeWidth: 3,
                ),
                const SizedBox(height: AppSpacing.s4),
                Text(
                  'Menganalisis...',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  final ScanResult result;
  final Uint8List? capturedBytes;
  final Widget cameraPreview;
  final bool flashOn;
  final int activeKumbungNumber;
  final String activeKumbungName;
  final VoidCallback onToggleFlash;
  final VoidCallback onClose;
  final VoidCallback onScanAgain;
  final void Function(BaglogLocation location) onSaveToHistory;
  final GlobalKey? diagnosisHeaderKey;
  final GlobalKey? mitigationCardKey;
  final GlobalKey? locationFormKey;
  final GlobalKey? saveResultButtonKey;

  const _ResultView({
    required this.result,
    this.capturedBytes,
    required this.cameraPreview,
    required this.flashOn,
    required this.activeKumbungNumber,
    required this.activeKumbungName,
    required this.onToggleFlash,
    required this.onClose,
    required this.onScanAgain,
    required this.onSaveToHistory,
    this.diagnosisHeaderKey,
    this.mitigationCardKey,
    this.locationFormKey,
    this.saveResultButtonKey,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        cameraPreview,
        SafeArea(
          child: Column(
            children: [
              _ResultTopBar(
                flashOn: flashOn,
                onToggleFlash: onToggleFlash,
                onClose: onClose,
              ),
              const Spacer(),
              _DetectionBox(result: result),
              const SizedBox(height: AppSpacing.s4),
            ],
          ),
        ),
        AppBottomSheet(
          builder: (context, snap, scrollController) => ScanResultSheetContent(
            result: result,
            capturedBytes: capturedBytes,
            scrollController: scrollController,
            activeKumbungNumber: activeKumbungNumber,
            activeKumbungName: activeKumbungName,
            onSaveToHistory: onSaveToHistory,
            onScanAgain: onScanAgain,
            diagnosisHeaderKey: diagnosisHeaderKey,
            mitigationCardKey: mitigationCardKey,
            locationFormKey: locationFormKey,
            saveButtonKey: saveResultButtonKey,
          ),
        ),
      ],
    );
  }
}

class _ResultTopBar extends StatelessWidget {
  final bool flashOn;
  final VoidCallback onToggleFlash;
  final VoidCallback onClose;

  const _ResultTopBar({
    required this.flashOn,
    required this.onToggleFlash,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.pagePaddingX,
        vertical: AppSpacing.s2,
      ),
      child: Row(
        children: [
          _CircleAction(
            icon: Icons.close_rounded,
            iconColor: AppColors.textSecondary,
            onTap: onClose,
          ),
          const Spacer(),
          _CircleAction(
            icon: Icons.flashlight_on_rounded,
            iconColor: AppColors.warning500,
            active: flashOn,
            onTap: onToggleFlash,
          ),
        ],
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final bool active;
  final VoidCallback onTap;

  const _CircleAction({
    required this.icon,
    required this.iconColor,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: AppSpacing.tapTargetMin,
        height: AppSpacing.tapTargetMin,
        decoration: BoxDecoration(
          color: active ? AppColors.warning500 : AppColors.surface,
          shape: BoxShape.circle,
          boxShadow: AppShadows.raisedSm,
        ),
        child: Icon(
          icon,
          size: 22,
          color: active ? AppColors.textOnPrimary : iconColor,
        ),
      ),
    );
  }
}

class _DetectionBox extends StatelessWidget {
  final ScanResult result;

  const _DetectionBox({required this.result});

  Color get _badgeColor => switch (result.severity) {
    ScanSeverity.healthy => AppColors.primary600,
    ScanSeverity.mustDiscard => AppColors.danger600,
    ScanSeverity.treatable => AppColors.warning500,
    ScanSeverity.unknown => AppColors.textMuted,
  };

  String get _badgePrefix => switch (result.severity) {
    ScanSeverity.healthy => 'âœ“',
    ScanSeverity.mustDiscard => 'âš ',
    ScanSeverity.treatable => 'âš ',
    ScanSeverity.unknown => '?',
  };

  @override
  Widget build(BuildContext context) {
    final displayTitle = !result.isValidDiagnosis
        ? 'Tidak Yakin / Perlu Cek Manual'
        : result.scientificName.isNotEmpty
            ? result.scientificName
            : result.diagnosisName;
    final badgeColor = !result.isValidDiagnosis
        ? AppColors.warning500
        : _badgeColor;
    final prefix = !result.isValidDiagnosis ? '⚠' : _badgePrefix;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 240,
            height: 190,
            child: CustomPaint(
              size: const Size(240, 190),
              painter: _DetectionCornerPainter(color: badgeColor),
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Text(
              '$prefix $displayTitle ${FormatHelper.persen(result.confidence * 100)}',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textOnPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetectionCornerPainter extends CustomPainter {
  final Color color;

  const _DetectionCornerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const cornerLen = 34.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final tl = Offset.zero;
    final tr = Offset(size.width, 0);
    final bl = Offset(0, size.height);
    final br = Offset(size.width, size.height);

    canvas.drawLine(tl + const Offset(0, cornerLen), tl, paint);
    canvas.drawLine(tl, tl + Offset(cornerLen, 0), paint);

    canvas.drawLine(tr + Offset(-cornerLen, 0), tr, paint);
    canvas.drawLine(tr, tr + const Offset(0, cornerLen), paint);

    canvas.drawLine(bl + const Offset(0, -cornerLen), bl, paint);
    canvas.drawLine(bl, bl + Offset(cornerLen, 0), paint);

    canvas.drawLine(br + Offset(-cornerLen, 0), br, paint);
    canvas.drawLine(br, br + const Offset(0, -cornerLen), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
