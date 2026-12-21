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

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shedbooks_client/services/api_client.dart';

/// Server double that accepts only [validToken] and records every
/// Authorization header it sees.
class _Server {
  String validToken;
  final List<String?> seenTokens = [];
  final List<String> seenBodies = [];

  _Server(this.validToken);

  MockClient get client => MockClient((http.Request request) async {
        final String? auth = request.headers['Authorization'];
        seenTokens.add(auth?.replaceFirst('Bearer ', ''));
        seenBodies.add(request.body);
        if (auth != 'Bearer $validToken') {
          return http.Response('{"error":"Unauthorized"}', 401);
        }
        return http.Response('{}', 201);
      });
}

void main() {
  group('ApiClient token handling', () {
    test('sends the token from refreshToken rather than the stale one', () async {
      // Arrange
      final _Server server = _Server('fresh');
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'stale',
        refreshToken: ({required bool forceRefresh}) async => 'fresh',
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.post('/capex-requests', '{"a":1}');

      // Assert
      expect(res.statusCode, equals(201));
      expect(server.seenTokens, equals(['fresh']));
      expect(server.seenBodies, equals(['{"a":1}']));
    });

    test('retries a 401 once with a forced refresh and keeps the session',
        () async {
      // Arrange
      final _Server server = _Server('forced');
      final List<bool> refreshCalls = [];
      int unauthorized = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'cached',
        refreshToken: ({required bool forceRefresh}) async {
          refreshCalls.add(forceRefresh);
          return forceRefresh ? 'forced' : 'cached';
        },
        onUnauthorized: () => unauthorized++,
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.post('/capex-requests', '{"a":1}');

      // Assert
      expect(res.statusCode, equals(201));
      expect(refreshCalls, equals([false, true]));
      expect(server.seenTokens, equals(['cached', 'forced']));
      expect(server.seenBodies, equals(['{"a":1}', '{"a":1}']));
      expect(unauthorized, equals(0));
    });

    test('signs out when the token cannot be renewed', () async {
      // Arrange
      final _Server server = _Server('never');
      int unauthorized = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'expired',
        refreshToken: ({required bool forceRefresh}) async => null,
        onUnauthorized: () => unauthorized++,
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.get('/capex-requests');

      // Assert
      expect(res.statusCode, equals(401));
      expect(server.seenTokens, equals(['expired']));
      expect(unauthorized, equals(1));
    });

    test('falls back to the held token when refreshToken throws', () async {
      // Arrange
      final _Server server = _Server('held');
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'held',
        refreshToken: ({required bool forceRefresh}) async =>
            throw StateError('MSAL unavailable'),
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.delete('/capex-requests/1');

      // Assert
      expect(res.statusCode, equals(201));
      expect(server.seenTokens, equals(['held']));
    });

    test('postBytes keeps its content type and extra headers', () async {
      // Arrange
      final List<http.Request> seen = [];
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 't',
        httpClient: MockClient((http.Request r) async {
          seen.add(r);
          return http.Response('{}', 200);
        }),
      );

      // Act
      await api.postBytes('/upload', [1, 2, 3], headers: {'X-File-Name': 'a.pdf'});

      // Assert
      expect(seen.single.headers['Content-Type'], equals('application/octet-stream'));
      expect(seen.single.headers['X-File-Name'], equals('a.pdf'));
      expect(seen.single.headers['Authorization'], equals('Bearer t'));
      expect(seen.single.bodyBytes, equals([1, 2, 3]));
    });
  });
  group('ApiClient interactive sign-in', () {
    test('asks the user to sign in again and retries the original request',
        () async {
      // Arrange
      final _Server server = _Server('signed-in');
      int prompts = 0;
      int unauthorized = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'expired',
        refreshToken: ({required bool forceRefresh}) async => null,
        reauthenticate: () async {
          prompts++;
          return 'signed-in';
        },
        onUnauthorized: () => unauthorized++,
        httpClient: server.client,
      );

      // Act
      final http.Response res =
          await api.post('/capex-requests', '{"title":"Lathe"}');

      // Assert
      expect(res.statusCode, equals(201));
      expect(prompts, equals(1));
      expect(server.seenTokens, equals(['expired', 'signed-in']));
      expect(server.seenBodies.last, equals('{"title":"Lathe"}'));
      expect(unauthorized, equals(0));
    });

    test('does not prompt when silent renewal fixes the 401', () async {
      // Arrange
      final _Server server = _Server('forced');
      int prompts = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'cached',
        refreshToken: ({required bool forceRefresh}) async =>
            forceRefresh ? 'forced' : 'cached',
        reauthenticate: () async {
          prompts++;
          return 'unused';
        },
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.get('/capex-requests');

      // Assert
      expect(res.statusCode, equals(201));
      expect(prompts, equals(0));
    });

    test('signs out when the user declines to sign in again', () async {
      // Arrange
      final _Server server = _Server('never');
      int unauthorized = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'expired',
        reauthenticate: () async => null,
        onUnauthorized: () => unauthorized++,
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.put('/capex-requests/1', '{}');

      // Assert
      expect(res.statusCode, equals(401));
      expect(server.seenTokens, equals(['expired']));
      expect(unauthorized, equals(1));
    });

    test('signs out when the request is still rejected after signing in',
        () async {
      // Arrange
      final _Server server = _Server('never');
      int unauthorized = 0;
      final ApiClient api = ApiClient(
        baseUrl: '',
        getToken: () => 'expired',
        reauthenticate: () async => 'new-but-rejected',
        onUnauthorized: () => unauthorized++,
        httpClient: server.client,
      );

      // Act
      final http.Response res = await api.get('/capex-requests');

      // Assert
      expect(res.statusCode, equals(401));
      expect(server.seenTokens, equals(['expired', 'new-but-rejected']));
      expect(unauthorized, equals(1));
    });
  });
}
