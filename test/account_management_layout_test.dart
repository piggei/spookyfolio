import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/accounts_page.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_management_ui_test.dart' as ui;
import 'account_test_support.dart';

Future<void> openReview(WidgetTester tester, String operation) async {
  if (operation == 'create') {
    await ui.tapKey(tester, 'account-create');
    await tester.enterText(
      find.byKey(const ValueKey('account-editor-name')),
      'Draft account',
    );
  } else {
    await ui.openDetail(tester);
    await ui.tapKey(
      tester,
      operation == 'delete' ? 'account-detail-delete' : 'account-detail-edit',
    );
    if (operation == 'update') {
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Draft rename',
      );
    }
  }
  if (operation != 'delete') await ui.tapKey(tester, 'account-editor-review');
}

void main() {
  for (final small in [false, true]) {
    testWidgets(
      'add icon shares Accounts title row and opens editor small=$small',
      (tester) async {
        final reader = AccountReader();
        final writer = AccountWriter(reader);
        tester.view.physicalSize = Size(small ? 320 : 700, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationDelegates,

            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(small ? 1.5 : 1)),
              child: child!,
            ),
            home: ui.accounts(reader, writer, ActivitySessionLease()),
          ),
        );
        await tester.pumpAndSettle();
        final add = find.byKey(const ValueKey('account-create'));
        final title = find.text('Accounts (1)');
        final row = find.ancestor(of: title, matching: find.byType(Row)).first;
        expect(find.descendant(of: row, matching: add), findsOneWidget);
        final button = tester.widget<IconButton>(add);
        expect(button.tooltip, 'Add account');
        expect((button.icon as Icon).icon, Icons.add);
        expect(
          button.iconSize,
          const IconButton(onPressed: null, icon: Icon(Icons.add)).iconSize,
        );
        expect(button.style, isNull);
        expect(find.widgetWithText(FilledButton, 'New account'), findsNothing);
        expect(tester.getRect(add).width, greaterThanOrEqualTo(48));
        expect(
          tester.getCenter(add).dy,
          closeTo(tester.getCenter(title).dy, 1),
        );
        expect(
          tester.getTopLeft(add).dx,
          greaterThanOrEqualTo(tester.getTopRight(title).dx),
        );
        expect(tester.takeException(), isNull);
        await ui.tapKey(tester, 'account-create');
        expect(find.byType(AccountEditorPage), findsOneWidget);
        expect(writer.writes, 0);
      },
    );
  }
  for (final denied in ['permission', 'scope', 'restricted', 'session']) {
    testWidgets('add icon honors $denied protection', (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      final lease = ActivitySessionLease();
      if (denied == 'session') lease.invalidate();
      await ui.mount(
        tester,
        AccountsPage(
          serverUrl: server,
          jwt: 'jwt',
          baseCurrency: 'EUR',
          client: reader,
          accountService: management(reader, writer),
          sessionLease: lease,
          profile: GhostfolioProfile(
            id: 'owner',
            permissions: denied == 'permission'
                ? const []
                : const ['createAccount'],
            scopes: denied == 'scope' ? const [] : const ['account:create'],
            isRestrictedView: denied == 'restricted',
          ),
        ),
      );
      expect(find.byKey(const ValueKey('account-create')), findsNothing);
      expect(writer.writes, 0);
    });
  }
  for (final operation in ['create', 'update', 'delete']) {
    testWidgets(
      '$operation review Back is vertically before action and cancels without mutation',
      (tester) async {
        final reader = AccountReader();
        final writer = AccountWriter(reader);
        await ui.mount(
          tester,
          ui.accounts(reader, writer, ActivitySessionLease()),
        );
        await openReview(tester, operation);
        final back = find.byKey(const ValueKey('account-review-back'));
        final action = find.byKey(const ValueKey('account-write-confirm'));
        await tester.ensureVisible(back);
        await tester.pumpAndSettle();
        expect(tester.widget<OutlinedButton>(back).child, isA<Text>());
        expect(
          find.text(
            operation == 'delete' ? 'Back to account' : 'Back to editor',
          ),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(
            FilledButton,
            operation == 'delete' ? 'Delete account' : 'Save account',
          ),
          findsOneWidget,
        );
        expect(
          tester.getBottomLeft(back).dy,
          lessThan(tester.getTopLeft(action).dy),
        );
        expect(
          tester.getSize(back).width,
          closeTo(tester.getSize(action).width, 0.1),
        );
        final list = tester.widget<ListView>(find.byType(ListView));
        final children =
            (list.childrenDelegate as SliverChildListDelegate).children;
        expect(
          children.indexOf(tester.widget(back)),
          lessThan(children.indexOf(tester.widget(action))),
        );
        expect(
          tester.getTopLeft(action).dy - tester.getBottomLeft(back).dy,
          closeTo(8, .1),
        );
        final status = find.byKey(const ValueKey('account-write-status'));

        if (operation == 'delete') {
          expect(status, findsOneWidget);
          expect(
            tester.getBottomLeft(status).dy,
            lessThan(tester.getTopLeft(back).dy),
          );
        } else {
          expect(status, findsNothing);
          expect(
            tester.getBottomLeft(find.byType(Card).first).dy,
            lessThan(tester.getTopLeft(back).dy),
          );
        }
        expect(
          tester
              .widget<Scaffold>(find.byType(Scaffold).last)
              .bottomNavigationBar,
          isNull,
        );
        expect(writer.writes, 0);
        await ui.tapKey(tester, 'account-review-back');
        expect(find.byType(AccountReviewPage), findsNothing);
        expect(writer.writes, 0);
        expect(reader.data['name'], 'Brokerage');
        if (operation == 'delete') {
          expect(find.byType(AccountDetailPage), findsOneWidget);
        } else {
          expect(find.byType(AccountEditorPage), findsOneWidget);
          expect(
            tester
                .widget<TextFormField>(
                  find.byKey(const ValueKey('account-editor-name')),
                )
                .controller!
                .text,
            operation == 'create' ? 'Draft account' : 'Draft rename',
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '$operation pending request keeps Back and duplicate confirmation blocked',
      (tester) async {
        final reader = AccountReader();
        final writer = AccountWriter(reader)
          ..pending = Completer<Map<String, dynamic>>();
        await ui.mount(
          tester,
          ui.accounts(reader, writer, ActivitySessionLease()),
        );
        await openReview(tester, operation);
        final confirm = find.byKey(const ValueKey('account-write-confirm'));
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pump();
        expect(writer.writes, 1);
        expect(find.byKey(const ValueKey('account-review-back')), findsNothing);
        expect(confirm, findsNothing);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        await tester.pageBack();
        await tester.pump();
        expect(find.byType(AccountReviewPage), findsOneWidget);
        expect(writer.writes, 1);
        writer.pending!.complete({
          'id': operation == 'create' ? newAccountId : accountId,
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('account-write-done')),
          findsOneWidget,
        );
        expect(writer.writes, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
