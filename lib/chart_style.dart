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
    Color(0xFF0D9488),
    Color(0xFFBE123C),
  ];

  static double donutGap(double sweep) => math.min(0.012, sweep * 0.20);

  static int colorIndex(String id) {
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash % palette.length;
  }

  /// Assign colors in actual slice order, including neutral slices.
  ///
  /// The result is positional: identical identifiers may occur more
  /// than once without forcing adjacent slices to share a color.
  /// The last slice must also differ from the first.
  static List<Color> assignDonutColors(
    List<String> ids, {
    Map<int, Color> neutralColors = const {},
  }) {
    final result = <Color>[];
    final usage = <Color, int>{};

    for (var i = 0; i < ids.length; i++) {
      final previous = result.isEmpty ? null : result.last;
      final closing = i == ids.length - 1 && result.isNotEmpty
          ? result.first
          : null;

      bool allowed(Color color) => color != previous && color != closing;

      final neutral = neutralColors[i];

      if (neutral != null) {
        final alternatives = <Color>[
          neutral,
          const Color(0xFF94A3B8),
          const Color(0xFF475569),
          const Color(0xFFCBD5E1),
          const Color(0xFF64748B),
        ];
        result.add(alternatives.firstWhere(allowed));
        continue;
      }

      final preferred = colorIndex(ids[i]);
      Color? selected;
      var bestUsage = ids.length + 1;
      var bestDistance = -1;

      for (var offset = 0; offset < palette.length; offset++) {
        final color = palette[(preferred + offset) % palette.length];
        if (!allowed(color)) continue;

        final count = usage[color] ?? 0;
        var distance = 3 * 255 * 255;

        if (previous != null) {
          distance = _colorDistance(color, previous);
        }
        if (closing != null) {
          distance = math.min(distance, _colorDistance(color, closing));
        }

        if (count < bestUsage ||
            (count == bestUsage && distance > bestDistance)) {
          selected = color;
          bestUsage = count;
          bestDistance = distance;
        }
      }

      final color = selected!;
      result.add(color);
      usage[color] = (usage[color] ?? 0) + 1;
    }

    return List<Color>.unmodifiable(result);
  }

  /// RGB distance is a visual heuristic, not a financial metric.
  static int _colorDistance(Color first, Color second) {
    final a = first.toARGB32();
    final b = second.toARGB32();
    final red = ((a >> 16) & 255) - ((b >> 16) & 255);
    final green = ((a >> 8) & 255) - ((b >> 8) & 255);
    final blue = (a & 255) - (b & 255);
    return red * red + green * green + blue * blue;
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
