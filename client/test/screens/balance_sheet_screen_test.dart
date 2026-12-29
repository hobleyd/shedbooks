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
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shedbooks_client/models/balance_sheet.dart';
import 'package:shedbooks_client/screens/balance_sheet_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/permission_service.dart';
import 'package:shedbooks_client/widgets/balance_sheet_pdf_report.dart';

Map<String, dynamic> _line(String key, String section, String label, int cents) =>
    {'key': key, 'section': section, 'label': label, 'amountCents': cents};

Map<String, dynamic> _sheet(String date, List<Map<String, dynamic>> lines,
        {List<String> warnings = const [],
        List<Map<String, dynamic>> items = const [],
        bool banks = true}) =>
    {
      'date': date,
      'lines': lines,
      'items': items,
      'warnings': warnings,
      'suggestedGstCents': -4200,
      'registerEquipmentCents': 500000,
      'hasBankBalances': banks,
    };

void main() {
  final int year = DateTime.now().year - 1;
  final Map<String, dynamic> current = _sheet('$year-12-31', [
    _line('bank:1', 'currentAssets', 'Everyday', 100000),
    _line('equipment', 'nonCurrentAssets', 'Equipment', 500000),
    _line('item:unpaidBills:power', 'currentLiabilities', 'Power', 25000),
  ], warnings: [
    'Check this.'
  ]);
  final Map<String, dynamic> prior = _sheet('${year - 1}-12-31', [
    _line('bank:1', 'currentAssets', 'Everyday', 80000),
    _line('bank:2', 'currentAssets', 'Old savings', 5000),
  ]);

  BalanceSheetComparison compare(Map<String, dynamic> a, Map<String, dynamic> b) =>
      BalanceSheetComparison(BalanceSheet.fromJson(a), BalanceSheet.fromJson(b));

  group('BalanceSheetComparison', () {
    test('lines up both years and keeps lines that only existed earlier', () {
      final BalanceSheetComparison c = compare(current, prior);

      expect(c.rows(BalanceSheetSection.currentAssets), [
        (label: 'Everyday', current: 100000, prior: 80000),
        (label: 'Old savings', current: null, prior: 5000),
      ]);
      expect(c.current.netAssets, 575000);
      expect(c.prior!.netAssets, 85000);
    });

    test('drops a prior year holding nothing but present-day equipment', () {
      final BalanceSheetComparison c = compare(
          current,
          _sheet('${year - 1}-12-31',
              [_line('equipment', 'nonCurrentAssets', 'Equipment', 500000)],
              banks: false));

      expect(c.prior, isNull);
      expect(c.notes.last, contains('no comparison'));
    });

    test('adds up items that share a description', () {
      final BalanceSheetComparison c = compare(
          _sheet('$year-12-31', [
            _line('k', 'currentLiabilities', 'Power', 1),
            _line('k', 'currentLiabilities', 'Power', 2),
          ]),
          prior);

      expect(c.rows(BalanceSheetSection.currentLiabilities).single.current, 3);
    });
  });

  test('PDF builds with and without a comparison', () async {
    for (final Map<String, dynamic> p in [
      prior,
      _sheet('${year - 1}-12-31', const [], banks: false),
    ]) {
      final List<int> bytes = await BalanceSheetPdfReport.build(
              comparison: compare(current, p), entity: null, generated: '01/01/2027')
          .save();
      expect(bytes.length, greaterThan(1000));
      final String? out = Platform.environment['BALANCE_SHEET_PDF_OUT'];
      if (out != null && p == prior) File(out).writeAsBytesSync(bytes);
    }
  });

  group('BalanceSheetScreen', () {
    late List<(String, Object?)> sent;
    late MockClient mock;

    Future<void> pump(WidgetTester tester, {bool canWrite = true}) async {
      sent = [];
      mock = MockClient((req) async {
        final String path = req.url.path;
        if (path == '/roles/effective') {
          return http.Response(
              jsonEncode({
                'pages': {
                  'reports-balance-sheet': {'canRead': true, 'canWrite': canWrite},
                },
                'actions': <String, dynamic>{},
              }),
              200);
        }
        sent.add(('${req.method} $path', req.body.isEmpty ? null : jsonDecode(req.body)));
        return http.Response(
            jsonEncode(path.contains('${year - 1}-') ? prior : current), 200);
      });
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ApiClient api = ApiClient(baseUrl: '', getToken: () => null, httpClient: mock);
      final PermissionService permissions = PermissionService(api);
      await permissions.refresh();
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<PermissionService>.value(value: permissions),
        ],
        child: const MaterialApp(home: Scaffold(body: BalanceSheetScreen())),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on last 31 December beside the year before', (tester) async {
      await pump(tester);

      expect(sent.map((r) => r.$1),
          ['GET /balance-sheet/$year-12-31', 'GET /balance-sheet/${year - 1}-12-31']);
      expect(find.text('\$5,750.00'), findsNWidgets(2), reason: 'net assets = funds');
      expect(find.text('\$4,900.00'), findsOneWidget, reason: 'change during the year');
      expect(find.text('• Check this.'), findsOneWidget);
    });

    testWidgets('February uses its real last day', (tester) async {
      await pump(tester);

      await tester.tap(find.text('31 December'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('February').last);
      await tester.pumpAndSettle();

      final int last = DateTime(year, 3, 0).day;
      expect(sent.map((r) => r.$1), contains('GET /balance-sheet/$year-02-$last'));
    });

    testWidgets('typed figures are saved as the complete set', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Enter figures'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Use \$42.00'));
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('item-description-0')), 'Power');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter an amount'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('item-amount-0')), '1,250.50');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final (String, Object?) put = sent.singleWhere((r) => r.$1.startsWith('PUT'));
      expect(put.$1, 'PUT /balance-sheet/$year-12-31');
      expect(put.$2, {
        'items': [
          {'category': 'gstRefundable', 'description': 'GST refundable', 'amountCents': 4200},
          {'category': 'unpaidBills', 'description': 'Power', 'amountCents': 125050},
        ],
      });
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('readers cannot enter figures', (tester) async {
      await pump(tester, canWrite: false);

      expect(find.text('Enter figures'), findsNothing);
      expect(find.text('PDF'), findsOneWidget);
    });
  });
}
