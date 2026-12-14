import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import '../theme/tokens.dart';

/// Ikon vektor kustom berbentuk caping petani Indonesia (gaya rounded filled)
/// berbasis grid 24x24 agar konsisten dengan ikon Material Rounded.
class FarmerCapIcon extends StatelessWidget {
  final double size;
  final Color? color;
  final String? semanticLabel;

  const FarmerCapIcon({
    super.key,
    this.size = 24,
    this.color,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? IconTheme.of(context).color ?? AppColors.primary800;

    // Nested Center + SizedBox.square keeps tight parents (e.g. fixed-size
    // avatar Containers without alignment) from stretching the CustomPaint.
    final Widget iconGraphic = SizedBox.square(
      dimension: size,
      child: Center(
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _FarmerCapPainter(color: resolvedColor),
          ),
        ),
      ),
    );

    if (semanticLabel != null) {
      return Semantics(
        label: semanticLabel,
        image: true,
        excludeSemantics: true,
        child: iconGraphic,
      );
    }

    return ExcludeSemantics(child: iconGraphic);
  }
}

class _FarmerCapPainter extends CustomPainter {
  final Color color;

  const _FarmerCapPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // 1. Badan kerucut caping dengan puncak dan sudut tepi membulat.
    final capPath = Path()
      ..moveTo(11.1, 4.6)
      ..quadraticBezierTo(12.0, 3.7, 12.9, 4.6)
      ..cubicTo(14.8, 7.6, 17.6, 10.6, 21.0, 12.5)
      ..quadraticBezierTo(21.4, 13.0, 20.8, 13.4)
      ..quadraticBezierTo(12.0, 15.0, 3.2, 13.4)
      ..quadraticBezierTo(2.6, 13.0, 3.0, 12.5)
      ..cubicTo(6.4, 10.6, 9.2, 7.6, 11.1, 4.6)
      ..close();
    canvas.drawPath(capPath, fillPaint);

    // 2. Wengku / bingkai tepi bawah melengkung.
    final rimPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final rimPath = Path()
      ..moveTo(2.4, 15.0)
      ..quadraticBezierTo(12.0, 17.5, 21.6, 15.0);
    canvas.drawPath(rimPath, rimPaint);

    // 3. Tali dagu caping.
    final strapPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final strapPath = Path()
      ..moveTo(8.5, 16.0)
      ..cubicTo(8.5, 20.5, 15.5, 20.5, 15.5, 16.0);
    canvas.drawPath(strapPath, strapPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FarmerCapPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Pemetaan ikon role terpusat: Pengelola memakai admin shield,
/// sedangkan Petani memakai ikon caping.
class RoleIcon extends StatelessWidget {
  final UserRole role;
  final double size;
  final Color? color;
  final String? semanticLabel;

  const RoleIcon({
    super.key,
    required this.role,
    this.size = 24,
    this.color,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (role.isPengelola) {
      return Icon(
        Icons.admin_panel_settings_rounded,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
      );
    }
    return FarmerCapIcon(
      size: size,
      color: color,
      semanticLabel: semanticLabel,
    );
  }
}
