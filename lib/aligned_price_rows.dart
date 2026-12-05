import 'package:material_ui/material_ui.dart';

import 'display_format.dart';

/// Separate decimal columns align regional separators without padding with zeros.
class AlignedPriceRows extends StatelessWidget {
  const AlignedPriceRows({
    super.key,
    required this.prices,
    required this.currency,
  });
  final Map<String, double?> prices;
  final String currency;
  @override
  Widget build(BuildContext context) {
    final format = DisplayFormat.of(context);
    final separator = format.decimalSeparator;
    final style = Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget cell(
      String text,
      String label,
      String part, {
      Alignment alignment = Alignment.centerLeft,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Align(
        alignment: alignment,
        child: ExcludeSemantics(
          child: Text(text, key: ValueKey('price-$label-$part'), style: style),
        ),
      ),
    );
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(),
        1: IntrinsicColumnWidth(),
        2: IntrinsicColumnWidth(),
        3: IntrinsicColumnWidth(),
        4: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final entry in prices.entries)
          (() {
            final text = format.price(entry.value, currency);
            final amount = entry.value == null || currency.isEmpty
                ? text
                : text.substring(0, text.length - currency.length - 1);
            final index = amount.lastIndexOf(separator);
            return TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    right: 12,
                    top: 10,
                    bottom: 10,
                  ),
                  child: Semantics(
                    label: '${entry.key}: $text',
                    child: ExcludeSemantics(child: Text(entry.key)),
                  ),
                ),
                cell(
                  index < 0 ? amount : amount.substring(0, index),
                  entry.key,
                  'whole',
                  alignment: Alignment.centerRight,
                ),
                cell(index < 0 ? '' : separator, entry.key, 'separator'),
                cell(
                  index < 0 ? '' : amount.substring(index + separator.length),
                  entry.key,
                  'fraction',
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: cell(
                    entry.value == null ? '' : currency,
                    entry.key,
                    'currency',
                  ),
                ),
              ],
            );
          })(),
      ],
    );
  }
}
