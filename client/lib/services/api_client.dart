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

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Fetches a valid access token, renewing it if needed. [forceRefresh]
/// skips any cached token and asks the identity provider for a new one.
/// Returns null when no token can be had without the user signing in again.
typedef TokenRefresher = Future<String?> Function({required bool forceRefresh});

/// HTTP client that attaches the access token to every request.
///
/// Access tokens expire (about an hour for Entra), but a page can stay open
/// far longer — e.g. a form filled in slowly. So before each request the
/// token is fetched through [TokenRefresher] (which renews it silently when
/// it is close to expiry), and a 401 is retried once with a forced refresh.
/// If that still fails, [reauthenticate] asks the user to sign in again
/// without leaving the page and the request is retried with the new token,
/// so an open form isn't lost. Only when the user declines (or that retry
/// is also rejected) is the user signed out.
class ApiClient {
  final String _baseUrl;
  final String? Function() _getToken;
  final TokenRefresher? _refreshToken;
  final Future<String?> Function()? _reauthenticate;
  final VoidCallback? _onUnauthorized;
  final http.Client? _httpClient;

  /// Creates a client for [baseUrl].
  ///
  /// [getToken] returns the current token; [refreshToken], when given, is
  /// used to renew it before each request and after a 401.
  /// [reauthenticate], when given, interactively signs the user in again
  /// after a 401 that silent renewal couldn't fix, returning the new token
  /// (null if the user declined). [httpClient] overrides the HTTP transport
  /// (for tests).
  const ApiClient({
    required String baseUrl,
    required String? Function() getToken,
    TokenRefresher? refreshToken,
    Future<String?> Function()? reauthenticate,
    VoidCallback? onUnauthorized,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl,
        _getToken = getToken,
        _refreshToken = refreshToken,
        _reauthenticate = reauthenticate,
        _onUnauthorized = onUnauthorized,
        _httpClient = httpClient;

  /// Sends a GET request to [path].
  Future<http.Response> get(String path) =>
      _send('GET', path, const {'Content-Type': 'application/json'});

  /// Sends a POST request to [path] with [body].
  Future<http.Response> post(String path, String body) =>
      _send('POST', path, const {'Content-Type': 'application/json'},
          body: body);

  /// Sends a PUT request to [path] with [body].
  Future<http.Response> put(String path, String body) =>
      _send('PUT', path, const {'Content-Type': 'application/json'},
          body: body);

  /// Sends a DELETE request to [path], with an optional JSON [body].
  Future<http.Response> delete(String path, {String? body}) =>
      _send('DELETE', path, const {'Content-Type': 'application/json'},
          body: body);

  /// Sends a POST request to [path] with raw [bytes] as the body.
  Future<http.Response> postBytes(String path, List<int> bytes,
          {Map<String, String>? headers}) =>
      _send('POST', path,
          {'Content-Type': 'application/octet-stream', ...?headers},
          bytes: bytes);

  Future<http.Response> _send(
    String method,
    String path,
    Map<String, String> headers, {
    String? body,
    List<int>? bytes,
  }) async {
    String? token = await _currentToken(forceRefresh: false);
    http.Response response =
        await _sendOnce(method, path, headers, token, body, bytes);

    if (response.statusCode == 401 && _refreshToken != null) {
      final String? fresh = await _currentToken(forceRefresh: true);
      if (fresh != null && fresh != token) {
        token = fresh;
        response = await _sendOnce(method, path, headers, token, body, bytes);
      }
    }

    final Future<String?> Function()? reauthenticate = _reauthenticate;
    if (response.statusCode == 401 && reauthenticate != null) {
      final String? signedIn = await reauthenticate();
      if (signedIn != null) {
        response =
            await _sendOnce(method, path, headers, signedIn, body, bytes);
      }
    }

    if (response.statusCode == 401) {
      _onUnauthorized?.call();
    }
    return response;
  }

  Future<String?> _currentToken({required bool forceRefresh}) async {
    final TokenRefresher? refresh = _refreshToken;
    if (refresh != null) {
      try {
        final String? token = await refresh(forceRefresh: forceRefresh);
        if (token != null) return token;
      } catch (_) {
        // Fall back to the token already held; a 401 will follow if it has
        // expired, which signs the user out as before.
      }
    }
    return _getToken();
  }

  Future<http.Response> _sendOnce(
    String method,
    String path,
    Map<String, String> headers,
    String? token,
    String? body,
    List<int>? bytes,
  ) async {
    final http.Request request =
        http.Request(method, Uri.parse('$_baseUrl$path'));
    request.headers.addAll(headers);
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) request.body = body;
    if (bytes != null) request.bodyBytes = bytes;

    final http.Client? injected = _httpClient;
    final http.Client client = injected ?? http.Client();
    try {
      return await http.Response.fromStream(await client.send(request));
    } finally {
      if (injected == null) client.close();
    }
  }
}
