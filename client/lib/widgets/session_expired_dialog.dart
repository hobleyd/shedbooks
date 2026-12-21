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

/// Shown when the user's session has expired mid-task. Offers to sign in
/// again (in a popup, so the page underneath is kept) or to sign out.
///
/// Pops with the new access token on a successful sign-in, or null when the
/// user chooses to sign out. It can't be dismissed any other way, so a
/// stray click or Escape doesn't silently throw away the pending save.
class SessionExpiredDialog extends StatefulWidget {
  /// Runs the interactive sign-in; returns the new token, or null if it
  /// didn't complete (popup blocked or closed, sign-in failed).
  final Future<String?> Function() signIn;

  /// Creates the dialog.
  const SessionExpiredDialog({super.key, required this.signIn});

  @override
  State<SessionExpiredDialog> createState() => _SessionExpiredDialogState();
}

class _SessionExpiredDialogState extends State<SessionExpiredDialog> {
  bool _busy = false;
  bool _failed = false;

  void _signIn() {
    // Start sign-in synchronously inside the click: browsers block popups
    // that aren't opened in direct response to a user gesture.
    final Future<String?> attempt = widget.signIn();
    setState(() {
      _busy = true;
      _failed = false;
    });
    attempt.then((String? token) {
      if (!mounted) return;
      if (token != null) {
        Navigator.of(context).pop(token);
      } else {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Your session has expired'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sign in again to carry on. Anything you were working on '
                'stays open, and what you were saving will be sent once '
                'you are signed in.',
              ),
              if (_failed) ...[
                const SizedBox(height: 12),
                Text(
                  "Sign-in didn't complete. If no sign-in window opened, "
                  'allow pop-ups for this site and try again.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Sign out'),
          ),
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Sign in again'),
          ),
        ],
      ),
    );
  }
}
