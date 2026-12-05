/// NG Cash amounts remain exact decimal strings; no journal is calculated here.
String cashDecimal(Object? value) {
  if (value is! String ||
      !RegExp(r'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$').hasMatch(value) ||
      value.length > 100) {
    throw const FormatException('Invalid Cash decimal');
  }
  final parts = value.replaceFirst('-', '').split('.');
  if (parts.first.length > 35 || (parts.length > 1 && parts.last.length > 30)) {
    throw const FormatException('Cash precision exceeds server limits');
  }
  return value;
}

String cashId(String value) {
  if (!RegExp(r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$')
      .hasMatch(value)) {
    throw const FormatException('Invalid Cash identity');
  }
  return value;
}

String cashDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Invalid Cash date');
  }
  final d = DateTime.tryParse(value);
  if (d == null || d.toIso8601String().substring(0, 10) != value) {
    throw const FormatException('Invalid Cash date');
  }
  return value;
}

bool cashCanWriteProfile(
  List<String> permissions,
  List<String> scopes,
  bool restricted,
) =>
    !restricted &&
    permissions.contains('updateAccount') &&
    scopes.contains('account:update') &&
    scopes.contains('portfolio:read:values');

class CashEvent {
  CashEvent(this.json) {
    cashId(id);
    cashDate(date);
    if (type != 'MOVEMENT' && type != 'CHECKPOINT') {
      throw const FormatException('Unsupported Cash event');
    }
    cashDecimal(type == 'MOVEMENT' ? json['amount'] : json['balance']);
    if (json['fee'] != null) cashDecimal(json['fee']);
    if (sequence < 0) throw const FormatException('Invalid Cash sequence');
    if (classification != null &&
        !const [
          'EXTERNAL_CAPITAL',
          'INCOME',
          'EXPENSE',
        ].contains(classification)) {
      throw const FormatException('Unsupported Cash classification');
    }
  }
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get type => json['type'] as String;
  String get date => json['date'] as String;
  int get sequence => json['sequence'] as int;
  String get amount =>
      json[type == 'MOVEMENT' ? 'amount' : 'balance'] as String;
  String get fee => json['fee'] as String? ?? '0';
  String? get classification => json['economicClassification'] as String?;
  String? get comment => json['comment'] as String?;
  String? get orderId => json['orderId'] as String?;
  String? get transferId => json['transferId'] as String?;
  bool get linked =>
      orderId != null ||
      transferId != null ||
      json['transferCounterparty'] != null;
}

class CashSnapshot {
  CashSnapshot(Map<String, dynamic> json)
    : accountId = cashId(json['accountId'] as String),
      currency = json['currency'] as String,
      revision = json['revision'] as int,
      defaultUpdateCash = json['defaultUpdateCash'] as bool,
      supportsPortfolioPreference = json['includeCashInPortfolio'] is bool,
      includeCashInPortfolio = json['includeCashInPortfolio'] as bool? ?? true,
      automaticOpening = json['isAutomaticOpening'] as bool? ?? false,
      opening = Map<String, dynamic>.from(json['openingBalance'] as Map),
      events = List.unmodifiable(
        (json['events'] as List).map(
          (v) => CashEvent(Map<String, dynamic>.from(v as Map)),
        ),
      ),
      balances = List.unmodifiable(
        (json['balances'] as List).map(
          (v) => Map<String, dynamic>.from(v as Map),
        ),
      ) {
    if (currency.isEmpty || revision < 0 || revision > 2147483647) {
      throw const FormatException('Invalid Cash snapshot');
    }
    cashDate(opening['date']);
    cashDecimal(opening['balance']);
    for (final b in balances) {
      cashDate(b['date']);
      cashDecimal(b['value']);
    }
    final ids = <String>{};
    for (final e in events) {
      if (!ids.add(e.id)) throw const FormatException('Duplicate Cash event');
    }
  }
  final String accountId, currency;
  final int revision;
  final bool defaultUpdateCash, includeCashInPortfolio, automaticOpening;
  final bool supportsPortfolioPreference;
  final Map<String, dynamic> opening;
  final List<CashEvent> events;
  final List<Map<String, dynamic>> balances;
  String get currentBalance => balances.isEmpty
      ? opening['balance'] as String
      : balances.last['value'] as String;
}

class CashCommand {
  CashCommand({
    required this.method,
    required this.path,
    required Map<String, dynamic> payload,
    required this.label,
    required Map<String, int> accounts,
    this.eventId,
    Map<String, String> currencies = const {},
    this.allowEmpty = false,
  }) : accounts = Map.unmodifiable(accounts),
       currencies = Map.unmodifiable(currencies),
       payload = Map.unmodifiable({
         for (final e in payload.entries)
           e.key: e.value is Map
               ? Map.unmodifiable(Map<String, dynamic>.from(e.value as Map))
               : e.value,
       });
  final String method, path, label;
  final Map<String, dynamic> payload;
  final Map<String, int> accounts;
  final Map<String, String> currencies;
  final String? eventId;
  final bool allowEmpty;
}

CashCommand cashEventCommand(
  CashSnapshot snapshot,
  Map<String, dynamic> event, {
  String? eventId,
}) {
  final type = event['type'];
  if (type != 'MOVEMENT' && type != 'CHECKPOINT') {
    throw const FormatException('Invalid Cash event');
  }
  cashDecimal(event[type == 'MOVEMENT' ? 'amount' : 'balance']);
  cashDecimal(event['fee'] ?? '0');
  cashDate(event['date']);
  if (type == 'CHECKPOINT' &&
      (event['economicClassification'] != null ||
          (event['fee'] ?? '0') != '0')) {
    throw const FormatException(
      'Reconciliations have no fee or classification',
    );
  }
  if (event['economicClassification'] != null &&
      !const [
        'EXTERNAL_CAPITAL',
        'INCOME',
        'EXPENSE',
      ].contains(event['economicClassification'])) {
    throw const FormatException('Invalid classification');
  }
  if (eventId != null) {
    final matching = snapshot.events.where((e) => e.id == eventId);
    if (matching.length != 1 || matching.single.linked) {
      throw const FormatException(
        'Edit the linked activity or transfer instead',
      );
    }
  }
  return CashCommand(
    method: eventId == null ? 'POST' : 'PUT',
    path:
        '/api/v1/account/${snapshot.accountId}/cash/events${eventId == null ? '' : '/${cashId(eventId)}'}',
    payload: {'expectedRevision': snapshot.revision, 'event': event},
    label: eventId == null ? 'Save Cash event' : 'Save Cash changes',
    accounts: {snapshot.accountId: snapshot.revision},
    currencies: {snapshot.accountId: snapshot.currency},
    eventId: eventId,
  );
}
