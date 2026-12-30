// Copyright (C) 2026 David Hobley
//
// This file is part of Shedbooks.
//
// Shedbooks is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Shedbooks is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with Shedbooks. If not, see <https://www.gnu.org/licenses/>.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shedbooks_client/models/contact_gl_filter.dart';
import 'package:shedbooks_client/screens/bas_report_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/permission_service.dart';
import 'package:shedbooks_client/services/reference_data_cache.dart';

void main() {
  /// A date inside the quarter the BAS screen opens on (the previous one).
  String dateInPreviousQuarter() {
    final DateTime now = DateTime.now();
    final int currentQ = (now.month - 1) ~/ 3 + 1;
    final int q = currentQ == 1 ? 4 : currentQ - 1;
    final int y = currentQ == 1 ? now.year - 1 : now.year;
    final int month = (q - 1) * 3 + 2;
    return '$y-${month.toString().padLeft(2, '0')}-15';
  }

  Map<String, dynamic> txn(String id, String type, String gl, int gst,
          int total, String receipt, String date) =>
      {
        'id': id,
        'contactId': 'c1',
        'generalLedgerId': gl,
        'receiptNumber': receipt,
        'description': 'Desc $id',
        'transactionType': type,
        'amount': total - gst,
        'gstAmount': gst,
        'totalAmount': total,
        'transactionDate': date,
      };

  late MockClient mock;
  late ReferenceDataCache cache;

  /// Purchases the server returns as well as the usual transactions.
  List<Map<String, dynamic>> extra = [];

  /// Confirmations sent to the server.
  List<Object?> confirmations = [];

  /// What /transactions was opened with.
  Object? opened;

  setUp(() {
    extra = [];
    confirmations = [];
    opened = null;
  });

  /// Pumps the BAS screen with: a GST-applicable sale, a GST-free sale, a
  /// GST-applicable purchase and a sale outside the quarter.
  Future<void> pumpScreen(WidgetTester tester) async {
    final String d = dateInPreviousQuarter();
    mock = MockClient((http.Request req) async {
      switch (req.url.path) {
        case '/transactions/gst-confirmation':
          final Map<String, dynamic> body = jsonDecode(req.body) as Map<String, dynamic>;
          confirmations.add(body);
          for (final Map<String, dynamic> t in extra) {
            if ((body['transactionIds'] as List).contains(t['id'])) {
              t['gstConfirmed'] = body['confirmed'];
            }
          }
          return http.Response('', 204);
        case '/transactions':
          return http.Response(
              jsonEncode([
                txn('t1', 'credit', 'gst', 100, 1100, 'R-001', d),
                txn('t2', 'credit', 'free', 0, 500, 'R-002', d),
                txn('t3', 'debit', 'gst', 30, 330, 'P-001', d),
                txn('t4', 'credit', 'gst', 900, 9900, 'R-OLD', '2000-01-15'),
                ...extra,
              ]),
              200);
        case '/general-ledger':
          return http.Response(
              jsonEncode([
                {
                  'id': 'gst',
                  'label': 'Sales',
                  'description': '',
                  'gstApplicable': true,
                  'direction': 'moneyIn',
                },
                {
                  'id': 'free',
                  'label': 'Donations',
                  'description': '',
                  'gstApplicable': false,
                  'direction': 'moneyIn',
                },
              ]),
              200);
        case '/roles/effective':
          return http.Response(
              jsonEncode({
                'pages': {
                  'transactions': {'canRead': true, 'canWrite': true},
                },
                'actions': <String, dynamic>{},
              }),
              200);
        case '/contacts':
          return http.Response(
              jsonEncode([
                {
                  'id': 'c1',
                  'name': 'Acme Pty Ltd',
                  'contactType': 'company',
                  'gstRegistered': true,
                },
              ]),
              200);
      }
      return http.Response('not found', 404);
    });

    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await http.runWithClient(() async {
      final ApiClient api = ApiClient(baseUrl: '', getToken: () => null);
      cache = ReferenceDataCache(api);
      final PermissionService permissions = PermissionService(api);
      await tester.runAsync(permissions.refresh);
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<ReferenceDataCache>.value(value: cache),
          ChangeNotifierProvider<PermissionService>.value(value: permissions),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(routes: [
            GoRoute(
                path: '/', builder: (_, __) => const Scaffold(body: BasReportScreen())),
            GoRoute(
                path: '/transactions',
                builder: (_, GoRouterState state) {
                  opened = state.extra;
                  return const Scaffold();
                }),
          ]),
        ),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);
  }

  group('BasReportScreen drill-down', () {
    testWidgets('G1 lists every sale in the quarter at its total',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);

      // Act
      await tester.tap(find.text('Total sales'));
      await tester.pumpAndSettle();

      // Assert
      final Finder dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('R-001')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('R-002')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('P-001')),
          findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('R-OLD')),
          findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('\$16.00')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('Acme Pty Ltd')),
          findsNWidgets(2));
    });

    testWidgets('1A lists only GST-applicable sales at their GST',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);

      // Act
      await tester.tap(find.text('GST on sales'));
      await tester.pumpAndSettle();

      // Assert
      final Finder dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('R-001')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('R-002')),
          findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('\$1.00')),
          findsNWidgets(2)); // the line and the total
    });

    testWidgets('1B lists only GST-applicable purchases at their GST',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);

      // Act
      await tester.tap(find.text('GST on purchases'));
      await tester.pumpAndSettle();

      // Assert
      final Finder dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('P-001')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('R-001')),
          findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('\$0.30')),
          findsNWidgets(2));
    });
  });

  group('BasReportScreen purchases with no GST', () {
    testWidgets('says nothing when every purchase has GST', (WidgetTester tester) async {
      await pumpScreen(tester);

      expect(find.textContaining('no GST recorded'), findsNothing);
    });

    testWidgets('lists them and opens one in Transactions', (WidgetTester tester) async {
      // Arrange
      extra = [txn('t5', 'debit', 'gst', 0, 1100, 'P-002', dateInPreviousQuarter())];
      await pumpScreen(tester);

      // Act
      await http.runWithClient(() async {
        await tester.tap(find.text('1 purchase has no GST recorded'));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }, () => mock);

      // Assert
      expect(find.text('Supplier is GST registered (1)'), findsOneWidget);
      expect(find.text('\$11.00'), findsOneWidget);
      expect(find.text('P-001'), findsNothing);

      // Act
      await tester.tap(find.text('P-002'));
      await tester.pumpAndSettle();

      // Assert
      final ContactGlFilter filter = opened! as ContactGlFilter;
      expect(filter.contactIds, {'c1'});
      expect(filter.glIds, {'gst'});
      expect(filter.moneyOut, isTrue);
      expect(filter.year, int.parse(dateInPreviousQuarter().substring(0, 4)));
    });

    testWidgets('confirming them stops the warning, and it can be taken back',
        (WidgetTester tester) async {
      // Arrange
      final String d = dateInPreviousQuarter();
      extra = [
        txn('t5', 'debit', 'gst', 0, 1100, 'P-002', d),
        txn('t6', 'debit', 'gst', 0, 2200, 'P-003', d),
      ];
      await pumpScreen(tester);
      Future<void> settle() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }

      await http.runWithClient(() async {
        // Act
        await tester.tap(find.text('2 purchases have no GST recorded'));
        await settle();
        await tester.tap(find.byType(Checkbox).first);
        await settle();
        await tester.tap(find.byType(Checkbox).last);
        await settle();
        await tester.tap(find.text('Close'));
        await settle();

        // Assert
        expect(confirmations, [
          {
            'transactionIds': ['t5'],
            'confirmed': true,
          },
          {
            'transactionIds': ['t6'],
            'confirmed': true,
          },
        ]);
        expect(find.textContaining('no GST recorded'), findsNothing);

        // Act
        await tester.tap(find.text('2 purchases with no GST confirmed as correct'));
        await settle();
        await tester.tap(find.byType(Checkbox).first);
        await settle();
        await tester.tap(find.text('Close'));
        await settle();

        // Assert
        expect(find.text('1 purchase has no GST recorded'), findsOneWidget);
      }, () => mock);
    });

    testWidgets('Confirm all confirms a whole group at once', (WidgetTester tester) async {
      // Arrange
      final String d = dateInPreviousQuarter();
      extra = [
        txn('t5', 'debit', 'gst', 0, 1100, 'P-002', d),
        txn('t6', 'debit', 'gst', 0, 2200, 'P-003', d),
      ];
      await pumpScreen(tester);

      // Act
      await http.runWithClient(() async {
        for (final String label in ['2 purchases have no GST recorded', 'Confirm all 2']) {
          await tester.tap(find.text(label));
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pumpAndSettle();
        }
      }, () => mock);

      // Assert
      expect(confirmations.single, {
        'transactionIds': ['t5', 't6'],
        'confirmed': true,
      });
      expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value),
          everyElement(isTrue));
    });

    testWidgets('drops one corrected on another screen', (WidgetTester tester) async {
      // Arrange
      final String d = dateInPreviousQuarter();
      extra = [txn('t5', 'debit', 'gst', 0, 1100, 'P-002', d)];
      await pumpScreen(tester);

      // Act
      extra = [txn('t5', 'debit', 'gst', 100, 1100, 'P-002', d)];
      await http.runWithClient(
          () => tester.runAsync(cache.refreshTransactions), () => mock);
      await tester.pumpAndSettle();

      // Assert
      expect(find.textContaining('no GST recorded'), findsNothing);
      expect(find.text('\$1.30'), findsOneWidget);
    });
  });
}
