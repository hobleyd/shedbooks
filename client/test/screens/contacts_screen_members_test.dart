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
import 'package:shedbooks_client/screens/contacts_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/navigation_guard.dart';
import 'package:shedbooks_client/services/permission_service.dart';
import 'package:shedbooks_client/services/reference_data_cache.dart';

void main() {
  /// Requests the screen sent, as `METHOD path` and decoded JSON body.
  late List<(String, Object?)> sent;
  late MockClient mock;

  Map<String, dynamic> contact(String id, String name,
          {String? memberId, String? bsb, String? address}) =>
      {
        'id': id,
        'name': name,
        'contactType': 'person',
        'gstRegistered': false,
        'bsb': bsb,
        'accountNumber': bsb == null ? null : '12345678',
        'memberId': memberId,
        'address': address,
      };

  Future<void> pumpScreen(WidgetTester tester) async {
    sent = [];
    mock = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (req.method != 'GET') {
        sent.add(('${req.method} $path', req.body.isEmpty ? null : jsonDecode(req.body)));
        return http.Response(jsonEncode({'id': 'x'}), 200);
      }
      if (path == '/roles/effective') {
        return http.Response(
            jsonEncode({
              'pages': {
                'admin-contacts': {'canRead': true, 'canWrite': true},
              },
              'actions': <String, dynamic>{},
            }),
            200);
      }
      if (path == '/contacts') {
        return http.Response(
            jsonEncode([
              contact('c1', 'Ada Lovelace', memberId: 'm1'),
              contact('c2', 'Bob Moss', address: '1 High St'),
              contact('c3', 'Bobby Moss', bsb: '062000'),
            ]),
            200);
      }
      return http.Response('[]', 200);
    });
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await http.runWithClient(() async {
      final ApiClient api = ApiClient(baseUrl: '', getToken: () => null);
      final PermissionService permissions = PermissionService(api);
      await tester.runAsync(permissions.refresh);
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<PermissionService>.value(value: permissions),
          ChangeNotifierProvider<NavigationGuard>(create: (_) => NavigationGuard()),
          ChangeNotifierProvider<ReferenceDataCache>(create: (_) => ReferenceDataCache(api)),
        ],
        child: const MaterialApp(home: Scaffold(body: ContactsScreen())),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);
  }

  Finder nameField(String name) => find.widgetWithText(TextFormField, name);

  bool isReadOnly(WidgetTester tester, String name) => tester
      .widget<EditableText>(
          find.descendant(of: nameField(name), matching: find.byType(EditableText)))
      .readOnly;

  group('ContactsScreen members', () {
    testWidgets("a member's name is read-only and they can't be deleted",
        (WidgetTester tester) async {
      // Arrange / Act
      await pumpScreen(tester);

      // Assert
      expect(find.text('Member'), findsOneWidget);
      expect(isReadOnly(tester, 'Ada Lovelace'), isTrue);
      expect(isReadOnly(tester, 'Bob Moss'), isFalse);
      expect(find.byTooltip('Cannot delete: contact is a member'), findsOneWidget);
    });

    testWidgets('the filter shows members or everybody else', (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);

      // Act / Assert
      await tester.tap(find.text('Members'));
      await tester.pumpAndSettle();
      expect(nameField('Ada Lovelace'), findsOneWidget);
      expect(nameField('Bob Moss'), findsNothing);
      await tester.tap(find.text('Others'));
      await tester.pumpAndSettle();
      expect(nameField('Ada Lovelace'), findsNothing);
      expect(nameField('Bob Moss'), findsOneWidget);
    });

    testWidgets('merging keeps the contact with bank details by default',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);
      await tester.tap(find.text('Others'));
      await tester.pumpAndSettle();

      // Act — each row's first checkbox selects it (then BPAY and GST).
      await tester.tap(find.byType(Checkbox).at(0));
      await tester.tap(find.byType(Checkbox).at(3));
      await tester.pumpAndSettle();
      await http.runWithClient(() async {
        await tester.tap(find.text('Merge 2'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }, () => mock);

      // Assert
      expect(sent.single.$1, 'POST /contacts/merge');
      expect(sent.single.$2, {
        'keepId': 'c3',
        'mergeIds': ['c2'],
      });
    });

    testWidgets('saving a contact keeps its invoice address', (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);

      // Act
      await tester.enterText(nameField('Bob Moss'), 'Robert Moss');
      await tester.pumpAndSettle();
      await http.runWithClient(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }, () => mock);

      // Assert
      expect(sent.single.$1, 'PUT /contacts/c2');
      expect((sent.single.$2 as Map<String, dynamic>)['address'], '1 High St');
    });
  });
}
