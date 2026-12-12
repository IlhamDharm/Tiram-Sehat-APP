import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../auth/auth_session.dart';
import '../theme/tokens.dart';
import 'tour_step.dart';

/// Overlay spotlight interaktif dengan gaya Soft UI TiramSehat.
///
/// Menyorot target [TourStep.targetKey] menggunakan backdrop gelap berlubang,
/// melakukan auto-scroll bila target berada di luar viewport, serta memposisikan
/// kartu penjelasan secara adaptif agar tidak keluar layar maupun overflow.
class FeatureTourOverlay extends StatefulWidget {
  final List<TourStep> steps;
  final UserRole role;
  final VoidCallback onComplete;
  final VoidCallback onSkip;

  const FeatureTourOverlay({
    super.key,
    required this.steps,
    required this.role,
    required this.onComplete,
    required this.onSkip,
  });

  @override
  State<FeatureTourOverlay> createState() => _FeatureTourOverlayState();
}

class _FeatureTourOverlayState extends State<FeatureTourOverlay> {
  int _currentIndex = 0;
  Rect? _targetRect;
  Rect? _previousRect;
  bool _isResolving = true;
  int _measureRequestId = 0;
  double _initialScrollOffset = 0.0;
  double _targetOverflowHeight = 0.0;
  bool _hasInnerScrollable = false;

  ScrollableState? _findDescendantScrollable(BuildContext root) {
    ScrollableState? found;
    void visitor(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        found = element.state as ScrollableState;
        return;
      }
      element.visitChildren(visitor);
    }

    if (root is Element && root.mounted) {
      root.visitChildren(visitor);
    }
    return found;
  }

  TourStep get _currentStep => widget.steps[_currentIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _resolveStepTarget(_currentIndex);
      }
    });
  }

  Future<void> _resolveStepTarget(int index, {int direction = 1}) async {
    final reqId = ++_measureRequestId;
    if (!mounted) return;
    if (index < 0 || index >= widget.steps.length) {
      widget.onComplete();
      return;
    }

    setState(() {
      _currentIndex = index;
      _isResolving = true;
    });

    final step = widget.steps[index];
    final targetContext = step.targetKey.currentContext;
    if (targetContext == null || !targetContext.mounted) {
      final nextIndex = index + direction;
      if (nextIndex >= 0 && nextIndex < widget.steps.length) {
        await _resolveStepTarget(nextIndex, direction: direction);
      } else {
        widget.onComplete();
      }
      return;
    }

    if (Scrollable.maybeOf(targetContext) != null) {
      try {
        final renderObj = targetContext.findRenderObject();
        final isTall = renderObj is RenderBox && renderObj.hasSize && renderObj.size.height > 280;
        await Scrollable.ensureVisible(
          targetContext,
          alignment: isTall ? 0.08 : 0.35,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      } catch (_) {
        // Scrollable mungkin sudah tidak terpasang di tengah transisi.
      }
    }

    if (!mounted || reqId != _measureRequestId) return;

    // Tunggu satu frame agar layout sesudah scroll benar-benar stabil.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || reqId != _measureRequestId) return;

    final measured = _measureTargetRect(step);
    if (measured == null) {
      final nextIndex = index + direction;
      if (nextIndex >= 0 && nextIndex < widget.steps.length) {
        await _resolveStepTarget(nextIndex, direction: direction);
      } else {
        widget.onComplete();
      }
      return;
    }

    final targetCtx = step.targetKey.currentContext;
    final innerScrollable = (targetCtx != null && targetCtx.mounted)
        ? _findDescendantScrollable(targetCtx)
        : null;
    final scrollable = (targetCtx != null && targetCtx.mounted)
        ? Scrollable.maybeOf(targetCtx)
        : null;
    final renderBox = (targetCtx != null && targetCtx.mounted)
        ? targetCtx.findRenderObject()
        : null;
    final fullHeight = (renderBox is RenderBox && renderBox.hasSize)
        ? renderBox.size.height
        : measured.height;
    final overflow = (fullHeight - measured.height).clamp(0.0, fullHeight);

    setState(() {
      _previousRect = _targetRect ?? measured;
      _targetRect = measured;
      _initialScrollOffset = scrollable?.position.pixels ?? 0.0;
      _targetOverflowHeight = overflow;
      _hasInnerScrollable = innerScrollable != null;
      _isResolving = false;
    });
  }

  void _handleSpotlightDrag(double deltaDy) {
    final targetCtx = _currentStep.targetKey.currentContext;
    if (targetCtx == null || !targetCtx.mounted) return;

    final innerScrollable = _findDescendantScrollable(targetCtx);
    if (innerScrollable != null) {
      final pos = innerScrollable.position;
      final nextOffset =
          (pos.pixels - deltaDy).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (nextOffset != pos.pixels) {
        pos.jumpTo(nextOffset);
      }
      return;
    }

    if (_targetOverflowHeight <= 0) return;
    final scrollable = Scrollable.maybeOf(targetCtx);
    if (scrollable == null) return;
    final pos = scrollable.position;
    final maxAllowed =
        (_initialScrollOffset + _targetOverflowHeight).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final minAllowed = _initialScrollOffset.clamp(pos.minScrollExtent, maxAllowed);
    final nextOffset = (pos.pixels - deltaDy).clamp(minAllowed, maxAllowed);
    if (nextOffset != pos.pixels) {
      pos.jumpTo(nextOffset);
    }
  }

  Rect? _measureTargetRect(TourStep step) {
    final targetContext = step.targetKey.currentContext;
    if (targetContext == null || !targetContext.mounted) return null;

    final renderObject = targetContext.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;

    final overlayRenderObject = context.findRenderObject();
    final Offset topLeft = overlayRenderObject is RenderBox
        ? renderObject.localToGlobal(Offset.zero, ancestor: overlayRenderObject)
        : renderObject.localToGlobal(Offset.zero);

    final rawRect = topLeft & renderObject.size;
    final screenHeight = MediaQuery.of(context).size.height;
    final maxHighlightHeight = (screenHeight * 0.38).clamp(180.0, 320.0);
    final effectiveBottom = rawRect.height > maxHighlightHeight
        ? rawRect.top + maxHighlightHeight
        : rawRect.bottom;
    final pad = step.highlightPadding;
    return Rect.fromLTRB(
      rawRect.left - pad.left,
      rawRect.top - pad.top,
      rawRect.right + pad.right,
      effectiveBottom + pad.bottom,
    );
  }

  void _next() {
    if (_isResolving) return;
    if (_currentIndex >= widget.steps.length - 1) {
      widget.onComplete();
    } else {
      _resolveStepTarget(_currentIndex + 1, direction: 1);
    }
  }

  void _back() {
    if (_isResolving || _currentIndex <= 0) return;
    _resolveStepTarget(_currentIndex - 1, direction: -1);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final safeTop = media.padding.top + 12;
    final safeBottom = media.padding.bottom + 12;
    final step = _currentStep;
    final rect = _targetRect;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Penangkap sentuhan agar kontrol di belakang backdrop tidak terketuk.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: rect == null
                ? Container(color: Colors.black.withValues(alpha: 0.72))
                : TweenAnimationBuilder<Rect?>(
                    key: ValueKey('spotlight_${step.id}'),
                    tween: RectTween(begin: _previousRect ?? rect, end: rect),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, animatedRect, _) {
                      return CustomPaint(
                        painter: _SpotlightPainter(
                          targetRect: animatedRect ?? rect,
                          shape: step.shape,
                          borderRadius: step.borderRadius,
                        ),
                      );
                    },
                  ),
          ),
          if (rect != null &&
              !_isResolving &&
              (_hasInnerScrollable || _targetOverflowHeight > 0))
            Positioned.fromRect(
              rect: rect,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                onVerticalDragUpdate: (details) =>
                    _handleSpotlightDrag(details.delta.dy),
              ),
            ),
          if (rect != null && !_isResolving)
            _buildPositionedTooltip(
              step: step,
              targetRect: rect,
              screenSize: screenSize,
              safeTop: safeTop,
              safeBottom: safeBottom,
            ),
        ],
      ),
    );
  }

  Widget _buildPositionedTooltip({
    required TourStep step,
    required Rect targetRect,
    required Size screenSize,
    required double safeTop,
    required double safeBottom,
  }) {
    const double horizontalMargin = 16;
    const double gap = 14;
    final double maxTooltipWidth =
        (screenSize.width - horizontalMargin * 2).clamp(240.0, 420.0);

    final double spaceAbove =
        (targetRect.top - gap - safeTop).clamp(0.0, screenSize.height);
    final double spaceBelow =
        (screenSize.height - safeBottom - targetRect.bottom - gap)
            .clamp(0.0, screenSize.height);

    final bool placeBelow;
    switch (step.tooltipAlignment) {
      case TourTooltipAlignment.below:
        placeBelow = spaceBelow >= 220 || spaceBelow >= spaceAbove;
      case TourTooltipAlignment.above:
        placeBelow = !(spaceAbove >= 220 || spaceAbove >= spaceBelow);
      case TourTooltipAlignment.auto:
        placeBelow = spaceBelow >= 260 || spaceBelow >= spaceAbove;
    }

    final double totalSafeHeight =
        (screenSize.height - safeTop - safeBottom).clamp(200.0, screenSize.height);
    final double selectedSpace = placeBelow ? spaceBelow : spaceAbove;
    // Pastikan kartu panduan selalu cukup tinggi agar judul & deskripsi tidak terpotong
    // meski elemen target (seperti kartu SOP panjang) memenuhi sebagian besar layar.
    final double minComfortableHeight = totalSafeHeight.clamp(200.0, 270.0);
    final double maxTooltipHeight = totalSafeHeight.clamp(240.0, 380.0);
    final double maxAvailableHeight =
        selectedSpace.clamp(minComfortableHeight, maxTooltipHeight);

    final double? top = placeBelow
        ? (targetRect.bottom + gap).clamp(
            safeTop,
            (screenSize.height - safeBottom - maxAvailableHeight)
                .clamp(safeTop, screenSize.height),
          )
        : null;
    final double? bottom = placeBelow
        ? null
        : (screenSize.height - targetRect.top + gap).clamp(
            safeBottom,
            (screenSize.height - safeTop - maxAvailableHeight)
                .clamp(safeBottom, screenSize.height),
          );

    return Positioned(
      left: (screenSize.width - maxTooltipWidth) / 2,
      right: (screenSize.width - maxTooltipWidth) / 2,
      top: top,
      bottom: bottom,
      child: TweenAnimationBuilder<double>(
        key: ValueKey('tooltip_${step.id}'),
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, (1 - t) * (placeBelow ? 8 : -8)),
              child: child,
            ),
          );
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxAvailableHeight),
          child: _TourTooltipCard(
            step: step,
            role: widget.role,
            currentIndex: _currentIndex,
            totalSteps: widget.steps.length,
            onSkip: widget.onSkip,
            onBack: _currentIndex > 0 ? _back : null,
            onNext: _next,
          ),
        ),
      ),
    );
  }
}

class _TourTooltipCard extends StatelessWidget {
  final TourStep step;
  final UserRole role;
  final int currentIndex;
  final int totalSteps;
  final VoidCallback onSkip;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  const _TourTooltipCard({
    required this.step,
    required this.role,
    required this.currentIndex,
    required this.totalSteps,
    required this.onSkip,
    required this.onBack,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final isLast = currentIndex == totalSteps - 1;
    final roleBadgeText =
        role.isPengelola ? 'Panduan Pengelola' : 'Panduan Petani';

    return Container(
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.primary400.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x45000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary100,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          role.isPengelola
                              ? Icons.admin_panel_settings_rounded
                              : Icons.agriculture_rounded,
                          size: 13,
                          color: AppColors.primary800,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            roleBadgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Langkah ${currentIndex + 1} dari $totalSteps',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: (currentIndex + 1) / totalSteps,
                minHeight: 4,
                backgroundColor: AppColors.surfaceInset,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppColors.primary600),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.primary100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        step.icon,
                        size: 20,
                        color: AppColors.primary800,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            step.description,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: AppColors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  key: const ValueKey('tour_skip_button'),
                  onPressed: onSkip,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 36),
                  ),
                  child: Text(
                    'Lewati',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onBack != null) ...[
                          OutlinedButton(
                            key: const ValueKey('tour_back_button'),
                            onPressed: onBack,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary800,
                              side: const BorderSide(color: AppColors.surfaceInset),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 38),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              'Kembali',
                              maxLines: 1,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        FilledButton(
                          key: const ValueKey('tour_next_button'),
                          onPressed: onNext,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary800,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            minimumSize: const Size(0, 38),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            isLast ? 'Selesai' : 'Lanjut',
                            maxLines: 1,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect targetRect;
  final TourHighlightShape shape;
  final double borderRadius;

  const _SpotlightPainter({
    required this.targetRect,
    required this.shape,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullScreen = Offset.zero & size;
    final cutoutPath = Path()..addRect(fullScreen);

    if (shape == TourHighlightShape.circle) {
      final diameter = targetRect.longestSide;
      final circleRect = Rect.fromCircle(
        center: targetRect.center,
        radius: diameter / 2,
      );
      cutoutPath.addOval(circleRect);
      cutoutPath.fillType = PathFillType.evenOdd;

      canvas.drawPath(
        cutoutPath,
        Paint()..color = Colors.black.withValues(alpha: 0.72),
      );
      canvas.drawOval(
        circleRect,
        Paint()
          ..color = AppColors.primary400
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    } else {
      final rrect = RRect.fromRectAndRadius(
        targetRect,
        Radius.circular(borderRadius),
      );
      cutoutPath.addRRect(rrect);
      cutoutPath.fillType = PathFillType.evenOdd;

      canvas.drawPath(
        cutoutPath,
        Paint()..color = Colors.black.withValues(alpha: 0.72),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = AppColors.primary400
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.shape != shape ||
        oldDelegate.borderRadius != borderRadius;
  }
}
