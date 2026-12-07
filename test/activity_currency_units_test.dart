import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'package:spookyfolio/activity_delete_flow.dart';

import 'activity_detail_page_test.dart' as detail;

http.Response response(Object json) => http.Response(
  jsonEncode(json),
  200,
  headers: {'content-type': 'application/json'},
);
Finder field(String label) => find.widgetWithText(TextFormField, label);

void largeScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ActivityWriteRequest draft(String currency, {String? customCurrency}) =>
    ActivityWriteRequest(
      type: 'BUY',
      date: '2026-11-28',
      currency: currency,
      customCurrency: customCurrency,
      symbol: 'TEST.L',
      dataSource: 'YAHOO',
      quantity: '3.125',
      unitPrice: '100.125',
      fee: '1.25',
      tax: '0.75',
    );

void main() {
  for (final code in ['GBp', 'ZAc', 'ILA', 'USX']) {
    test(
      'CREATE and PUT preserve supported subunit $code and customCurrency',
      () {
        for (final payload in [
          draft(code).toCreateJson(),
          draft(code).toUpdateJson(detail.activityId),
          draft('GBP', customCurrency: code).toCreateJson(),
          draft('GBP', customCurrency: code).toUpdateJson(detail.activityId),
        ]) {
          expect(
            payload['currency'],
            payload.containsKey('customCurrency') ? 'GBP' : code,
          );
          if (payload.containsKey('customCurrency')) {
            expect(payload['customCurrency'], code);
          }
          expect(payload['quantity'], 3.125);
          expect(payload['unitPrice'], 100.125);
          expect(payload['fee'], 1.25);
          expect(payload['tax'], 0.75);
        }
      },
    );
  }
  test('unknown casing is rejected rather than silently normalized', () {
    for (final currency in ['gbp', 'GBX', 'ZAC', 'gBp', 'Zac', '']) {
      // Uppercase GBX/ZAC retain the pre-existing DTO shape; the backend
      // remains responsible for ISO/catalog validity. No alias is inferred.
      if (currency == 'GBX' || currency == 'ZAC') {
        expect(draft(currency).toCreateJson()['currency'], currency);
      } else {
        expect(() => draft(currency).toCreateJson(), throwsFormatException);
      }
    }
  });
  test('missing transaction currency inherits exact asset unit; missing both fails', () {
    final json = <String, dynamic>{
      'id': detail.activityId,
      'type': 'BUY',
      'date': '2026-11-28',
      'quantity': 3,
      'unitPrice': 100,
      'fee': 1.25,
      'assetProfile': {
        'symbol': 'TEST.L',
        'dataSource': 'YAHOO',
        'currency': 'GBp',
      },
    };
    for (final absent in [false, true]) {
      if (absent) {
        json.remove('currency');
      } else {
        json['currency'] = null;
      }
      expect(EditableActivity.fromJson(json).currency, 'GBp');
    }
    json['currency'] = 'GBP';
    expect(EditableActivity.fromJson(json).currency, 'GBP');
    json['currency'] = null;
    (json['assetProfile'] as Map).remove('currency');
    expect(() => EditableActivity.fromJson(json), throwsFormatException);
    json['currency'] = '';
    (json['assetProfile'] as Map)['currency'] = 'GBp';
    expect(() => EditableActivity.fromJson(json), throwsFormatException);
  });

  for (final ng in [false, true]) {
    for (final currency in ['GBp', 'ZAc']) {
      for (final fromPortfolio in [false, true]) {
        testWidgets(
          'CREATE $currency portfolio=$fromPortfolio NG=$ng keeps editor review POST units',
          (tester) async {
            largeScreen(tester);
            final writes = <Map<String, dynamic>>[];
            final reader = PortfolioClient(
              clientFactory: () => MockClient((request) async {
                if (request.url.path == '/api/v1/user') {
                  return response({
                    'id': 'user',
                    'permissions': ['createActivity'],
                    'scopes': ['activity:create'],
                    'settings': {'baseCurrency': 'EUR'},
                  });
                }
                expect(request.url.path, '/api/v1/symbols/lookup');
                return response({
                  'items': [
                    {
                      'symbol': 'TEST.L',
                      'name': 'Subunit instrument',
                      'dataSource': 'YAHOO',
                      'currency': currency,
                    },
                  ],
                });
              }),
            );
            final service = ActivityManagementService(
              reader: reader,
              writer: ActivityWriteClient(
                clientFactory: () => MockClient((request) async {
                  expect(request.method, 'POST');
                  expect(request.url.path, '/api/v1/activities');
                  writes.add(jsonDecode(request.body) as Map<String, dynamic>);
                  return response({'id': detail.activityId});
                }),
              ),
            );
            await tester.pumpWidget(
              MaterialApp(
                localizationsDelegates: appLocalizationDelegates,

                home: ActivityEditorPage(
                  serverUrl: 'https://example.test',
                  jwt: 'jwt',
                  client: reader,
                  accounts: const [],
                  baseCurrency: 'EUR',
                  isGhostfolioNg: ng,
                  sessionLease: ActivitySessionLease(),
                  activityService: service,
                  portfolioHoldings: fromPortfolio
                      ? [
                          PortfolioHolding.fromJson({
                            'assetProfile': {
                              'symbol': 'TEST.L',
                              'name': 'Subunit instrument',
                              'dataSource': 'YAHOO',
                              'currency': currency,
                            },
                          }),
                        ]
                      : const [],
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Select instrument'));
            await tester.pumpAndSettle();
            if (!fromPortfolio) {
              await tester.enterText(
                find.byWidgetPredicate(
                  (w) =>
                      w is TextField &&
                      w.decoration?.hintText == 'Search by name or symbol',
                ),
                'TEST.L',
              );
              await tester.pump(const Duration(milliseconds: 350));
              await tester.pumpAndSettle();
            }
            expect(find.text('TEST.L · $currency'), findsOneWidget);
            await tester.tap(find.text('Subunit instrument'));
            await tester.pumpAndSettle();
            expect(find.text('Currency: $currency'), findsOneWidget);
            await tester.enterText(field('Quantity'), '3.125');
            await tester.enterText(field('Unit price'), '100');
            await tester.enterText(field('Fee'), '1.25');
            if (ng) await tester.enterText(field('Tax (optional)'), '0.75');
            await tester.ensureVisible(find.text('Review activity'));
            await tester.tap(find.text('Review activity'));
            await tester.pumpAndSettle();
            expect(find.text('312.50 $currency'), findsOneWidget);
            expect(find.text('100.00 $currency'), findsOneWidget);
            expect(find.text('1.25 $currency'), findsOneWidget);
            if (ng) expect(find.text('0.75 $currency'), findsOneWidget);
            expect(writes, isEmpty);
            await tester.tap(
              find.byKey(const ValueKey('activity-create-save')),
            );
            await tester.pumpAndSettle();
            final payload = writes.single;
            expect(payload['currency'], currency);
            expect(payload['unitPrice'], 100);
            expect(payload['quantity'], 3.125);
            expect(payload['fee'], 1.25);
            expect(payload.containsKey('tax'), ng);
            if (ng) expect(payload['tax'], 0.75);
            expect(payload.containsKey('customCurrency'), isFalse);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
    for (final fromAccount in [false, true]) {
      testWidgets(
        'manual CREATE uses exact account/base GBp NG=$ng account=$fromAccount',
        (tester) async {
          largeScreen(tester);
          final drafts = <ActivityWriteRequest>[];
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: appLocalizationDelegates,

              home: ActivityEditorPage(
                serverUrl: 'https://example.test',
                jwt: 'jwt',
                baseCurrency: fromAccount ? 'EUR' : 'GBp',
                initialAccountId: fromAccount ? detail.activityId : null,
                accounts: [
                  if (fromAccount)
                    const PortfolioAccount(
                      id: detail.activityId,
                      name: 'Pence',
                      currency: 'GBp',
                    ),
                ],
                isGhostfolioNg: ng,
                onDraftReady: drafts.add,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('BUY').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('FEE').last);
          await tester.pumpAndSettle();
          expect(find.text('Currency: GBp'), findsOneWidget);
          await tester.enterText(field('Description'), 'Fee');
          await tester.enterText(field('Amount'), '1.25');
          await tester.ensureVisible(find.text('Review activity'));
          await tester.tap(find.text('Review activity'));
          await tester.pumpAndSettle();
          expect(find.text('1.25 GBp'), findsWidgets);
          expect(drafts.single.toCreateJson()['currency'], 'GBp');
          expect(drafts.single.toCreateJson()['fee'], 1.25);
        },
      );
    }
  }

  for (final (currency, assetCurrency, expected) in <(String?, String, String)>[
    ('GBp', 'GBP', 'GBp'),
    ('GBP', 'GBp', 'GBP'),
    (null, 'GBp', 'GBp'),
  ]) {
    final original = PortfolioActivity(
      id: detail.activityId,
      date: DateTime.utc(2026, 11, 28),
      type: 'BUY',
      symbol: 'TEST.L',
      currency: currency,
      assetCurrency: assetCurrency,
      quantity: 3.125,
      unitPrice: 100,
      fee: 1.25,
      tax: 0.75,
      value: 312.5,
      unitPriceInAssetProfileCurrency: currency == 'GBP' ? 10000 : 1,
      feeInAssetProfileCurrency: currency == 'GBP' ? 125 : 0.0125,
      valueInBaseCurrency: 3.125,
      feeInBaseCurrency: 0.0125,
      taxInBaseCurrency: 0.0075,
    );
    testWidgets(
      'detail separates raw $currency/$assetCurrency from converted/base fields',
      (tester) async {
        largeScreen(tester);
        final api = detail.FakeActivityDetailClient()
          ..response = (id) async => original;
        await tester.pumpWidget(detail.detailApp(api));
        await tester.pumpAndSettle();
        expect(find.text('100.00 $expected'), findsOneWidget);
        expect(find.text('1.25 $expected'), findsOneWidget);
        expect(find.text('0.75 $expected'), findsOneWidget);
        expect(find.text('312.50 $expected'), findsWidgets);
        final converted = currency == 'GBP'
            ? '10,000.00 GBp'
            : '1.00 $assetCurrency';
        await tester.scrollUntilVisible(
          find.text(converted),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(converted), findsOneWidget);
        expect(find.text('3.125 USD'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'DELETE preview preserves raw $currency/$assetCurrency and sends no financial fields',
      (tester) async {
        largeScreen(tester);
        final writes = <http.Request>[];
        final reader = PortfolioClient(
          clientFactory: () => MockClient(
            (r) async => response({
              'id': 'user',
              'permissions': ['deleteActivity'],
              'scopes': ['activity:delete'],
              'settings': {},
            }),
          ),
        );
        final service = ActivityManagementService(
          reader: reader,
          writer: ActivityWriteClient(
            clientFactory: () => MockClient((r) async {
              writes.add(r);
              return response({'id': detail.activityId});
            }),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationDelegates,

            home: ActivityDeleteFlow(
              activityId: detail.activityId,
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              sessionLease: ActivitySessionLease(),
              service: service,
              activity: original,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('100.00 $expected'), findsOneWidget);
        expect(find.text('1.25 $expected'), findsOneWidget);
        expect(find.text('0.75 $expected'), findsOneWidget);
        expect(find.text('312.50 $expected'), findsOneWidget);
        expect(writes, isEmpty);
        final confirm = find.byKey(const ValueKey('activity-delete-confirm'));
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(writes.single.method, 'DELETE');
        expect(jsonDecode(writes.single.body), isEmpty);
      },
    );
  }
}
