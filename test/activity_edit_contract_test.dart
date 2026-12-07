import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/portfolio_client.dart';

const id = '11111111-2222-4333-8444-555555555555';
const accountId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const otherAccountId = 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';

class Contract {
  Contract({
    this.currency = 'EUR',
    this.assetCurrency = 'USD',
    this.ng = true,
    this.quantity = 3,
    this.price = 99,
    this.fee = 1.25,
    this.tax = 0.75,
  });
  final String? currency;
  final String assetCurrency;
  final bool ng;
  final double quantity, price, fee, tax;
  final writes = <Map<String, dynamic>>[];
  late final reader = PortfolioClient(
    clientFactory: () => MockClient((req) async {
      if (req.url.path == '/api/v1/user') {
        return response({
          'id': 'user',
          'permissions': ['updateActivity'],
          'scopes': ['activity:update'],
          'settings': {'baseCurrency': 'EUR'},
        });
      }
      expect(req.url.path, '/api/v1/activities/$id');
      return response({
        'id': id,
        'type': 'BUY',
        'date': '2026-11-28',
        'currency': currency,
        'quantity': quantity,
        'unitPrice': price,
        'fee': fee,
        if (ng) 'tax': tax,
        'accountId': accountId,
        'comment': 'Original note',
        'assetProfile': {
          'symbol': 'ETF',
          'dataSource': 'YAHOO',
          'currency': assetCurrency,
        },
      });
    }),
  );
  late final service = ActivityManagementService(
    reader: reader,
    writer: ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        expect(req.method, 'PUT');
        expect(req.url.path, '/api/v1/activities/$id');
        expect(req.headers['authorization'], 'Bearer jwt');
        writes.add(jsonDecode(req.body) as Map<String, dynamic>);
        return response({'id': id});
      }),
    ),
  );
}

http.Response response(Object json) => http.Response(
  jsonEncode(json),
  200,
  headers: {'content-type': 'application/json'},
);

Future<void> mount(
  WidgetTester tester,
  Contract api, {
  bool includeOriginalAccount = true,
}) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final original = await api.service.load(
    serverUrl: 'https://example.test',
    jwt: 'jwt',
    activityId: id,
  );
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityEditorPage(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        initialActivity: original,
        accounts: [
          if (includeOriginalAccount)
            const PortfolioAccount(
              id: accountId,
              name: 'Brokerage',
              currency: 'EUR',
            ),
          const PortfolioAccount(
            id: otherAccountId,
            name: 'Other account',
            currency: 'USD',
          ),
        ],
        activityService: api.service,
        sessionLease: ActivitySessionLease(),
        isGhostfolioNg: api.ng,
        baseCurrency: 'EUR',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder field(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(TextFormField));
Future<void> review(WidgetTester tester) async {
  final button = find.text('Review changes');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('activity-update-save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'missing original catalog account remains explicit in review and PUT',
    (tester) async {
      final api = Contract();
      await mount(tester, api, includeOriginalAccount: false);
      expect(find.text('Original account (unavailable)'), findsOneWidget);
      await review(tester);
      expect(find.text('Original account (unavailable)'), findsOneWidget);
      expect(find.text('No account'), findsNothing);
      await save(tester);
      expect(api.writes.single['accountId'], accountId);
    },
  );

  for (final (currency, assetCurrency, expected) in <(String?, String, String)>[
    ('EUR', 'USD', 'EUR'),
    ('USD', 'EUR', 'USD'),
    (null, 'USD', 'USD'),
  ]) {
    testWidgets(
      'DTO editor review PUT keeps $currency / $assetCurrency as $expected',
      (tester) async {
        final api = Contract(currency: currency, assetCurrency: assetCurrency);
        await mount(tester, api);
        await tester.enterText(field('Notes (optional)'), 'Changed note');
        await review(tester);
        expect(find.text('297.00 $expected'), findsOneWidget);
        expect(find.text('99.00 $expected'), findsOneWidget);
        expect(api.writes, isEmpty);
        await save(tester);
        expect(api.writes.single, containsPair('currency', expected));
        expect(api.writes.single, containsPair('quantity', 3));
        expect(api.writes.single, containsPair('unitPrice', 99));
        expect(api.writes.single, containsPair('fee', 1.25));
        expect(api.writes.single, containsPair('tax', 0.75));
        expect(api.writes.single, containsPair('comment', 'Changed note'));
        expect(api.writes.single, containsPair('accountId', accountId));
      },
    );
  }
  for (final quantity in [3.0, 3.125, 0.0000001, 1e-20, 0.1234567890123456]) {
    testWidgets('small numeric prefill survives review and PUT for $quantity', (
      tester,
    ) async {
      final api = Contract(
        quantity: quantity,
        price: 1e-10,
        fee: 1e-8,
        tax: 1e-9,
      );
      await mount(tester, api);
      final text = tester
          .widget<TextFormField>(field('Quantity'))
          .controller!
          .text;
      expect(text.contains('e'), isFalse);
      if (quantity == 3) expect(text, '3');
      for (final label in ['Unit price', 'Fee', 'Tax (optional)']) {
        expect(
          tester
              .widget<TextFormField>(field(label))
              .controller!
              .text
              .contains('e'),
          isFalse,
        );
      }
      await review(tester);
      expect(find.text('0.0000000001 EUR'), findsOneWidget);
      await save(tester);
      final payload = api.writes.single;
      expect(payload['quantity'], quantity);
      expect(payload['unitPrice'], 1e-10);
      expect(payload['fee'], 1e-8);
      expect(payload['tax'], 1e-9);
    });
  }
  for (final ng in [false, true]) {
    testWidgets(
      'changed account notes and tax match review and PUT on NG=$ng',
      (tester) async {
        final api = Contract(ng: ng);
        await mount(tester, api);
        await tester.tap(find.byType(DropdownButtonFormField<String?>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Other account · USD').last);
        await tester.pumpAndSettle();
        await tester.enterText(field('Notes (optional)'), 'Changed note');
        if (ng) await tester.enterText(field('Tax (optional)'), '0.125');
        await review(tester);
        expect(find.text('Other account'), findsOneWidget);
        expect(find.text('297.00 EUR'), findsOneWidget);
        if (ng) expect(find.text('0.125 EUR'), findsOneWidget);
        await save(tester);
        expect(api.writes.single['accountId'], otherAccountId);
        expect(api.writes.single['comment'], 'Changed note');
        expect(api.writes.single['tax'], ng ? 0.125 : null);
        expect(api.writes.single['currency'], 'EUR');
      },
    );

    testWidgets('explicit removals match review and HTTP payload on NG=$ng', (
      tester,
    ) async {
      final api = Contract(ng: ng);
      await mount(tester, api);
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No account').last);
      await tester.pumpAndSettle();
      await tester.enterText(field('Notes (optional)'), '');
      if (ng) await tester.enterText(field('Tax (optional)'), '');
      await review(tester);
      expect(find.text('No account'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Removed'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Removed'), findsOneWidget);
      if (ng) expect(find.text('0.00 EUR'), findsOneWidget);
      await save(tester);
      expect(api.writes.single.containsKey('accountId'), isTrue);
      expect(api.writes.single['accountId'], isNull);
      expect(api.writes.single['comment'], '');
      if (ng) {
        expect(api.writes.single['tax'], 0);
      } else {
        expect(api.writes.single.containsKey('tax'), isFalse);
      }
    });
    testWidgets('unchanged optional values survive HTTP PUT on NG=$ng', (
      tester,
    ) async {
      final api = Contract(ng: ng);
      await mount(tester, api);
      await review(tester);
      await save(tester);
      expect(api.writes.single['accountId'], accountId);
      expect(api.writes.single['comment'], 'Original note');
      expect(api.writes.single['tax'], ng ? 0.75 : null);
    });
  }
  for (final ng in [false, true]) {
    for (final (currency, assetCurrency, expected)
        in <(String?, String, String)>[
          ('GBp', 'GBp', 'GBp'),
          ('GBp', 'GBP', 'GBp'),
          ('GBP', 'GBp', 'GBP'),
          (null, 'GBp', 'GBp'),
          ('ZAc', 'ZAR', 'ZAc'),
          ('ILA', 'ILS', 'ILA'),
          ('USX', 'USD', 'USX'),
        ]) {
      for (final change in ['notes', 'quantity', 'price']) {
        testWidgets('subunit EDIT $currency/$assetCurrency $change NG=$ng', (
          tester,
        ) async {
          final api = Contract(
            currency: currency,
            assetCurrency: assetCurrency,
            ng: ng,
          );
          await mount(tester, api);
          expect(find.text('Currency: $expected'), findsOneWidget);
          await tester.enterText(field('Notes (optional)'), 'Changed note');
          final quantity = change == 'quantity' ? 3.5 : 3;
          final price = change == 'price' ? 100.125 : 99;
          if (change == 'quantity') {
            await tester.enterText(field('Quantity'), '3.5');
          }
          if (change == 'price') {
            await tester.enterText(field('Unit price'), '100.125');
          }
          await review(tester);
          expect(
            find.byKey(const ValueKey('activity-review-primary-amount')),
            findsOneWidget,
          );
          final gross = change == 'quantity'
              ? '346.50'
              : change == 'price'
              ? '300.375'
              : '297.00';
          expect(
            tester
                .widget<Text>(
                  find.byKey(const ValueKey('activity-review-primary-amount')),
                )
                .data,
            '$gross $expected',
          );
          expect(
            find.text('${change == 'price' ? '100.125' : '99.00'} $expected'),
            findsOneWidget,
          );
          expect(find.text('1.25 $expected'), findsOneWidget);
          if (ng) expect(find.text('0.75 $expected'), findsOneWidget);
          expect(api.writes, isEmpty);
          await save(tester);
          final payload = api.writes.single;
          expect(payload['currency'], expected);
          expect(payload['quantity'], quantity);
          expect(payload['unitPrice'], price);
          expect(payload['quantity'] * payload['unitPrice'], quantity * price);
          expect(payload['fee'], 1.25);
          expect(payload.containsKey('tax'), ng);
          if (ng) expect(payload['tax'], 0.75);
          expect(payload['comment'], 'Changed note');
          expect(payload.containsKey('customCurrency'), isFalse);
          expect(payload.containsKey('updateAccountBalance'), isFalse);
          expect(find.text('Activity updated successfully.'), findsOneWidget);
        });
      }
    }
  }
}
