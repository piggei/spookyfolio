import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/chart_style.dart';

void expectDistinctNeighbors(List<Color> colors) {
  if (colors.length < 2) return;

  for (var i = 0; i < colors.length; i++) {
    final next = (i + 1) % colors.length;
    expect(
      colors[i],
      isNot(colors[next]),
      reason: 'Adjacent slices $i and $next share a color',
    );
  }
}

void main() {
  test('palette contains ten distinct colors', () {
    expect(ChartStyle.palette, hasLength(10));
    expect(ChartStyle.palette.toSet(), hasLength(10));
    expect(ChartStyle.palette, contains(const Color(0xFF0D9488)));
    expect(ChartStyle.palette, contains(const Color(0xFFBE123C)));
  });

  test('colliding identifiers receive distinct colors', () {
    expect(ChartStyle.colorIndex('A'), ChartStyle.colorIndex('K'));

    final colors = ChartStyle.assignColors(['A', 'K']);
    expect(colors.values.toSet(), hasLength(2));
    expect(ChartStyle.assignColors(['K', 'A']), colors);
  });

  test('unordered palette is exhausted before colors are reused', () {
    final ids = List.generate(10, (index) => 'asset-$index');

    expect(ChartStyle.assignColors(ids).values.toSet(), hasLength(10));
    expect(
      ChartStyle.assignColors([...ids, 'extra']).values.toSet(),
      hasLength(10),
    );
  });

  test('donut handles empty and single slice charts', () {
    expect(ChartStyle.assignDonutColors([]), isEmpty);
    expect(ChartStyle.assignDonutColors(['only']), hasLength(1));
  });

  test('donut uses every available color before reuse', () {
    for (var count = 1; count <= 10; count++) {
      final ids = List.generate(count, (i) => 'asset-$i');
      final colors = ChartStyle.assignDonutColors(ids);

      expect(colors.toSet(), hasLength(count));
      expectDistinctNeighbors(colors);
    }
  });

  test('donut never repeats adjacent colors including closing edge', () {
    for (var count = 2; count <= 200; count++) {
      final ids = List.generate(count, (i) => 'asset-$i');
      final colors = ChartStyle.assignDonutColors(ids);

      expect(colors, hasLength(count));
      expectDistinctNeighbors(colors);
    }
  });

  test('repeated identifiers cannot force equal adjacent colors', () {
    for (var count = 2; count <= 100; count++) {
      final colors = ChartStyle.assignDonutColors(
        List.filled(count, 'same-asset'),
      );

      expectDistinctNeighbors(colors);
    }
  });

  test('ordered assignment is deterministic', () {
    final ids = List.generate(50, (i) => 'asset-$i');

    expect(
      ChartStyle.assignDonutColors(ids),
      ChartStyle.assignDonutColors(ids),
    );
  });

  test('palette reuse remains balanced', () {
    final colors = ChartStyle.assignDonutColors(
      List.generate(100, (i) => 'asset-$i'),
    );

    final counts = <Color, int>{};

    for (final color in colors) {
      counts[color] = (counts[color] ?? 0) + 1;
    }

    expect(counts, hasLength(10));

    final sorted = counts.values.toList()..sort();
    expect(sorted.last - sorted.first, lessThanOrEqualTo(1));
  });

  test('consecutive cash slices keep distinct neutral colors', () {
    for (final neutral in [const Color(0xFF64748B), const Color(0xFF8F98A7)]) {
      final colors = ChartStyle.assignDonutColors(
        ['EUR', 'USD', 'GBP', 'CHF', 'JPY'],
        neutralColors: {for (var i = 0; i < 5; i++) i: neutral},
      );

      expect(colors.first, neutral);
      expectDistinctNeighbors(colors);
      expect(
        colors.every((color) => !ChartStyle.palette.contains(color)),
        isTrue,
      );
    }
  });

  test('cash and remainder remain distinct across closing edge', () {
    const neutral = Color(0xFF64748B);

    final colors = ChartStyle.assignDonutColors(
      ['EUR', 'stock', 'ETF', 'USD', 'remainder'],
      neutralColors: {0: neutral, 3: neutral, 4: neutral},
    );

    expectDistinctNeighbors(colors);
    expect(colors.first, neutral);
    expect(colors.last, isNot(neutral));
  });

  test('neutral slices do not consume ordinary palette slots', () {
    final colors = ChartStyle.assignDonutColors(
      ['cash', ...List.generate(10, (i) => 'asset-$i')],
      neutralColors: {0: const Color(0xFF64748B)},
    );

    expect(colors.skip(1).toSet(), hasLength(10));
    expectDistinctNeighbors(colors);
  });

  test('separator preserves small slices and caps large gaps', () {
    expect(ChartStyle.donutGap(0.001), closeTo(0.0002, 1e-12));
    expect(ChartStyle.donutGap(1), 0.012);
  });
}
