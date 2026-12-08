import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/chart_style.dart';

void main() {
  test('colliding identifiers receive distinct colors', () {
    expect(ChartStyle.colorIndex('A'), ChartStyle.colorIndex('I'));
    final colors = ChartStyle.assignColors(['A', 'I']);
    expect(colors.values.toSet(), hasLength(2));
    expect(ChartStyle.assignColors(['I', 'A']), colors);
  });

  test('palette is exhausted before colors are reused', () {
    final ids = List.generate(8, (index) => 'asset-$index');
    expect(ChartStyle.assignColors(ids).values.toSet(), hasLength(8));
    expect(
      ChartStyle.assignColors([...ids, 'extra']).values.toSet(),
      hasLength(8),
    );
  });

  test('separator preserves small slices and caps large gaps', () {
    expect(ChartStyle.donutGap(0.001), closeTo(0.0002, 1e-12));
    expect(ChartStyle.donutGap(1), 0.012);
  });
}
