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
import 'package:flutter/services.dart';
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
  String? copied;

  Future<void> pumpScreen(WidgetTester tester, {int paymentsStatus = 200}) async {
    copied = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final int year = DateTime.now().year;
    Map<String, dynamic> member(String id, String status, String? email) => {
          'id': id,
          'firstName': 'First',
          'lastName': id,
          'membershipStatus': status,
          'email': email,
          'etag': 'e',
        };
    final MockClient mock = MockClient((http.Request req) async => switch (req.url.path) {
          '/roles/effective' => http.Response(
              jsonEncode({
                'pages': {
                  'members': {'canRead': true, 'canWrite': true},
                },
                'actions': {'members-sync-o365': true},
              }),
              200),
          '/members' => http.Response(
              jsonEncode([
                member('Lapsed', '${year - 1}', 'lapsed@example.org'),
                member('Never', '', 'never@example.org'),
                member('Paid', '${year - 1}', 'paid@example.org'),
                member('Life', 'FLM', 'life@example.org'),
                member('Offline', '', null),
              ]),
              200),
          '/members/membership-payments' => http.Response(
              jsonEncode({
                'paidThroughByMemberId': {'Paid': year},
                'payerContactIdsByMemberId': <String, List<String>>{},
                'unmatchedPayers': <Object>[],
              }),
              paymentsStatus),
          _ => http.Response('[]', 200),
        });
    // The narrowest width the roster has to fit.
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
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => mock);
  }

  testWidgets('copies only unpaid members and says who has no address',
      (WidgetTester tester) async {
    // Arrange
    await pumpScreen(tester);

    // Act
    await tester.tap(find.text('Unpaid emails'));
    await tester.pumpAndSettle();

    // Assert
    expect(copied!.split('; '), unorderedEquals(['lapsed@example.org', 'never@example.org']));
    expect(find.textContaining('Copied 2 email addresses.'), findsOneWidget);
    expect(find.textContaining('First Offline'), findsOneWidget);
  });

  testWidgets('is disabled when the payments could not be loaded', (WidgetTester tester) async {
    // Arrange
    await pumpScreen(tester, paymentsStatus: 500);

    // Act
    await tester.tap(find.text('Unpaid emails'));
    await tester.pumpAndSettle();

    // Assert
    expect(copied, isNull);
  });
}
