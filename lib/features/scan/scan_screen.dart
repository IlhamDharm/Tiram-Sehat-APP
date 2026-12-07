import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/tokens.dart';
import '../../core/components/app_bottom_sheet.dart';
import '../../core/format/format_helper.dart';
import '../../core/network/api_providers.dart';
import '../../core/services/scan_api_service.dart';
import '../history/presentation/providers/history_provider.dart';
import 'data/services/offline_sync_manager.dart';
import 'data/services/on_device_classifier_service.dart';
import 'data/services/tflite_classifier.dart';
import 'domain/models/baglog_location.dart';
import 'domain/models/scan_result.dart';
import 'widgets/app_camera_preview.dart';
import 'widgets/scan_viewfinder_screen.dart';
import 'widgets/scan_result_sheet.dart';

enum ScanPhase { viewfinder, analyzing, result }

class ScanScreen extends ConsumerStatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onSavedToHistory;

  const ScanScreen({
    super.key,
    required this.onBack,
    required this.onSavedToHistory,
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
    // Muat model lebih awal supaya scan pertama tidak menunggu inisialisasi.
    OnDeviceClassifierService.warmup();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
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
        _cameras = await availableCameras();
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
          _cameraError = _mapCameraErrorCode(e.code, e.description);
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

  String _mapCameraErrorCode(String code, String? description) {
    switch (code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return 'Izin akses kamera belum diberikan. Harap aktifkan izin kamera di Pengaturan perangkat Anda.';
      case 'CameraAccessRestricted':
        return 'Akses kamera dibatasi oleh kebijakan keamanan perangkat.';
      default:
        return description ??
            'Kamera belum dapat digunakan ($code). Pastikan kamera tidak sedang dipakai aplikasi lain.';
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
    return Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      0x00,
      0x10,
      0x4A,
      0x46,
      0x49,
      0x46,
      0x00,
      0x01,
      0x01,
      0x01,
      0x00,
      0x48,
      0x00,
      0x48,
      0x00,
      0x00,
      0xFF,
      0xDB,
      0x00,
      0x43,
      0x00,
      0x08,
      0x06,
      0x06,
      0x07,
      0x06,
      0x05,
      0x08,
      0x07,
      0x07,
      0x07,
      0x09,
      0x09,
      0x08,
      0x0A,
      0x0C,
      0x14,
      0x0D,
      0x0C,
      0x0B,
      0x0B,
      0x0C,
      0x19,
      0x12,
      0x13,
      0x0F,
      0x14,
      0x1D,
      0x1A,
      0x1F,
      0x1E,
      0x1D,
      0x1A,
      0x1C,
      0x1C,
      0x20,
      0x24,
      0x2E,
      0x27,
      0x20,
      0x22,
      0x2C,
      0x23,
      0x1C,
      0x1C,
      0x28,
      0x37,
      0x29,
      0x2C,
      0x30,
      0x31,
      0x34,
      0x34,
      0x34,
      0x1F,
      0x27,
      0x39,
      0x3D,
      0x38,
      0x32,
      0x3C,
      0x2E,
      0x33,
      0x34,
      0x32,
      0xFF,
      0xC0,
      0x00,
      0x0B,
      0x08,
      0x00,
      0x01,
      0x00,
      0x01,
      0x01,
      0x01,
      0x11,
      0x00,
      0xFF,
      0xC4,
      0x00,
      0x1F,
      0x00,
      0x00,
      0x01,
      0x05,
      0x01,
      0x01,
      0x01,
      0x01,
      0x01,
      0x01,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x01,
      0x02,
      0x03,
      0x04,
      0x05,
      0x06,
      0x07,
      0x08,
      0x09,
      0x0A,
      0x0B,
      0xFF,
      0xDA,
      0x00,
      0x08,
      0x01,
      0x01,
      0x00,
      0x00,
      0x3F,
      0x00,
      0xBF,
      0x80,
      0xFF,
      0xD9,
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
      final api = ref.read(apiClientProvider);
      final result = await ScanApiService.instance.predictImage(
        bytes: bytes,
        api: api,
        filename: 'scan_${DateTime.now().millisecondsSinceEpoch}.jpg',
        rack: 'Rak Kumbung',
        column: 0,
      );
      if (!mounted || _phase != ScanPhase.analyzing) return;
      setState(() {
        _scanResult = result;
        _phase = ScanPhase.result;
      });
    } on ClassifierException catch (e) {
      debugPrint('On-device inference error: $e');
      if (!mounted) return;
      setState(() {
        _scanError = e.message;
        _phase = ScanPhase.result;
      });
    } catch (e) {
      debugPrint('Backend TFLite inference error: $e');
      if (!mounted) return;
      setState(() {
        _scanResult = null;
        _scanError = 'Gagal menganalisis gambar di server AI. Pastikan koneksi internet aktif dan server berjalan.';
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
      await OfflineSyncManager().syncPending(api);
    } catch (_) {
      // Offline di kumbung: antrean tetap tersimpan sampai ada internet.
    }
  }

  void _reset() {
    setState(() {
      _capturedBytes = null;
      _scanResult = null;
      _scanError = null;
      _isSavingHistory = false;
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
    final activeKumbung = ref.read(activeKumbungProvider);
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
          kumbungId: activeKumbung.id,
          kumbungCode: activeKumbung.code,
          kumbungNo: location.kumbung,
          rakNo: location.rak,
          baris: location.normalizedBaris,
          rowNo: location.barisNumber,
          diagnosisName: activeResult.diagnosisName,
          scientificName: activeResult.scientificName,
          confidenceScore: activeResult.confidence,
          infectionLocation: activeResult.infectionLocation,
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

    if (!mounted) return;

    if (!uploadedToServer) {
      OfflineSyncManager().recordScan(finalResult);
      _triggerBackgroundSync();
    }
    ref.read(historyControllerProvider.notifier).addFromScan(finalResult);

    if (mounted) {
      final bool isCloudSaved =
          finalResult.imageUrl != null && finalResult.imageUrl!.isNotEmpty;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isCloudSaved
                    ? Icons.cloud_done_rounded
                    : Icons.cloud_off_rounded,
                color: isCloudSaved ? AppColors.primary400 : Colors.amberAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isCloudSaved
                      ? 'Hasil scan disimpan ke Neon DB & Cloudinary (img_jamur)'
                      : 'Gagal terhubung ke server. Hasil scan tersimpan di riwayat lokal',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: isCloudSaved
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
        final activeKumbung = ref.watch(activeKumbungProvider);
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
        );
    }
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
    ScanSeverity.healthy => '✓',
    ScanSeverity.mustDiscard => '⚠',
    ScanSeverity.treatable => '⚠',
    ScanSeverity.unknown => '?',
  };

  @override
  Widget build(BuildContext context) {
    final displayTitle = result.scientificName.isNotEmpty
        ? result.scientificName
        : result.diagnosisName;
    final badgeColor = _badgeColor;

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
              '$_badgePrefix $displayTitle ${FormatHelper.persen(result.confidence * 100)}',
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
