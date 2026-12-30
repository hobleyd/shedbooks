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

/// Asks for a member's new O365 address and explains what the change means
/// for them. Pops with the part before the @, or null when cancelled.
class RenameMailboxDialog extends StatefulWidget {
  /// The member's saved name, which the account will be given.
  final String name;

  /// The account's address now.
  final String currentUpn;

  /// The address that follows from [name], filled in to start with.
  final String? suggestedUpn;

  const RenameMailboxDialog({
    super.key,
    required this.name,
    required this.currentUpn,
    this.suggestedUpn,
  });

  @override
  State<RenameMailboxDialog> createState() => _RenameMailboxDialogState();
}

class _RenameMailboxDialogState extends State<RenameMailboxDialog> {
  static final RegExp _valid = RegExp(r'^[a-z0-9]+([._-][a-z0-9]+)*$', caseSensitive: false);

  late final TextEditingController _address = TextEditingController(
      text: (widget.suggestedUpn ?? widget.currentUpn).split('@').first);

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String local = _address.text.trim();
    final bool valid = _valid.hasMatch(local) && local.length <= 64;
    return AlertDialog(
      title: const Text('Rename O365 mailbox'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Name: ${widget.name}'),
              const SizedBox(height: 4),
              SelectableText('Current address: ${widget.currentUpn}'),
              const SizedBox(height: 16),
              TextField(
                controller: _address,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'New address',
                  suffixText: '@${widget.currentUpn.split('@').last}',
                  errorText: valid
                      ? null
                      : 'Use letters and digits, separated by single dots, hyphens or underscores',
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'They will sign in with the new address. Their password and mail stay the '
                'same, and mail to the old address still arrives.\n\n'
                'Let them know first: they may have to sign in again on their devices and set '
                'up Microsoft Authenticator again, and links they have shared from OneDrive '
                'will stop working.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: valid ? () => Navigator.of(context).pop(local) : null,
          child: const Text('Rename'),
        ),
      ],
    );
  }
}
