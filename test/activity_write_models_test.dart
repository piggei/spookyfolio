import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_write_models.dart';

void main() {
  test('strict civil dates and update account semantics', () {
    ActivityWriteRequest withDate(String value) => ActivityWriteRequest(
      type: 'BUY',
      date: value,
      currency: 'EUR',
      symbol: 'ABC',
      dataSource: 'YAHOO',
      quantity: '1',
      unitPrice: '1',
      fee: '0',
    );
    for (final invalid in [
      '2026-02-29',
      '2026-04-31',
      '1969-12-31',
      '2026-11-28T00:00:00Z',
      '2026-13-01',
    ]) {
      expect(() => withDate(invalid).toCreateJson(), throwsFormatException);
    }
    expect(withDate('2024-02-29').toCreateJson()['date'], '2024-02-29');
    const id = '11111111-2222-3333-4444-555555555555';
    final request = withDate('2026-11-28');
    expect(request.toCreateJson().containsKey('id'), isFalse);
    expect(request.toUpdateJson(id).containsKey('accountId'), isFalse);
    expect(request.toUpdateJson(id, clearAccount: true)['accountId'], isNull);
    expect(() => request.toUpdateJson('invalid'), throwsFormatException);
    expect(request.toUpdateJson(id, clearAccount: true)['tags'], isNull);
    expect(request.toUpdateJson(id).containsKey('tags'), isFalse);
  });

  test('manual source and excessive precision are validated', () {
    ActivityWriteRequest manual(String source) => ActivityWriteRequest(
      type: 'FEE',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'Stamp duty',
      dataSource: source,
      quantity: '0',
      unitPrice: '0',
      fee: '2.50',
    );
    expect(manual('MANUAL').toCreateJson()['fee'], 2.5);
    expect(() => manual('YAHOO').toCreateJson(), throwsFormatException);
    final tooPrecise = ActivityWriteRequest(
      type: 'BUY',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'ABC',
      dataSource: 'YAHOO',
      quantity: '0.1234567890123456789',
      unitPrice: '1',
      fee: '0',
    );
    expect(() => tooPrecise.toCreateJson(), throwsFormatException);
  });

  const request = ActivityWriteRequest(
    type: 'BUY',
    date: '2026-11-28',
    currency: 'EUR',
    symbol: 'VWCE.MI',
    dataSource: 'YAHOO',
    quantity: '0.12345678',
    unitPrice: '123.456789',
    fee: '0',
    tax: '0',
    comment: 'Test note',
  );

  test('write request preserves original decimals and explicit zero', () {
    final json = request.toJson();
    expect(json['quantity'], 0.12345678);
    expect(json['unitPrice'], 123.456789);
    expect(json['fee'], 0);
    expect(json['tax'], 0);
    expect(json['comment'], 'Test note');
    expect(json.containsKey('tags'), isFalse);
    expect(json.containsKey('updateAccountBalance'), isFalse);
  });

  test('update includes ID and does not erase tags', () {
    final json = request.toJson(
      activityId: '11111111-2222-3333-4444-555555555555',
    );
    expect(json['id'], '11111111-2222-3333-4444-555555555555');
    expect(json.containsKey('tags'), isFalse);
  });

  test('editable activity resolves nullable transaction currency', () {
    final json = <String, dynamic>{
      'id': '11111111-2222-3333-4444-555555555555',
      'type': 'BUY',
      'date': '2026-11-28T00:00:00.000Z',
      'currency': null,
      'quantity': 3,
      'unitPrice': 99,
      'fee': 1.25,
      'assetProfile': {
        'symbol': 'TEST',
        'dataSource': 'YAHOO',
        'currency': 'USD',
      },
    };

    final inherited = EditableActivity.fromJson(json);
    expect(inherited.currency, 'USD');
    expect(inherited.assetCurrency, 'USD');

    final explicit = EditableActivity.fromJson({...json, 'currency': 'EUR'});
    expect(explicit.currency, 'EUR');
    expect(explicit.assetCurrency, 'USD');

    expect(
      () => EditableActivity.fromJson({
        ...json,
        'assetProfile': {'symbol': 'TEST', 'dataSource': 'YAHOO'},
      }),
      throwsFormatException,
    );

    expect(
      () => EditableActivity.fromJson({...json, 'currency': ''}),
      throwsFormatException,
    );
  });

  test('editable activity reads original amounts and tag identifiers', () {
    final activity = EditableActivity.fromJson({
      'id': 'activity-1',
      'type': 'DIVIDEND',
      'date': '2026-11-28T00:00:00.000Z',
      'currency': 'EUR',
      'quantity': 1,
      'unitPrice': 40.5,
      'fee': 0,
      'tax': 10.5,
      'comment': 'Dividend note',
      'accountId': 'account-1',
      'tags': [
        {'id': 'tag-1', 'name': 'Income'},
      ],
      'assetProfile': {
        'symbol': 'ABC',
        'dataSource': 'YAHOO',
        'currency': 'USD',
      },
    });
    expect(activity.unitPrice, 40.5);
    expect(activity.tax, 10.5);
    expect(activity.assetCurrency, 'USD');
    expect(activity.tagIds, ['tag-1']);
    expect(activity.date, '2026-11-28T00:00:00.000Z');
  });

  test('invalid and negative decimals are rejected', () {
    for (final invalid in ['-1', 'NaN', 'Infinity', '1,5', '1e1000', '']) {
      final bad = ActivityWriteRequest(
        type: 'SELL',
        date: '2026-11-28',
        currency: 'EUR',
        symbol: 'ABC',
        dataSource: 'YAHOO',
        quantity: invalid,
        unitPrice: '1',
        fee: '0',
      );
      expect(() => bad.toJson(), throwsFormatException);
    }
  });

  test('cash balance update is opt-in and explicit', () {
    final json = const ActivityWriteRequest(
      type: 'FEE',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'Stamp duty',
      dataSource: 'MANUAL',
      quantity: '1',
      unitPrice: '2',
      fee: '0',
      updateAccountBalance: false,
    ).toJson();
    expect(json['updateAccountBalance'], isFalse);
  });

  test(
    'editable manual activity keeps technical symbol separate from name',
    () {
      final activity = EditableActivity.fromJson({
        'id': '11111111-2222-3333-4444-555555555555',
        'type': 'FEE',
        'date': '2026-11-28T00:00:00.000Z',
        'currency': 'EUR',
        'quantity': 0,
        'unitPrice': 0,
        'fee': 2.5,
        'assetProfile': {
          'symbol': 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
          'name': 'Stamp duty',
          'dataSource': 'MANUAL',
        },
      });
      expect(activity.symbol, 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee');
      expect(activity.assetName, 'Stamp duty');
    },
  );

  test('cash confirmation rejects incomplete or invalid challenges', () {
    const account = '11111111-2222-3333-4444-555555555555';
    final valid = {
      'code': 'CASH_CONFIRMATION_REQUIRED',
      'accountId': account,
      'revision': 4,
      'negativeBalanceDate': '2026-11-28',
    };
    expect(CashWriteConfirmation.fromChallenge(valid).toJson(), {
      'confirmNegativeBalance': true,
      'cashRevisions': {account: 4},
    });
    for (final invalid in [
      {...valid, 'revision': -1},
      {...valid, 'accountId': 'invalid'},
      {...valid, 'negativeBalanceDate': '2026-02-30'},
      {...valid, 'code': 'OTHER_CONFLICT'},
    ]) {
      expect(
        () => CashWriteConfirmation.fromChallenge(invalid),
        throwsFormatException,
      );
    }
  });

  test('cash confirmation rejects revision overflow', () {
    const challenge = {
      'code': 'CASH_CONFIRMATION_REQUIRED',
      'accountId': '11111111-2222-3333-4444-555555555555',
      'revision': 2147483648,
      'negativeBalanceDate': '2026-11-28',
    };

    expect(
      () => CashWriteConfirmation.fromChallenge(challenge),
      throwsFormatException,
    );
  });

  test('lookup-compatible data sources survive CREATE serialization', () {
    for (final source in ['YAHOO', 'YAHOO_1', 'custom_feed']) {
      final request = ActivityWriteRequest(
        type: 'BUY',
        date: '2026-11-29',
        currency: 'EUR',
        symbol: 'VWCE.MI',
        dataSource: source,
        quantity: '1',
        unitPrice: '100',
        fee: '0',
      );

      final payload = request.toCreateJson();

      expect(payload['symbol'], 'VWCE.MI');
      expect(payload['dataSource'], source);
    }

    for (final source in ['', 'YAHOO-1', 'YAHOO\\nBAD']) {
      final request = ActivityWriteRequest(
        type: 'BUY',
        date: '2026-11-29',
        currency: 'EUR',
        symbol: 'VWCE.MI',
        dataSource: source,
        quantity: '1',
        unitPrice: '100',
        fee: '0',
      );

      expect(request.toCreateJson, throwsFormatException);
    }
  });
}
