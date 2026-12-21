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
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Parses a JSON string into a plain JS object/array — the standard trick
/// for building nested config/request objects for a JS SDK from Dart
/// without hand-chaining property sets for every nested field.
@JS('JSON.parse')
external JSAny? _jsonParse(String json);

@JS('msal.PublicClientApplication')
extension type _MsalApp._(JSObject _) implements JSObject {
  external _MsalApp(JSAny config);
  external JSPromise<JSAny?> initialize();
  external JSPromise<JSAny?> handleRedirectPromise();
  external JSPromise<JSAny?> loginRedirect(JSAny request);
  external JSPromise<JSAny?> acquireTokenSilent(JSAny request);
  external JSPromise<JSAny?> acquireTokenPopup(JSAny request);
  external JSPromise<JSAny?> logoutRedirect(JSAny request);
  external JSArray<JSAny?> getAllAccounts();
  external void setActiveAccount(JSAny? account);
}

extension type _MsalAuthResult._(JSObject _) implements JSObject {
  external String? get accessToken;
  external JSObject? get account;
}

extension type _MsalAccount._(JSObject _) implements JSObject {
  external String? get username;
  external String? get name;
}

/// Result of an MSAL sign-in — just the fields [AuthState] needs, kept
/// independent of the underlying JS SDK's own types.
class MsalResult {
  final String accessToken;
  final String? accountName;
  final String? accountUsername;

  const MsalResult({
    required this.accessToken,
    this.accountName,
    this.accountUsername,
  });
}

/// Thin dart:js_interop wrapper around Microsoft's msal-browser SDK (loaded
/// via CDN in web/index.html): a redirect-based login, an [onLoad] that
/// both completes a pending redirect and silently restores an existing
/// session, [acquireTokenSilent] to keep the access token fresh,
/// [acquireTokenPopup] to sign in again without leaving the page, and a
/// redirect-based logout.
class MsalWeb {
  final String clientId;
  final String tenantId;
  final String redirectUri;
  late final _MsalApp _app;

  MsalWeb({
    required this.clientId,
    required this.tenantId,
    required this.redirectUri,
  });

  /// Requesting the app's own API scope (rather than only `openid`/`profile`)
  /// is what makes the returned access token's audience this app — not
  /// Microsoft Graph — and carries the caller's assigned App Role.
  String get _scope => '$clientId/access_as_user';

  Future<void> initialize() async {
    final config = _jsonParse(jsonEncode({
      'auth': {
        'clientId': clientId,
        'authority': 'https://login.microsoftonline.com/$tenantId',
        'redirectUri': redirectUri,
      },
      'cache': {'cacheLocation': 'localStorage'},
    }))!;
    _app = _MsalApp(config);
    await _app.initialize().toDart;
  }

  /// Completes a pending redirect response if present, otherwise attempts a
  /// silent token refresh for a previously-cached account. Returns null if
  /// neither applies — there is no session to restore, i.e. not signed in.
  Future<MsalResult?> onLoad() async {
    final redirectResult = await _app.handleRedirectPromise().toDart;
    if (redirectResult != null) {
      return _toResult(redirectResult as JSObject);
    }

    final accounts = _app.getAllAccounts().toDart;
    if (accounts.isEmpty) return null;

    _app.setActiveAccount(accounts.first);
    return acquireTokenSilent(forceRefresh: false);
  }

  /// Returns an access token for the signed-in account without user
  /// interaction. MSAL hands back its cached token while that is still
  /// valid and renews it (using its refresh token) when it is close to
  /// expiry; [forceRefresh] skips the cache — used after the server has
  /// rejected a token. Returns null when there is no account or the session
  /// can't be renewed silently (expired, revoked consent, etc.), i.e. the
  /// user must sign in again.
  Future<MsalResult?> acquireTokenSilent({required bool forceRefresh}) async {
    final accounts = _app.getAllAccounts().toDart;
    if (accounts.isEmpty) return null;

    final request = JSObject();
    request['scopes'] = [_scope.toJS].toJS;
    request['account'] = accounts.first;
    request['forceRefresh'] = forceRefresh.toJS;

    try {
      final silentResult = await _app.acquireTokenSilent(request).toDart;
      if (silentResult == null) return null;
      return _toResult(silentResult as JSObject);
    } catch (_) {
      return null;
    }
  }

  /// Signs the user in again in a popup window, leaving this page — and any
  /// half-filled form on it — untouched. Used when the session can no
  /// longer be renewed silently. The popup lands on the app's redirect URI,
  /// where web/index.html relays the response back here (MSAL 5's redirect
  /// bridge) instead of starting the app.
  ///
  /// Must be called straight from a click handler, before any `await`:
  /// browsers only allow a popup opened in direct response to a user
  /// gesture, and MSAL opens the window synchronously inside this call.
  /// Returns null if the window was blocked or closed, or sign-in failed.
  Future<MsalResult?> acquireTokenPopup() async {
    final request = JSObject();
    request['scopes'] = [_scope.toJS].toJS;
    final accounts = _app.getAllAccounts().toDart;
    if (accounts.isNotEmpty) request['account'] = accounts.first;

    try {
      final result = await _app.acquireTokenPopup(request).toDart;
      if (result == null) return null;
      final raw = result as JSObject;
      final JSObject? account = (raw as _MsalAuthResult).account;
      if (account != null) _app.setActiveAccount(account);
      return _toResult(raw);
    } catch (e) {
      // ignore: avoid_print
      print('MSAL popup sign-in failed: $e');
      return null;
    }
  }

  Future<void> loginRedirect() async {
    final request = _jsonParse(jsonEncode({
      'scopes': [_scope],
    }))!;
    await _app.loginRedirect(request).toDart;
  }

  Future<void> logoutRedirect(String returnToUrl) async {
    final request = _jsonParse(jsonEncode({
      'postLogoutRedirectUri': returnToUrl,
    }))!;
    await _app.logoutRedirect(request).toDart;
  }

  MsalResult _toResult(JSObject raw) {
    final result = raw as _MsalAuthResult;
    final token = result.accessToken;
    if (token == null || token.isEmpty) {
      throw StateError('MSAL result had no access token');
    }
    final account = result.account as _MsalAccount?;
    return MsalResult(
      accessToken: token,
      accountName: account?.name,
      accountUsername: account?.username,
    );
  }
}
