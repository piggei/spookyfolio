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

const account = '11111111-2222-4333-8444-555555555555';
Finder cash() => find.byKey(const ValueKey('activity-update-cash-balance'));
Finder field(String label) => find.widgetWithText(TextFormField, label);
String civil(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
Future<void> instrument(WidgetTester tester, String name) async {
  await tester.tap(find.textContaining('Select instrument').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

String invalidRolloverDate() {
  final now = DateTime.now();
  final previous = DateTime(now.year, now.month, 0);
  return '${previous.year}-${previous.month.toString().padLeft(2, '0')}-${(previous.day + now.day).toString().padLeft(2, '0')}';
}

void main() {
  for (final change in [
    'valid',
    'no account',
    'missing account',
    'BUY MANUAL',
    'account change',
    'date change',
    'future date',
    'invalid date',
    'type change',
    'instrument change',
  ]) {
    testWidgets(
      'standard CREATE cash eligibility editor review POST: $change',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final writes = <Map<String, dynamic>>[];
        final reader = PortfolioClient(
          clientFactory: () => MockClient((request) async {
            expect(request.method, 'GET');
            expect(request.url.path, '/api/v1/user');
            return http.Response(
              jsonEncode({
                'id': 'owner',
                'permissions': ['createActivity'],
                'scopes': ['activity:create'],
                'settings': {'baseCurrency': 'EUR'},
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        final service = ActivityManagementService(
          reader: reader,
          writer: ActivityWriteClient(
            clientFactory: () => MockClient((request) async {
              expect(request.method, 'POST');
              expect(request.url.path, '/api/v1/activities');
              writes.add(jsonDecode(request.body) as Map<String, dynamic>);
              return http.Response(
                '{"id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"}',
                200,
                headers: {'content-type': 'application/json'},
              );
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
              activityService: service,
              sessionLease: ActivitySessionLease(),
              baseCurrency: 'EUR',
              initialAccountId: change == 'no account'
                  ? null
                  : change == 'missing account'
                  ? '99999999-2222-4333-8444-555555555555'
                  : account,
              accounts: const [
                PortfolioAccount(id: account, name: 'Broker', currency: 'EUR'),
              ],
              portfolioHoldings: [
                for (final manual in [false, true])
                  PortfolioHolding.fromJson({
                    'assetProfile': {
                      'symbol': manual ? 'MANUAL.TEST' : 'ETF',
                      'name': manual
                          ? 'Manual instrument'
                          : 'Listed instrument',
                      'dataSource': manual ? 'MANUAL' : 'YAHOO',
                      'currency': 'EUR',
                    },
                  }),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await instrument(
          tester,
          change == 'BUY MANUAL' ? 'Manual instrument' : 'Listed instrument',
        );
        final initiallyEligible = ![
          'no account',
          'missing account',
          'BUY MANUAL',
        ].contains(change);
        expect(
          tester.widget<CheckboxListTile>(cash()).onChanged,
          initiallyEligible ? isNotNull : isNull,
        );
        expect(tester.widget<CheckboxListTile>(cash()).value, isFalse);
        if (initiallyEligible) {
          await tester.tap(cash());
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(cash()).value, isTrue);
        }
        if (change == 'account change') {
          await tester.tap(
            find.byKey(const ValueKey('activity-account-$account')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('No account').last);
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(cash()).onChanged, isNull);
          await tester.tap(find.byKey(const ValueKey('activity-account-null')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Broker · EUR').last);
          await tester.pumpAndSettle();
        }
        if (change == 'date change' ||
            change == 'future date' ||
            change == 'invalid date') {
          await tester.enterText(
            field('Date (YYYY-MM-DD)'),
            change == 'invalid date'
                ? invalidRolloverDate()
                : civil(
                    DateTime.now().add(
                      Duration(days: change == 'future date' ? 1 : -1),
                    ),
                  ),
          );
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(cash()).onChanged, isNull);
          expect(tester.widget<CheckboxListTile>(cash()).value, isFalse);
          await tester.enterText(
            field('Date (YYYY-MM-DD)'),
            civil(DateTime.now()),
          );
          await tester.pumpAndSettle();
        }
        if (change == 'instrument change') {
          // The existing selection button displays its symbol rather than its prompt.
          await tester.tap(find.byType(OutlinedButton).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Manual instrument'));
          await tester.pumpAndSettle();
          expect(tester.widget<CheckboxListTile>(cash()).onChanged, isNull);
        }
        if (change == 'type change') {
          await tester.tap(find.text('BUY').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('FEE').last);
          await tester.pumpAndSettle();
          await tester.enterText(field('Description'), 'Test fee');
          await tester.enterText(field('Amount'), '0.123456789');
        } else {
          await tester.enterText(field('Quantity'), '3.123456789');
          await tester.enterText(field('Unit price'), '0.000000123');
          await tester.enterText(field('Fee'), '0.123456789');
        }
        final selected = change == 'valid';
        expect(tester.widget<CheckboxListTile>(cash()).value, selected);
        await tester.ensureVisible(find.text('Review activity'));
        await tester.tap(find.text('Review activity'));
        await tester.pumpAndSettle();
        expect(find.text(selected ? 'Yes' : 'No'), findsOneWidget);
        expect(writes, isEmpty);
        await tester.ensureVisible(
          find.byKey(const ValueKey('activity-create-save')),
        );
        await tester.tap(find.byKey(const ValueKey('activity-create-save')));
        await tester.pumpAndSettle();
        expect(writes, hasLength(1));
        expect(writes.single['updateAccountBalance'], selected);
        expect(writes.single['fee'], 0.123456789);
        if (change != 'type change') {
          expect(writes.single['quantity'], 3.123456789);
          expect(writes.single['unitPrice'], 0.000000123);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
