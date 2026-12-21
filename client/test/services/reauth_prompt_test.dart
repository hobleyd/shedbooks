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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/services/reauth_prompt.dart';

/// Hosts a page with a text field standing in for a half-filled form, and
/// exposes the root navigator's context the way main.dart does.
Future<GlobalKey<NavigatorState>> _pumpHost(WidgetTester tester) async {
  final GlobalKey<NavigatorState> key = GlobalKey<NavigatorState>();
  await tester.pumpWidget(MaterialApp(
    navigatorKey: key,
    home: const Scaffold(body: TextField(key: Key('form-field'))),
  ));
  await tester.enterText(find.byKey(const Key('form-field')), 'Bandsaw blade');
  return key;
}

void main() {
  group('ReauthPrompt', () {
    testWidgets('returns the new token after signing in and keeps the page',
        (WidgetTester tester) async {
      // Arrange
      final GlobalKey<NavigatorState> key = await _pumpHost(tester);
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => key.currentContext,
        signIn: () async => 'new-token',
      );

      // Act
      final Future<String?> result = prompt();
      await tester.pumpAndSettle();
      expect(find.text('Your session has expired'), findsOneWidget);
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, equals('new-token'));
      expect(find.text('Your session has expired'), findsNothing);
      expect(find.text('Bandsaw blade'), findsOneWidget);
    });

    testWidgets('shares one dialog between concurrent requests',
        (WidgetTester tester) async {
      // Arrange
      final GlobalKey<NavigatorState> key = await _pumpHost(tester);
      int signIns = 0;
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => key.currentContext,
        signIn: () async {
          signIns++;
          return 'new-token';
        },
      );

      // Act
      final Future<String?> first = prompt();
      final Future<String?> second = prompt();
      await tester.pumpAndSettle();
      expect(find.text('Your session has expired'), findsOneWidget);
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();

      // Assert
      expect(await first, equals('new-token'));
      expect(await second, equals('new-token'));
      expect(signIns, equals(1));
    });

    testWidgets('stays open with a hint when sign-in does not complete',
        (WidgetTester tester) async {
      // Arrange
      final GlobalKey<NavigatorState> key = await _pumpHost(tester);
      final List<String?> outcomes = [null, 'second-try'];
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => key.currentContext,
        signIn: () async => outcomes.removeAt(0),
      );

      // Act
      final Future<String?> result = prompt();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Your session has expired'), findsOneWidget);
      expect(find.textContaining('allow pop-ups'), findsOneWidget);

      // Act — retry succeeds
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, equals('second-try'));
    });

    testWidgets('returns null when the user chooses to sign out',
        (WidgetTester tester) async {
      // Arrange
      final GlobalKey<NavigatorState> key = await _pumpHost(tester);
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => key.currentContext,
        signIn: () async => 'unused',
      );

      // Act
      final Future<String?> result = prompt();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      // Assert
      expect(await result, isNull);
    });

    testWidgets('cannot be dismissed by tapping outside it',
        (WidgetTester tester) async {
      // Arrange
      final GlobalKey<NavigatorState> key = await _pumpHost(tester);
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => key.currentContext,
        signIn: () async => 'unused',
      );

      // Act
      unawaited(prompt());
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      // Assert
      expect(find.text('Your session has expired'), findsOneWidget);
    });

    test('returns null when there is no app to show the prompt in', () async {
      // Arrange
      final ReauthPrompt prompt = ReauthPrompt(
        context: () => null,
        signIn: () async => 'unused',
      );

      // Act
      final String? result = await prompt();

      // Assert
      expect(result, isNull);
    });
  });
}
