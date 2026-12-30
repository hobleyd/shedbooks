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
  // The icon buttons are only their compact size with a mouse.
  final TargetPlatformVariant desktop = TargetPlatformVariant.only(TargetPlatform.windows);

  late String lastName;
  late String upn;
  late List<Object?> renames;
  late http.Response Function() onRename;

  final MockClient mock = MockClient((http.Request req) async {
    switch ((req.method, req.url.path)) {
      case (_, '/roles/effective'):
        return http.Response(
            jsonEncode({
              'pages': {
                'members': {'canRead': true, 'canWrite': true},
              },
              'actions': {'members-create-mailbox': true},
            }),
            200);
      case ('PUT', '/members/m1'):
        lastName = (jsonDecode(req.body) as Map<String, dynamic>)['lastName'] as String;
        return http.Response('{}', 200);
      case ('POST', '/members/m1/rename-mailbox'):
        renames.add(jsonDecode(req.body));
        return onRename();
      case (_, '/members'):
        return http.Response(
            jsonEncode([
              {
                'id': 'm1',
                'firstName': 'Jane',
                'lastName': lastName,
                'membershipStatus': 'FLM',
                'email': 'jane.smith@club.com',
                'o365MailboxUpn': upn,
                'suggestedO365Upn': 'jane.${lastName.toLowerCase()}@club.com',
                'etag': 'e',
              },
            ]),
            200);
      case (_, '/members/membership-payments'):
        return http.Response(
            jsonEncode({
              'paidThroughByMemberId': <String, int>{},
              'payerContactIdsByMemberId': <String, List<String>>{},
              'unmatchedPayers': <Object>[],
            }),
            200);
      default:
        return http.Response('[]', 200);
    }
  });

  setUp(() {
    lastName = 'Smith';
    upn = 'jane.smith@club.com';
    renames = [];
    onRename = () {
      upn = 'jane.jones@club.com';
      return http.Response(jsonEncode({'upn': upn}), 200);
    };
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> onScreen(WidgetTester tester, Future<void> Function() body) async {
    tester.view.physicalSize = const Size(1100, 900);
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
      await settle(tester);
      await body();
    }, () => mock);
  }

  testWidgets('saving a new name offers to rename the mailbox to match',
      (WidgetTester tester) async {
    await onScreen(tester, () async {
      // Act
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Smith').first, 'Jones');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
      expect(find.text('Their O365 address is still jane.smith@club.com.'), findsOneWidget);
      await tester.tap(find.widgetWithText(SnackBarAction, 'Rename'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'jane.jones'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
      await settle(tester);

      // Assert
      expect(renames, [
        {'localPart': 'jane.jones'},
      ]);
      expect(find.textContaining('The O365 address is now jane.jones@club.com.'), findsOneWidget);
      expect(find.textContaining('Email field still has the old one'), findsOneWidget);
    });
  }, variant: desktop);

  testWidgets('the mail icon opens it, and a refusal is explained', (WidgetTester tester) async {
    // Arrange
    onRename = () => http.Response(jsonEncode({'error': 'Already used by J Jones'}), 409);
    await onScreen(tester, () async {
      // Act
      await tester.tap(find.byIcon(Icons.mail));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'jane.smith'), 'not valid');
      await tester.pumpAndSettle();
      final Finder rename = find.widgetWithText(FilledButton, 'Rename');
      expect(tester.widget<FilledButton>(rename).onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, 'not valid'), 'jane.jones2');
      await tester.pumpAndSettle();
      await tester.tap(rename);
      await settle(tester);

      // Assert
      expect(renames, [
        {'localPart': 'jane.jones2'},
      ]);
      expect(find.text('Already used by J Jones'), findsOneWidget);
    });
  }, variant: desktop);
}
