import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Overlay animasi startup TiramSehat yang menampilkan elemen logo secara
/// bertahap di atas latar hijau, lalu memudar hingga 100% transparan sambil
/// meng-crop latar hijau dan membesar penuh untuk membuka [child].
class StartupSplashOverlay extends StatefulWidget {
  const StartupSplashOverlay({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 3200),
  });

  final Widget child;
  final Duration duration;

  @override
  State<StartupSplashOverlay> createState() => _StartupSplashOverlayState();
}

class _StartupSplashOverlayState extends State<StartupSplashOverlay>
    with SingleTickerProviderStateMixin {
  static const double _logoBoxSize = 210;
  static const double _logoCornerRadius = 46;

  late final AnimationController _controller;

  late final Animation<double> _baseAnim;
  late final Animation<double> _phoneAnim;
  late final Animation<double> _leavesAnim;
  late final Animation<double> _mushroomAnim;
  late final Animation<double> _logoFadeOutAnim;
  late final Animation<double> _portalExpandAnim;

  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);

    _baseAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.00, 0.16, curve: Curves.easeOutCubic),
    );
    _phoneAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.13, 0.29, curve: Curves.easeOutCubic),
    );
    _leavesAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.27, 0.41, curve: Curves.easeOutCubic),
    );
    _mushroomAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.39, 0.58, curve: Curves.easeOutBack),
    );
    _logoFadeOutAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.64, 0.77, curve: Curves.easeOut),
    );
    _portalExpandAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.77, 1.00, curve: Curves.easeInOutCubic),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _completed = true);
      }
    });

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          ignoring: _controller.value >= 0.77,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              final isCropping = t >= 0.64;

              return LayoutBuilder(
                builder: (context, constraints) {
                  final maxDim =
                      math.max(constraints.maxWidth, constraints.maxHeight);
                  final maxScale = (maxDim / _logoBoxSize) * 1.45;
                  final holeScale = !isCropping
                      ? 0.0
                      : 1.0 + (_portalExpandAnim.value * (maxScale - 1.0));

                  final logoOpacity =
                      (1.0 - _logoFadeOutAnim.value).clamp(0.0, 1.0);

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // Latar hijau yang ter-crop oleh bentuk kotak logo
                      ClipPath(
                        clipper: _LogoPortalClipper(
                          holeBaseSize: _logoBoxSize,
                          cornerRadius: _logoCornerRadius,
                          holeScale: holeScale,
                        ),
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(0, -0.16),
                              radius: 0.95,
                              colors: [
                                Color(0xFF2E7D32),
                                Color(0xFF0F5E1B),
                                Color(0xFF083B10),
                              ],
                              stops: [0.0, 0.6, 1.0],
                            ),
                          ),
                        ),
                      ),

                      // Logo berlapis yang memudar hingga 100% transparan sebelum membesar
                      if (logoOpacity > 0)
                        Center(
                          child: Opacity(
                            opacity: logoOpacity,
                            child: SizedBox(
                              width: _logoBoxSize,
                              height: _logoBoxSize,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // 1a. Kartu dasar logo
                                  _buildScaledLayer(
                                    anim: _baseAnim,
                                    startScale: 0.76,
                                    child: Image.asset(
                                      'assets/splash/logo_base.png',
                                      fit: BoxFit.contain,
                                    ),
                                  ),

                                  // 3. Daun-daun (di belakang jamur)
                                  _buildScaledLayer(
                                    anim: _leavesAnim,
                                    startScale: 0.80,
                                    child: Transform.translate(
                                      offset: const Offset(0, -8),
                                      child: Transform.scale(
                                        scale: 0.88,
                                        child: Image.asset(
                                          'assets/splash/logo_daun.png',
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),

                                  // 2. HP & lensa scan
                                  _buildSlideScaleLayer(
                                    anim: _phoneAnim,
                                    startOffsetY: 16,
                                    startScale: 0.84,
                                    child: CustomPaint(
                                      painter: const _SplashPhonePainter(),
                                      child: Stack(
                                        children: [
                                          Positioned(
                                            left: _logoBoxSize * (125 / 200),
                                            top: _logoBoxSize * (61 / 200),
                                            width: _logoBoxSize * (44 / 200),
                                            height: _logoBoxSize * (44 / 200),
                                            child: ClipOval(
                                              child: Image.asset(
                                                'assets/splash/logo_mold.png',
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  // 4. Jamur tiram & baglog
                                  _buildSlideScaleLayer(
                                    anim: _mushroomAnim,
                                    startOffsetY: 20,
                                    startScale: 0.84,
                                    child: Transform.translate(
                                      offset: const Offset(-14, -10),
                                      child: Transform.scale(
                                        scale: 0.76,
                                        child: Image.asset(
                                          'assets/splash/logo_jamur.png',
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),

                                  // 1b. Garis/gelombang hijau & tulisan Tiram Sehat di paling depan
                                  _buildScaledLayer(
                                    anim: _baseAnim,
                                    startScale: 0.76,
                                    child: Image.asset(
                                      'assets/splash/logo_wave_text.png',
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildScaledLayer({
    required Animation<double> anim,
    required double startScale,
    required Widget child,
  }) {
    final v = anim.value.clamp(0.0, 1.0);
    final scale = startScale + (1.0 - startScale) * anim.value;
    return Opacity(
      opacity: v,
      child: Transform.scale(scale: scale, child: child),
    );
  }

  Widget _buildSlideScaleLayer({
    required Animation<double> anim,
    required double startOffsetY,
    required double startScale,
    required Widget child,
  }) {
    final v = anim.value.clamp(0.0, 1.0);
    final dy = startOffsetY * (1.0 - anim.value);
    final scale = startScale + (1.0 - startScale) * anim.value;
    return Opacity(
      opacity: v,
      child: Transform.translate(
        offset: Offset(0, dy),
        child: Transform.scale(scale: scale, child: child),
      ),
    );
  }
}

class _LogoPortalClipper extends CustomClipper<Path> {
  const _LogoPortalClipper({
    required this.holeBaseSize,
    required this.cornerRadius,
    required this.holeScale,
  });

  final double holeBaseSize;
  final double cornerRadius;
  final double holeScale;

  @override
  Path getClip(Size size) {
    final fullScreen = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    if (holeScale <= 0.001) {
      return fullScreen;
    }

    final scaledSize = holeBaseSize * holeScale;
    final scaledRadius = cornerRadius * holeScale;
    final center = Offset(size.width / 2, size.height / 2);
    final holeRect = Rect.fromCenter(
      center: center,
      width: scaledSize,
      height: scaledSize,
    );
    final hole = Path()
      ..addRRect(
        RRect.fromRectAndRadius(holeRect, Radius.circular(scaledRadius)),
      );

    return Path.combine(PathOperation.difference, fullScreen, hole);
  }

  @override
  bool shouldReclip(covariant _LogoPortalClipper oldClipper) {
    return oldClipper.holeScale != holeScale ||
        oldClipper.holeBaseSize != holeBaseSize;
  }
}

class _SplashPhonePainter extends CustomPainter {
  const _SplashPhonePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200.0;
    canvas.save();
    canvas.scale(s, s);

    // Smartphone body (tilted 11 deg around 138, 72)
    canvas.save();
    canvas.translate(138, 72);
    canvas.rotate(11 * math.pi / 180);
    canvas.translate(-138, -72);

    final bodyRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(104, 14, 68, 114),
      const Radius.circular(12),
    );
    final bodyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF243847), Color(0xFF0F1C26)],
      ).createShader(bodyRect.outerRect);
    canvas.drawRRect(bodyRect, bodyPaint);

    final bodyBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFF4D667A);
    canvas.drawRRect(bodyRect, bodyBorder);

    final screenRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(109, 21, 58, 100),
      const Radius.circular(8),
    );
    canvas.drawRRect(screenRect, Paint()..color = const Color(0xFFF4FBF6));

    // Speaker notch
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(129, 16.5, 18, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = const Color(0xFF0B131A),
    );

    // Green corner scan brackets
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF1E7D32);
    final brackets = Path()
      ..moveTo(114, 34)
      ..lineTo(114, 27)
      ..lineTo(123, 27)
      ..moveTo(153, 27)
      ..lineTo(162, 27)
      ..lineTo(162, 34)
      ..moveTo(114, 106)
      ..lineTo(114, 113)
      ..lineTo(123, 113)
      ..moveTo(153, 113)
      ..lineTo(162, 113)
      ..lineTo(162, 106);
    canvas.drawPath(brackets, bracketPaint);
    canvas.restore();

    // Magnifying glass handle
    final handlePaint = Paint()
      ..color = const Color(0xFF1E7D32)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(131, 98), const Offset(112, 116), handlePaint);
    canvas.drawCircle(
      const Offset(110, 118),
      3.5,
      Paint()..color = const Color(0xFF1E7D32),
    );

    // Magnifying glass ring
    canvas.drawCircle(
      const Offset(147, 83),
      24,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      const Offset(147, 83),
      24,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = const Color(0xFF1E7D32),
    );

    // Red alert badge (!)
    canvas.drawCircle(
      const Offset(168, 60),
      11.5,
      Paint()..color = const Color(0xFFE53935),
    );
    canvas.drawCircle(
      const Offset(168, 60),
      11.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(166.6, 53.5, 2.8, 7.5),
        const Radius.circular(1.2),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      const Offset(168, 64.5),
      1.6,
      Paint()..color = Colors.white,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
