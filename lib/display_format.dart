import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'activity_write_models.dart';
import 'regional_format_scope.dart';

/// Presentation only. Never use these strings in requests or input controllers.
class DisplayFormat {
  DisplayFormat(this.locale) {
    // Bundled locale data is registered synchronously by this initializer.
    if (!_datesReady) {
      unawaited(initializeDateFormatting());
      _datesReady = true;
    }
  }

  /// Keep the full device region rather than resolving en-GB to generic en.
  static Locale resolveLocale(
    List<Locale>? preferred,
    Iterable<Locale> supported,
  ) {
    for (final locale in preferred ?? const <Locale>[]) {
      if (kMaterialSupportedLanguages.contains(locale.languageCode)) {
        return locale;
      }
    }
    return const Locale('en', 'US');
  }

  final Locale locale;
  static bool _datesReady = false;
  static DisplayFormat of(BuildContext context) {
    final controller = RegionalFormatScope.maybeOf(context);
    if (controller == null) {
      return DisplayFormat(
        Localizations.maybeLocaleOf(context) ??
            WidgetsBinding.instance.platformDispatcher.locale,
      );
    }
    return DisplayFormat(
      controller.regionalLocale ??
          resolveLocale(
            WidgetsBinding.instance.platformDispatcher.locales,
            const <Locale>[],
          ),
    );
  }

  String get name => Intl.canonicalizedLocale(locale.toString());
  String get decimalSeparator => _numbers.symbols.DECIMAL_SEP;
  NumberFormat get _numbers => NumberFormat.decimalPattern(name);

  /// Retains civil components, including the day in timestamp strings.
  String date(Object? value) {
    DateTime? day;
    if (value is DateTime) day = value;
    if (value is String) {
      final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|T| )')
          .firstMatch(value);
      if (match != null) {
        final y = int.parse(match[1]!);
        final m = int.parse(match[2]!);
        final d = int.parse(match[3]!);
        final candidate = DateTime.utc(y, m, d);
        if (candidate.year == y && candidate.month == m && candidate.day == d) {
          day = candidate;
        }
      }
    }
    if (day == null) return '—';
    final pattern = switch (locale.languageCode) {
      'it' => 'dd/MM/yyyy',
      'de' => 'dd.MM.yyyy',
      'en' when locale.countryCode == 'GB' => 'dd/MM/yyyy',
      _ => null,
    };
    return (pattern == null ? DateFormat.yMd(name) : DateFormat(pattern, name))
        .format(day);
  }

  String percent(double? ratio, {int digits = 2}) => ratio == null
      ? '—'
      : '${_decimal((ratio * 100).toStringAsFixed(digits), minimum: digits)}%';
  String time(DateTime value) => DateFormat.Hm(name).format(value);
  String quantity(Object? value) => _decimal(value, maximum: 4);
  String money(Object? value, String? currency, {bool detailed = false}) {
    if (value == null) return '—';
    final digits =
        NumberFormat.currency(
          locale: name,
          name: currency ?? 'XXX',
        ).decimalDigits ??
        2;
    return '${_decimal(value, minimum: digits, maximum: detailed ? (digits > 4 ? digits : 4) : digits)}${currency == null || currency.isEmpty ? '' : ' $currency'}';
  }

  String price(Object? value, String? currency) =>
      money(value, currency, detailed: true);

  String _decimal(Object? value, {int minimum = 0, int? maximum}) {
    if (value == null) return '—';
    final raw = value is num ? formatActivityNumber(value) : value.toString();
    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$').firstMatch(raw);
    if (match == null) return '—';
    var whole = match[2]!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    var fraction = (match[3] ?? '').replaceFirst(RegExp(r'0+$'), '');
    if (maximum != null && fraction.length > maximum) {
      final original = fraction;
      var scaled = BigInt.parse('$whole${fraction.substring(0, maximum)}');
      if (int.parse(fraction[maximum]) >= 5) scaled += BigInt.one;
      // Do not turn a nonzero amount into a misleading zero.
      if (scaled != BigInt.zero) {
        final rounded = scaled.toString().padLeft(maximum + 1, '0');
        whole = maximum == 0
            ? rounded
            : rounded.substring(0, rounded.length - maximum);
        fraction = maximum == 0
            ? ''
            : rounded.substring(rounded.length - maximum);
      } else {
        fraction = original;
      }
    }
    fraction = fraction.replaceFirst(RegExp(r'0+$'), '').padRight(minimum, '0');
    final symbols = _numbers.symbols;
    final sample = _numbers.format(123456789);
    final groups = sample.split(symbols.GROUP_SEP);
    final primary = groups.length > 1 ? groups.last.runes.length : 0;
    final secondary = groups.length > 2
        ? groups[groups.length - 2].runes.length
        : primary;
    if (primary > 0) {
      final chunks = <String>[];
      var size = primary;
      while (whole.length > size) {
        chunks.insert(0, whole.substring(whole.length - size));
        whole = whole.substring(0, whole.length - size);
        size = secondary;
      }
      chunks.insert(0, whole);
      whole = chunks.join(symbols.GROUP_SEP);
    }
    var result =
        '$whole${fraction.isEmpty ? '' : '${symbols.DECIMAL_SEP}$fraction'}';
    if (match[1] == '-' &&
        RegExp(r'[1-9]').hasMatch('${match[2]}${match[3] ?? ''}')) {
      result = '${symbols.MINUS_SIGN}$result';
    }
    final zero = symbols.ZERO_DIGIT.runes.single;
    if (zero != 48) {
      result = result.replaceAllMapped(
        RegExp(r'[0-9]'),
        (m) => String.fromCharCode(zero + int.parse(m[0]!)),
      );
    }
    return result;
  }
}
