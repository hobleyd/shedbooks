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

import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/auth/app_role.dart';
import 'package:shedbooks_client/auth/auth_state.dart';

/// Builds a fake (unsigned) JWT string carrying [payload] — AuthState never
/// verifies the signature client-side (the server does that), it only
/// decodes the payload for role/display purposes, so a real signature
/// isn't needed to exercise that logic.
String _fakeJwt(Map<String, dynamic> payload) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'none'})))
      .replaceAll('=', '');
  final body =
      base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '');
  return '$header.$body.sig';
}

void main() {
  group('AuthState.role', () {
    test('defaults to viewer when not authenticated', () {
      final authState = AuthState();
      expect(authState.role, equals(AppRole.viewer));
    });

    test('reads the roles claim', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({
          'roles': ['administrator']
        }),
        user: const AuthUser(),
      );
      expect(authState.role, equals(AppRole.administrator));
    });

    test('defaults to viewer when no roles claim is present', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({'sub': '1'}),
        user: const AuthUser(),
      );
      expect(authState.role, equals(AppRole.viewer));
    });

    test('defaults to viewer for a malformed token', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: 'not-a-jwt',
        user: const AuthUser(),
      );
      expect(authState.role, equals(AppRole.viewer));
    });
  });

  group('AuthState.userId', () {
    test('reads the oid claim', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({'oid': 'entra-object-id-123'}),
        user: const AuthUser(),
      );
      expect(authState.userId, equals('entra-object-id-123'));
    });

    test('is null when not authenticated', () {
      final authState = AuthState();
      expect(authState.userId, isNull);
    });

    test('is null when no oid claim is present', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({'sub': '1'}),
        user: const AuthUser(),
      );
      expect(authState.userId, isNull);
    });
  });

  group('AuthState session lifecycle', () {
    test('setSession populates isAuthenticated/user', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({
          'roles': ['viewer']
        }),
        user: const AuthUser(name: 'David Hobley', email: 'david@example.com'),
      );

      expect(authState.isAuthenticated, isTrue);
      expect(authState.user?.name, equals('David Hobley'));
      expect(authState.user?.email, equals('david@example.com'));
    });

    test('clearCredentials resets everything', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({
          'roles': ['administrator']
        }),
        user: const AuthUser(name: 'David Hobley'),
      );

      authState.clearCredentials();

      expect(authState.isAuthenticated, isFalse);
      expect(authState.accessToken, isNull);
      expect(authState.user, isNull);
      expect(authState.role, equals(AppRole.viewer));
    });

    test('canEdit/isAdmin/isContributor derive from role', () {
      final authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({
          'roles': ['contributor']
        }),
        user: const AuthUser(),
      );

      expect(authState.canEdit, isTrue);
      expect(authState.isContributor, isTrue);
      expect(authState.isAdmin, isFalse);
    });
  });

  group('AuthState.updateAccessToken', () {
    test('replaces the token without notifying when roles are unchanged', () {
      // Arrange
      final AuthState authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({'roles': ['contributor'], 'n': 1}),
        user: const AuthUser(),
      );
      int notifications = 0;
      authState.addListener(() => notifications++);
      final String renewed = _fakeJwt({'roles': ['contributor'], 'n': 2});

      // Act
      authState.updateAccessToken(renewed);

      // Assert
      expect(authState.accessToken, equals(renewed));
      expect(notifications, equals(0));
    });

    test('notifies listeners when the renewed token carries a new role', () {
      // Arrange
      final AuthState authState = AuthState();
      authState.setSession(
        accessToken: _fakeJwt({'roles': ['viewer']}),
        user: const AuthUser(),
      );
      int notifications = 0;
      authState.addListener(() => notifications++);

      // Act
      authState.updateAccessToken(_fakeJwt({'roles': ['administrator']}));

      // Assert
      expect(authState.isAdmin, isTrue);
      expect(notifications, equals(1));
    });

    test('is ignored when signed out', () {
      // Arrange
      final AuthState authState = AuthState();

      // Act
      authState.updateAccessToken(_fakeJwt({'roles': ['administrator']}));

      // Assert
      expect(authState.isAuthenticated, isFalse);
      expect(authState.accessToken, isNull);
    });
  });
}
