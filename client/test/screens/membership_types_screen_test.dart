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
import 'package:shedbooks_client/screens/membership_types_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/navigation_guard.dart';
import 'package:shedbooks_client/services/permission_service.dart';

void main() {
  /// Requests the screen sent, as `METHOD path` → decoded JSON body.
  late List<(String, Object?)> sent;
  late MockClient mock;

  Future<void> pumpScreen(WidgetTester tester) async {
    sent = [];
    mock = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (req.method != 'GET') {
        sent.add(('${req.method} $path', req.body.isEmpty ? null : jsonDecode(req.body)));
      }
      if (path == '/roles/effective') {
        return http.Response(
            jsonEncode({
              'pages': {
                'admin-membership-types': {'canRead': true, 'canWrite': true},
              },
              'actions': <String, dynamic>{},
            }),
            200);
      }
      if (path == '/membership-types' && req.method == 'GET') {
        return http.Response(
            jsonEncode([
              {'id': 't-act', 'name': 'Active Life', 'memberCount': 4},
              {'id': 't-ass', 'name': 'Associate', 'memberCount': 0},
            ]),
            200);
      }
      if (req.method == 'DELETE') return http.Response('', 204);
      if (req.method == 'POST') return http.Response(jsonEncode({'id': 'new'}), 201);
      return http.Response(jsonEncode({'id': 'x'}), 200);
    });

    tester.view.physicalSize = const Size(1200, 900);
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
        ],
        child: const MaterialApp(home: Scaffold(body: MembershipTypesScreen())),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);
  }

  group('MembershipTypesScreen', () {
    testWidgets('lists types with member counts; a type in use cannot be deleted',
        (WidgetTester tester) async {
      // Arrange / Act
      await pumpScreen(tester);

      // Assert
      expect(find.widgetWithText(TextFormField, 'Active Life'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      final List<IconButton> deletes = tester
          .widgetList<IconButton>(find.widgetWithIcon(IconButton, Icons.delete_outline))
          .toList();
      expect(deletes.map((b) => b.onPressed != null), [false, true]);
    });

    testWidgets('renaming, adding and deleting are sent together on Save',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);
      await http.runWithClient(() async {
        // Act
        await tester.enterText(
            find.widgetWithText(TextFormField, 'Active Life'), 'Life (Active)');
        await tester.tap(find.widgetWithIcon(IconButton, Icons.delete_outline).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add type'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).last, '  Honorary ');
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }, () => mock);

      // Assert
      expect(sent.map((r) => r.$1), [
        'DELETE /membership-types/t-ass',
        'PUT /membership-types/t-act',
        'POST /membership-types',
      ]);
      expect(sent[1].$2, {'name': 'Life (Active)'});
      expect(sent[2].$2, {'name': 'Honorary'}, reason: 'names are trimmed');
    });

    testWidgets('a duplicate name is refused before anything is sent',
        (WidgetTester tester) async {
      // Arrange
      await pumpScreen(tester);
      await http.runWithClient(() async {
        // Act
        await tester.tap(find.text('Add type'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).last, 'associate');
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      }, () => mock);

      // Assert
      expect(sent, isEmpty);
      expect(find.text('"associate" is listed more than once'), findsOneWidget);
    });
  });
}
