import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'cash_contract_test.dart' as contract;

GhostfolioProfile profile() => const GhostfolioProfile(
  id: 'owner',
  baseCurrency: 'EUR',
  isRestrictedView: false,
  permissions: ['createAccount', 'updateAccount', 'deleteAccount'],
  scopes: [
    'account:read',
    'account:create',
    'account:update',
    'account:delete',
    'portfolio:read:values',
  ],
);

class Reader extends contract.Reader {
  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([
    PortfolioAccount(id: contract.account, name: 'Source', currency: 'EUR'),
    PortfolioAccount(
      id: 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
      name: 'Destination',
      currency: 'USD',
    ),
  ]);

  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => PortfolioAccount(
    id: accountId,
    name: 'Managed',
    currency: 'EUR',
    cashManagement: const AccountCashPreferences(
      defaultUpdateCash: true,
      includeCashInPortfolio: true,
      openingDate: '1900-01-01',
    ),
  );
}

class Backend {
  final calls = <http.Request>[];
  int revision = 3;
  bool negative = false, uncertain = false;
  Completer<http.Response>? pending;
  Map<String, dynamic> data = contract.snapshotJson();
  late final service = CashService(
    reader: Reader(),
    client: CashClient(
      clientFactory: () => MockClient((request) async {
        calls.add(request);
        if (request.method == 'GET') {
          final id = request.url.path.split('/')[4];
          return reply({
            ...data,
            'accountId': id,
            'currency': id == contract.account ? 'EUR' : 'USD',
            'revision': revision,
          });
        }
        if (pending != null) return pending!.future;
        if (uncertain) {
          return http.Response(
            '{}',
            503,
            headers: {'content-type': 'application/json'},
          );
        }
        if (negative &&
            !(jsonDecode(request.body) as Map).containsKey(
              'confirmNegativeBalance',
            )) {
          return http.Response(
            jsonEncode({
              'code': 'CASH_CONFIRMATION_REQUIRED',
              'accountId': contract.account,
              'revision': revision,
              'negativeBalanceDate': '2026-01-02',
              'message': 'Negative Cash balance',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        revision++;
        return reply({...data, 'revision': revision});
      }),
    ),
  );
  Iterable<http.Request> get writes => calls.where((r) => r.method != 'GET');
}

http.Response reply(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json'},
);
Future<void> mount(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: widget));
  await tester.pumpAndSettle();
}

Widget editor(Backend b, {CashEvent? event, String? mode}) => CashEditorPage(
  snapshot: CashSnapshot({...b.data, 'revision': b.revision}),
  account: PortfolioAccount(
    id: contract.account,
    name: 'Test',
    currency: 'EUR',
    cashManagement: mode == 'PREFERENCES'
        ? null
        : const AccountCashPreferences(
            defaultUpdateCash: true,
            includeCashInPortfolio: true,
            openingDate: '1900-01-01',
          ),
  ),
  serverUrl: 'https://example.test',
  jwt: 'jwt',
  baseCurrency: 'EUR',
  lease: ActivitySessionLease(),
  service: b.service,
  isContextValid: () => true,
  event: event,
  mode: mode,
);
Future<void> tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> review(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('cash-amount')),
    '100.000000000000000000000000000001',
  );
  await tester.enterText(find.byKey(const ValueKey('cash-fee')), '1');
  await tap(tester, 'cash-editor-review');
}

void main() {
  testWidgets(
    'Cash review orders Back before Save, cancels with no mutation and preserves exact DTO',
    (tester) async {
      final b = Backend();
      await mount(tester, editor(b));
      await review(tester);
      final back = find.byKey(const ValueKey('cash-review-back')),
          save = find.byKey(const ValueKey('cash-review-save'));
      expect(
        tester.getBottomLeft(back).dy,
        lessThan(tester.getTopLeft(save).dy),
      );
      expect(b.writes, isEmpty);
      await tap(tester, 'cash-review-back');
      expect(find.byType(CashEditorPage), findsOneWidget);
      expect(b.writes, isEmpty);
      await tap(tester, 'cash-editor-review');
      await tap(tester, 'cash-review-save');
      expect(b.writes.length, 1);
      final payload = jsonDecode(b.writes.single.body) as Map;
      expect(
        (payload['event'] as Map)['amount'],
        '100.000000000000000000000000000001',
      );
      expect((payload['event'] as Map)['fee'], '1');
      expect(find.text('Cash operation completed.'), findsOneWidget);
    },
  );
  testWidgets(
    'Cash negative confirmation is explicit and bound to expected revision',
    (tester) async {
      final b = Backend()..negative = true;
      await mount(tester, editor(b));
      await review(tester);
      await tap(tester, 'cash-review-save');
      expect(b.writes.length, 1);
      expect(
        find.byKey(const ValueKey('cash-review-confirm-negative')),
        findsOneWidget,
      );
      await tap(tester, 'cash-review-confirm-negative');
      expect(b.writes.length, 2);
      final payload = jsonDecode(b.writes.last.body) as Map;
      expect(payload['expectedRevision'], 3);
      expect(payload['confirmNegativeBalance'], true);
    },
  );
  testWidgets('Cash uncertain write offers reconciliation without resubmit', (
    tester,
  ) async {
    final b = Backend()..uncertain = true;
    await mount(tester, editor(b));
    await review(tester);
    await tap(tester, 'cash-review-save');
    expect(b.writes.length, 1);
    expect(find.byKey(const ValueKey('cash-review-save')), findsNothing);
    expect(find.text('Return and refresh'), findsOneWidget);
  });
  testWidgets(
    'Cash pending mutation blocks navigation and duplicate requests',
    (tester) async {
      final b = Backend()..pending = Completer<http.Response>();
      await mount(tester, editor(b));
      await review(tester);
      await tester.tap(find.byKey(const ValueKey('cash-review-save')));
      await tester.pump();
      expect(b.writes.length, 1);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      expect(find.byType(CashReviewPage), findsOneWidget);
      expect(find.byKey(const ValueKey('cash-review-save')), findsNothing);
      b.pending!.complete(reply(contract.snapshotJson(revision: 4)));
      await tester.pumpAndSettle();
      expect(b.writes.length, 1);
    },
  );
  testWidgets(
    'Cash ledger keeps linked events read-only and shows authoritative balance',
    (tester) async {
      final b = Backend();
      b.data = contract.snapshotJson(
        events: [
          {
            'id': contract.eventId,
            'type': 'MOVEMENT',
            'amount': '-99',
            'date': '2026-01-02',
            'sequence': 1,
            'orderId': contract.eventId,
          },
        ],
      );
      await mount(
        tester,
        CashPage(
          serverUrl: 'https://example.test',
          jwt: 'jwt',
          accountId: contract.account,
          baseCurrency: 'EUR',
          lease: ActivitySessionLease(),
          profile: profile(),
          service: b.service,
          onChanged: () {},
          isContextValid: () => true,
        ),
      );
      expect(find.text('1,745.00 EUR'), findsOneWidget);
      expect(find.byTooltip('Edit Cash event'), findsNothing);
      expect(find.byTooltip('Delete Cash event'), findsNothing);
      expect(find.byTooltip('Add Cash operation'), findsOneWidget);
      expect(b.writes, isEmpty);
    },
  );
  testWidgets(
    'legacy activation uses preferences revision zero and preserves preview without writing',
    (tester) async {
      final b = Backend()..revision = 0;
      await mount(tester, editor(b, mode: 'PREFERENCES'));
      await tap(tester, 'cash-editor-review');
      expect(b.writes, isEmpty);
      expect(
        find.textContaining('Existing balance history is preserved'),
        findsOneWidget,
      );
      await tap(tester, 'cash-review-save');
      expect(b.writes.single.method, 'PUT');
      expect(
        b.writes.single.url.path,
        '/api/v1/account/${contract.account}/cash/preferences',
      );
      expect((jsonDecode(b.writes.single.body) as Map)['expectedRevision'], 0);
    },
  );
  testWidgets('missing Cash read authorization performs no requests', (
    tester,
  ) async {
    final b = Backend();
    await mount(
      tester,
      CashPage(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        accountId: contract.account,
        baseCurrency: 'EUR',
        lease: ActivitySessionLease(),
        profile: const GhostfolioProfile(id: 'readonly'),
        service: b.service,
        onChanged: () {},
        isContextValid: () => true,
      ),
    );
    expect(b.calls, isEmpty);
    expect(find.text('Cash read access denied.'), findsOneWidget);
  });
  testWidgets(
    'Back after confirmed Cash review propagates result instead of losing refresh',
    (tester) async {
      final b = Backend();
      bool? result;
      await mount(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context)
                    .push<bool>(MaterialPageRoute(builder: (_) => editor(b)));
              },
              child: const Text('Open Cash'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Cash'));
      await tester.pumpAndSettle();
      await review(tester);
      await tap(tester, 'cash-review-save');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(result, true);
      expect(find.text('Open Cash'), findsOneWidget);
      expect(b.writes.length, 1);
    },
  );
  testWidgets(
    'Cash pull refresh keeps a single indicator and makes no mutations',
    (tester) async {
      final b = Backend();
      await mount(
        tester,
        CashPage(
          serverUrl: 'https://example.test',
          jwt: 'jwt',
          accountId: contract.account,
          baseCurrency: 'EUR',
          lease: ActivitySessionLease(),
          profile: profile(),
          service: b.service,
          onChanged: () {},
          isContextValid: () => true,
        ),
      );
      final count = b.calls.length;
      await tester.drag(
        find.byKey(const ValueKey('cash-event-list')),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(b.calls.length, greaterThan(count));
      expect(b.writes, isEmpty);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );
  testWidgets('Cash editor and review fit narrow screen with larger text', (
    tester,
  ) async {
    final b = Backend();
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: editor(b),
      ),
    );
    await tester.pumpAndSettle();
    await review(tester);
    expect(tester.takeException(), isNull);
    expect(b.writes, isEmpty);
  });
  testWidgets(
    'Cash transfer UI selects destination and sends one atomic request',
    (tester) async {
      final b = Backend();
      await mount(tester, editor(b));
      await tester.tap(find.byKey(const ValueKey('cash-operation')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TRANSFER').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cash-destination')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Destination · USD').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('cash-amount')),
        '100.0',
      );
      await tap(tester, 'cash-editor-review');
      expect(find.text('Determined by the server'), findsOneWidget);
      expect(b.writes, isEmpty);
      await tap(tester, 'cash-review-save');
      expect(b.writes.length, 1);
      expect(b.writes.single.url.path, '/api/v1/account/transfer-balance');
      expect((jsonDecode(b.writes.single.body) as Map)['balance'], 100);
    },
  );
}
