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

import 'package:flutter/material.dart';

import '../widgets/session_expired_dialog.dart';

/// Asks the user to sign in again when their session has expired, without
/// leaving the current page — so whatever form they have open, and what
/// they typed into it, survives.
///
/// [ApiClient] calls this when a request is still rejected (401) after a
/// silent token renewal. It shows [SessionExpiredDialog] over everything
/// else; if the user signs in, the new token is returned and the original
/// request is retried, so the form's save simply completes. Requests that
/// fail while the dialog is already showing share the same prompt rather
/// than stacking dialogs.
class ReauthPrompt {
  final BuildContext? Function() _context;
  final Future<String?> Function() _signIn;
  Future<String?>? _inFlight;

  /// [context] supplies a context under the app's root navigator (null
  /// before the app has rendered, in which case no prompt can be shown).
  /// [signIn] runs the interactive sign-in and returns the new access token,
  /// or null if it didn't complete; it is called from the dialog's button
  /// handler so the browser allows its popup.
  ReauthPrompt({
    required BuildContext? Function() context,
    required Future<String?> Function() signIn,
  })  : _context = context,
        _signIn = signIn;

  /// Shows the prompt (or joins the one already showing) and returns the
  /// new access token, or null if the user chose to sign out instead.
  Future<String?> call() {
    final Future<String?>? pending = _inFlight;
    if (pending != null) return pending;
    final Future<String?> prompt = _show();
    _inFlight = prompt;
    prompt.whenComplete(() => _inFlight = null).ignore();
    return prompt;
  }

  Future<String?> _show() async {
    final BuildContext? context = _context();
    if (context == null || !context.mounted) return null;
    return showDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => SessionExpiredDialog(signIn: _signIn),
    );
  }
}
