import 'package:flutter/material.dart';

/// Bentuk area sorotan spotlight di overlay Feature Tour.
enum TourHighlightShape { roundedRect, circle }

/// Preferensi posisi kartu tooltip relatif terhadap elemen target.
enum TourTooltipAlignment { auto, above, below }

/// Definisi satu langkah dalam Feature Tour / Interactive Walkthrough.
class TourStep {
  final String id;
  final GlobalKey targetKey;
  final String title;
  final String description;
  final IconData icon;
  final TourHighlightShape shape;
  final double borderRadius;
  final EdgeInsets highlightPadding;
  final TourTooltipAlignment tooltipAlignment;

  const TourStep({
    required this.id,
    required this.targetKey,
    required this.title,
    required this.description,
    required this.icon,
    this.shape = TourHighlightShape.roundedRect,
    this.borderRadius = 20,
    this.highlightPadding = const EdgeInsets.all(6),
    this.tooltipAlignment = TourTooltipAlignment.auto,
  });
}
