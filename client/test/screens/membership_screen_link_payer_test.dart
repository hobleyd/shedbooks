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
import 'package:shedbooks_client/auth/auth_state.dart';
import 'package:shedbooks_client/screens/membership_screen.dart';
import 'package:shedbooks_client/services/api_client.dart';
import 'package:shedbooks_client/services/navigation_guard.dart';
import 'package:shedbooks_client/services/permission_service.dart';

void main() {
  late List<(String, Object?)> sent;
  late MockClient mock;

  Future<void> pumpScreen(WidgetTester tester, {required bool canWriteContacts}) async {
    sent = [];
    mock = MockClient((http.Request req) async {
      final String path = req.url.path;
      if (req.method != 'GET') {
        sent.add(('${req.method} $path', jsonDecode(req.body)));
        return http.Response(jsonEncode({'id': 'c1'}), 200);
      }
      return switch (path) {
        '/roles/effective' => http.Response(
            jsonEncode({
              'pages': {
                'members': {'canRead': true, 'canWrite': true},
                'admin-contacts': {'canRead': true, 'canWrite': canWriteContacts},
              },
              'actions': <String, dynamic>{},
            }),
            200),
        '/members' => http.Response(
            jsonEncode([
              {'id': 'm1', 'firstName': 'Ada', 'lastName': 'Lovelace', 'etag': 'e'},
              {'id': 'm2', 'firstName': 'Bob', 'lastName': 'Moss', 'etag': 'e'},
            ]),
            200),
        '/members/membership-payments' => http.Response(
            jsonEncode({
              'paidThroughByMemberId': <String, int>{},
              'payerContactIdsByMemberId': <String, List<String>>{},
              'unmatchedPayers': [
                {
                  'contactId': 'c9',
                  'contactName': 'A Lovelace',
                  'paymentCount': 1,
                  'totalCents': 6000,
                  'lastPaymentDate': '2026-02-01',
                },
              ],
            }),
            200),
        _ => http.Response('[]', 200),
      };
    });
    tester.view.physicalSize = const Size(1800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await http.runWithClient(() async {
      final ApiClient api = ApiClient(baseUrl: '', getToken: () => null);
      final PermissionService permissions = PermissionService(api);
      await tester.runAsync(permissions.refresh);
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthState>(create: (_) => AuthState()),
          ChangeNotifierProvider<PermissionService>.value(value: permissions),
          ChangeNotifierProvider<NavigationGuard>(create: (_) => NavigationGuard()),
        ],
        child: const MaterialApp(home: MembershipScreen()),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);
    await tester.tap(find.textContaining('match no member'));
    await tester.pumpAndSettle();
  }

  testWidgets('a payer can be linked to the member they are', (WidgetTester tester) async {
    // Arrange
    await pumpScreen(tester, canWriteContacts: true);

    // Act
    await http.runWithClient(() async {
      await tester.tap(find.text('Link to member'));
      await tester.pumpAndSettle();
    }, () => mock);
    final Finder link = find.widgetWithText(FilledButton, 'Link');
    expect(tester.widget<FilledButton>(link).onPressed, isNull);
    await tester.enterText(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'ada');
    await tester.pumpAndSettle();
    expect(find.text('Bob Moss'), findsNothing);
    await tester.tap(find.text('Ada Lovelace'));
    await tester.pumpAndSettle();
    await http.runWithClient(() async {
      await tester.tap(link);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);

    // Assert
    expect(sent.single.$1, 'PUT /contacts/c9/member');
    expect(sent.single.$2, {'memberId': 'm1'});
  });

  testWidgets('linking needs write access to Contacts', (WidgetTester tester) async {
    // Arrange / Act
    await pumpScreen(tester, canWriteContacts: false);

    // Assert
    expect(find.textContaining('A Lovelace'), findsOneWidget);
    expect(find.text('Link to member'), findsNothing);
  });
}
