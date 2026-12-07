enum ActivityValidationKind {
  amount,
  precision,
  removalRequiresExisting,
  type,
  currency,
  asset,
  date,
  accountDisassociation,
  manualSource,
  id,
  cashLink,
  sessionUnavailable,
  instrumentRequired,
  taxUnsupported,
  cashConfirmationUnsupported,
  draft,
}

class ActivityValidationException extends FormatException {
  const ActivityValidationException(this.kind, String message, {this.field})
    : super(message);
  final ActivityValidationKind kind;
  final String? field;
}

/// Presentation metadata only; never included in an activity REST payload.
enum ActivityCashDescription {
  keepExisting,
  defaultUnverified,
  defaultYes,
  defaultNo,
}

/// Currency codes are case-sensitive financial units. GBp and ZAc are
/// supported Ghostfolio subunits, not spellings of GBP and ZAR. ILA and USX
/// already satisfy the uppercase shape. Never normalize or rescale here.
bool isActivityCurrencyCode(String value) =>
    RegExp(r'^[A-Z]{3}$').hasMatch(value) ||
    const {'GBp', 'ZAc'}.contains(value);

/// Types supported by the shared CREATE/EDIT form, independent of permissions
/// and backend-specific tax/Cash capabilities. Other types remain readable.
const activityEditorSupportedTypes = <String>[
  'BUY',
  'SELL',
  'DIVIDEND',
  'FEE',
  'INTEREST',
];

bool isActivityEditorTypeSupported(String? type) =>
    activityEditorSupportedTypes.contains(type);

/// Expands the shortest round-trip double representation without rounding.
String formatActivityNumber(num value) {
  if (value == 0) return '0';
  final text = value.toString();
  if (!text.contains(RegExp('[eE]'))) {
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }
  final parts = text.toLowerCase().split('e');
  final negative = parts.first.startsWith('-');
  final mantissa = negative ? parts.first.substring(1) : parts.first;
  final dot = mantissa.indexOf('.');
  final digits = mantissa.replaceAll('.', '');
  final point = (dot < 0 ? mantissa.length : dot) + int.parse(parts.last);
  final String result;
  if (point <= 0) {
    result = '0.${'0' * -point}$digits';
  } else if (point >= digits.length) {
    result = digits + '0' * (point - digits.length);
  } else {
    result = '${digits.substring(0, point)}.${digits.substring(point)}';
  }
  return '${negative ? '-' : ''}$result';
}

/// DTOs for Ghostfolio activity writes. These are deliberately independent
/// of the read-only PortfolioActivity presentation model.
class EditableActivity {
  const EditableActivity({
    required this.id,
    required this.type,
    required this.date,
    required this.currency,
    required this.symbol,
    required this.dataSource,
    required this.quantity,
    required this.unitPrice,
    required this.fee,
    this.tax,
    this.comment,
    this.accountId,
    this.assetCurrency,
    this.assetName,
    this.tagIds,
    this.updateAccountBalance,
  });

  final String id, type, date, currency, symbol, dataSource;
  final double quantity, unitPrice, fee;
  final double? tax;
  final String? comment, accountId, assetCurrency, assetName;
  final List<String>? tagIds;
  final bool? updateAccountBalance;

  factory EditableActivity.fromJson(Map<String, dynamic> json) {
    final asset = json['assetProfile'];
    if (asset is! Map<String, dynamic>) {
      throw const FormatException('Missing asset profile');
    }
    String string(Map<String, dynamic> map, String key) {
      final value = map[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Missing $key');
      }
      return value;
    }

    double number(String key) {
      final value = json[key];
      if (value is! num || !value.isFinite || value < 0) {
        throw FormatException('Invalid $key');
      }
      return value.toDouble();
    }

    final tags = json['tagIds'] ?? json['tags'];
    List<String>? tagIds;
    if (tags != null) {
      if (tags is! List) throw const FormatException('Invalid tags');
      tagIds = List.unmodifiable(
        tags.map((item) {
          final id = item is Map ? item['id'] : item;
          if (id is! String || id.isEmpty) {
            throw const FormatException('Invalid tag ID');
          }
          return id;
        }),
      );
    }
    final tax = json['tax'];
    if (tax != null && (tax is! num || !tax.isFinite || tax < 0)) {
      throw const FormatException('Invalid tax');
    }
    final updateBalance = json['updateAccountBalance'];
    if (updateBalance != null && updateBalance is! bool) {
      throw const FormatException('Invalid cash flag');
    }
    final date = string(json, 'date');
    if (DateTime.tryParse(date) == null) {
      throw const FormatException('Invalid date');
    }
    final transactionCurrency = json['currency'];
    final currency = transactionCurrency == null
        ? string(asset, 'currency')
        : string(json, 'currency');

    return EditableActivity(
      id: string(json, 'id'),
      type: string(json, 'type'),
      date: date,
      currency: currency,
      symbol: string(asset, 'symbol'),
      dataSource: string(asset, 'dataSource'),
      assetName: asset['name'] is String ? asset['name'] as String : null,
      assetCurrency: asset['currency'] is String
          ? asset['currency'] as String
          : null,
      quantity: number('quantity'),
      unitPrice: number('unitPrice'),
      fee: number('fee'),
      tax: tax?.toDouble(),
      comment: json['comment'] is String ? json['comment'] as String : null,
      accountId: json['accountId'] is String
          ? json['accountId'] as String
          : null,
      tagIds: tagIds,
      updateAccountBalance: updateBalance as bool?,
    );
  }
}

/// Form values are retained as decimal strings until serialization. No
/// toStringAsFixed, monetary rounding, or base-currency conversion is used.
class ActivityWriteRequest {
  const ActivityWriteRequest({
    required this.type,
    required this.date,
    required this.currency,
    required this.symbol,
    required this.dataSource,
    required this.quantity,
    required this.unitPrice,
    required this.fee,
    this.tax,
    this.comment,
    this.accountId,
    this.customCurrency,
    this.clearComment = false,
    this.clearTax = false,
    this.updateAccountBalance,
    this.cashUpdateDescription,
    this.cashDescription,
  });

  final String? cashUpdateDescription;
  final ActivityCashDescription? cashDescription;
  final bool clearComment, clearTax;
  final String type, date, currency, symbol, dataSource;
  final String quantity, unitPrice, fee;
  final String? tax, comment, accountId, customCurrency;
  final bool? updateAccountBalance;

  static final _decimal = RegExp(r'^(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$');
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static const _types = {
    'BUY',
    'SELL',
    'DIVIDEND',
    'FEE',
    'INTEREST',
    'LIABILITY',
  };

  static num _amount(String input, String field, {bool updating = false}) {
    if (!_decimal.hasMatch(input)) {
      throw ActivityValidationException(
        ActivityValidationKind.amount,
        'Invalid $field',
        field: field,
      );
    }
    final digits = input.replaceFirst('.', '').replaceFirst(RegExp(r'^0+'), '');
    final result = num.tryParse(input);
    if (result == null ||
        !result.isFinite ||
        result < 0 ||
        (result == 0 && digits.isNotEmpty)) {
      throw ActivityValidationException(
        ActivityValidationKind.amount,
        'Invalid $field',
        field: field,
      );
    }
    // CREATE retains its existing precision bound. EDIT also accepts the
    // exact shortest round-trip representation of an existing backend double.
    String canonical(String text) => text.contains('.')
        ? text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
        : text;
    if (digits.length > 15 &&
        (!updating ||
            canonical(formatActivityNumber(result.toDouble())) !=
                canonical(input))) {
      throw ActivityValidationException(
        ActivityValidationKind.precision,
        'Excessive decimal precision in $field',
        field: field,
      );
    }
    return result;
  }

  Map<String, dynamic> toCreateJson() => _buildJson();

  Map<String, dynamic> toUpdateJson(
    String activityId, {
    bool clearAccount = false,
  }) => _buildJson(activityId: activityId, clearAccount: clearAccount);

  // Compatibility for the existing model tests and future callers. Prefer
  // the explicit create/update methods at integration boundaries.
  Map<String, dynamic> toJson({String? activityId}) =>
      _buildJson(activityId: activityId);

  static bool _validCivilDate(String value) {
    if (!_date.hasMatch(value)) return false;
    final year = int.parse(value.substring(0, 4));
    final month = int.parse(value.substring(5, 7));
    final day = int.parse(value.substring(8, 10));
    if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31) {
      return false;
    }
    final parsed = DateTime.utc(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day;
  }

  Map<String, dynamic> _buildJson({
    String? activityId,
    bool clearAccount = false,
  }) {
    if ((clearComment || clearTax) && activityId == null) {
      throw const ActivityValidationException(
        ActivityValidationKind.removalRequiresExisting,
        'Removal requires an existing activity',
      );
    }
    if (!_types.contains(type)) {
      throw const ActivityValidationException(
        ActivityValidationKind.type,
        'Invalid activity type',
      );
    }
    if (!isActivityCurrencyCode(currency) ||
        (customCurrency != null && !isActivityCurrencyCode(customCurrency!))) {
      throw const ActivityValidationException(
        ActivityValidationKind.currency,
        'Invalid currency',
      );
    }
    if (symbol.trim().isEmpty ||
        symbol.length > 255 ||
        symbol.contains(RegExp(r'[\r\n]')) ||
        !RegExp(r'^[A-Za-z0-9_]+$').hasMatch(dataSource)) {
      throw const ActivityValidationException(
        ActivityValidationKind.asset,
        'Invalid asset identifier',
      );
    }
    if (!_validCivilDate(date)) {
      throw const ActivityValidationException(
        ActivityValidationKind.date,
        'Invalid activity date',
      );
    }
    if (clearAccount && (activityId == null || accountId != null)) {
      throw const ActivityValidationException(
        ActivityValidationKind.accountDisassociation,
        'Invalid account disassociation',
      );
    }
    if ((type == 'FEE' || type == 'INTEREST' || type == 'LIABILITY') &&
        dataSource != 'MANUAL') {
      throw const ActivityValidationException(
        ActivityValidationKind.manualSource,
        'Manual activity requires MANUAL data source',
      );
    }
    if (activityId != null &&
        !RegExp(r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$')
            .hasMatch(activityId)) {
      throw const ActivityValidationException(
        ActivityValidationKind.id,
        'Invalid activity ID',
      );
    }
    final payload = <String, dynamic>{
      'id': ?activityId,
      'type': type,
      'date': date,
      'currency': currency,
      'symbol': symbol.trim(),
      'dataSource': dataSource,
      'quantity': _amount(quantity, 'quantity', updating: activityId != null),
      'unitPrice': _amount(
        unitPrice,
        'unitPrice',
        updating: activityId != null,
      ),
      'fee': _amount(fee, 'fee', updating: activityId != null),
      if (clearTax) 'tax': 0,
      if (!clearTax && tax != null)
        'tax': _amount(tax!, 'tax', updating: activityId != null),
      if (clearComment) 'comment': '',
      if (!clearComment && comment != null) 'comment': comment,
      if (clearAccount) 'accountId': null,
      if (!clearAccount && accountId != null) 'accountId': accountId,
      if (customCurrency != null) 'customCurrency': customCurrency,
      if (updateAccountBalance != null)
        'updateAccountBalance': updateAccountBalance,
    };
    // Deliberately omit tags: PUT preserves existing tags on the backend.
    // Cash confirmations are supplied separately after explicit user consent.
    return payload;
  }
}

/// Validated negative-cash confirmation returned by Ghostfolio-NG.
/// The UI must ask the user before passing this to a mutation.
class CashWriteConfirmation {
  const CashWriteConfirmation._(
    this.accountId,
    this.revision,
    this.negativeBalanceDate, [
    this._previousRevisions = const {},
  ]);

  final String accountId;
  final int revision;
  final String negativeBalanceDate;
  final Map<String, int> _previousRevisions;

  CashWriteConfirmation withPrevious(CashWriteConfirmation previous) =>
      CashWriteConfirmation._(
        accountId,
        revision,
        negativeBalanceDate,
        Map.unmodifiable({
          ...previous._previousRevisions,
          previous.accountId: previous.revision,
        }),
      );

  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );
  static final _civil = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  factory CashWriteConfirmation.fromChallenge(Map<String, dynamic> details) {
    if (details['code'] != 'CASH_CONFIRMATION_REQUIRED' ||
        details['accountId'] is! String ||
        !_uuid.hasMatch(details['accountId'] as String) ||
        details['revision'] is! int ||
        (details['revision'] as int) < 0 ||
        (details['revision'] as int) > 2147483647 ||
        details['negativeBalanceDate'] is! String) {
      throw const FormatException('Invalid cash confirmation challenge');
    }
    final date = details['negativeBalanceDate'] as String;
    if (!_civil.hasMatch(date)) {
      throw const FormatException('Invalid negative balance date');
    }
    final year = int.parse(date.substring(0, 4));
    final month = int.parse(date.substring(5, 7));
    final day = int.parse(date.substring(8, 10));
    if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31) {
      throw const FormatException('Invalid negative balance date');
    }
    final parsed = DateTime.utc(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      throw const FormatException('Invalid negative balance date');
    }
    return CashWriteConfirmation._(
      details['accountId'] as String,
      details['revision'] as int,
      date,
    );
  }

  Map<String, dynamic> toJson() => {
    'confirmNegativeBalance': true,
    'cashRevisions': {..._previousRevisions, accountId: revision},
  };
}
