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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/screens/general_ledger_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/navigation_guard.dart';
import 'package:shedbooks_client/services/permission_service.dart';
import 'package:shedbooks_client/services/reference_data_cache.dart';
import 'package:shedbooks_client/widgets/move_gl_account_dialog.dart';

Map<String, dynamic> _gl(String id, String label, String description, [String? parentId]) => {
      'id': id,
      'label': label,
      'description': description,
      'gstApplicable': true,
      'direction': 'moneyOut',
      'parentId': parentId,
    };

void main() {
  final List<Map<String, dynamic>> chart = [
    _gl('w', '6-0140', 'Workshop'),
    _gl('w45', '6-0140-45', 'Building Alterations', 'w'),
    _gl('b', '6-0600', 'Building'),
    _gl('b10', '6-0600-10', 'Repairs', 'b'),
  ];

  test('an account cannot go under itself or its sub-accounts', () {
    final List<GeneralLedgerEntry> all = chart.map(GeneralLedgerEntry.fromJson).toList();

    final List<GeneralLedgerEntry> options = MoveGlAccountDialog.parentOptions(all[0], all);

    expect(options.map((o) => o.id), ['b', 'b10']);
  });

  testWidgets('moves 6-0140-45 under 6-0600 as 6-0600-20', (tester) async {
    // Arrange
    final List<(String, Object?)> sent = [];
    final MockClient mock = MockClient((req) async {
      final String path = req.url.path;
      if (path == '/roles/effective') {
        return http.Response(
            jsonEncode({
              'pages': {
                'admin-general-ledger': {'canRead': true, 'canWrite': true},
              },
              'actions': <String, dynamic>{},
            }),
            200);
      }
      if (req.method != 'GET') {
        sent.add(('${req.method} $path', jsonDecode(req.body)));
        return http.Response('{}', 200);
      }
      return http.Response(jsonEncode(path == '/general-ledger' ? chart : []), 200);
    });
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ApiClient api = ApiClient(baseUrl: '', getToken: () => null, httpClient: mock);
    final PermissionService permissions = PermissionService(api);
    await permissions.refresh();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<PermissionService>.value(value: permissions),
        ChangeNotifierProvider<ReferenceDataCache>(create: (_) => ReferenceDataCache(api)),
        ChangeNotifierProvider<NavigationGuard>(create: (_) => NavigationGuard()),
      ],
      child: const MaterialApp(home: Scaffold(body: GeneralLedgerScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Money Out'));
    await tester.pumpAndSettle();

    expect(
        tester
            .widgetList<TextFormField>(find.byType(TextFormField))
            .map((f) => f.controller!.text)
            .where((t) => t.startsWith('6-')),
        ['6-0140', '6-0140-45', '6-0600', '6-0600-10'],
        reason: 'listed by label, not description');

    // Act
    await tester.tap(find.descendant(
      of: find
          .ancestor(of: find.widgetWithText(TextFormField, '6-0140-45'), matching: find.byType(Row))
          .first,
      matching: find.byTooltip('Move under another account'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6-0140  Workshop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('6-0600  Building').last);
    await tester.pumpAndSettle();
    expect(find.text('6-0600-20'), findsOneWidget, reason: 'suggested label');
    final Finder label = find.widgetWithText(TextField, 'New label');
    await tester.enterText(label, '6-0600-10');
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(find.text('Already used by Repairs'), findsOneWidget);
    await tester.enterText(label, '6-0600-20');
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty, reason: 'nothing is sent until Save');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // Assert
    expect(sent.single.$1, 'PUT /general-ledger/w45');
    expect(sent.single.$2, {
      'label': '6-0600-20',
      'description': 'Building Alterations',
      'gstApplicable': true,
      'direction': 'moneyOut',
      'parentId': 'b',
    });
  });
}
