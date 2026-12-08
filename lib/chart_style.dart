import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Visual constants only; financial series and validation remain independent.
abstract final class ChartStyle {
  static const lineWidth = 1.8;
  static const gridWidth = 0.7;
  static const cursorWidth = 1.0;
  static const donutSize = 214.0;
  static const donutRadiusFactor = 0.40;
  static const donutStrokeFactor = 0.15;
  static const palette = <Color>[
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
    Color(0xFF0891B2),
    Color(0xFFE87986),
    Color(0xFF65A30D),
    Color(0xFF2563EB),
    Color(0xFFD946EF),
    Color(0xFFB45309),
  ];

  static double donutGap(double sweep) => math.min(0.012, sweep * 0.20);

  static int colorIndex(String id) {
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash % palette.length;
  }

  /// Stable assignment, with collisions avoided until the palette is exhausted.
  static Map<String, Color> assignColors(Iterable<String> ids) {
    final sorted = ids.toSet().toList()..sort();
    final occupied = <int>{};
    final assigned = <String, Color>{};
    for (final id in sorted) {
      var index = colorIndex(id);
      while (occupied.contains(index) && occupied.length < palette.length) {
        index = (index + 1) % palette.length;
      }
      occupied.add(index);
      assigned[id] = palette[index];
    }
    return assigned;
  }
}
