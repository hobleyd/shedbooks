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

/// Confirms unlocking a month for one bank account and asks why.
///
/// The reason is required (the Unlock button stays disabled until one is
/// typed) and is sent to the server, which records it in the audit log.
class UnlockMonthDialog extends StatefulWidget {
  /// Longest reason accepted; matches the server's limit.
  static const int maxReasonLength = 500;

  /// The month being unlocked, already formatted for display.
  final String monthLabel;

  /// The bank account the month is being unlocked for.
  final String accountName;

  /// Creates the dialog for [monthLabel] and [accountName].
  const UnlockMonthDialog({
    super.key,
    required this.monthLabel,
    required this.accountName,
  });

  /// Shows the dialog and returns the trimmed reason, or null if cancelled.
  static Future<String?> show(
    BuildContext context, {
    required String monthLabel,
    required String accountName,
  }) =>
      showDialog<String>(
        context: context,
        builder: (_) => UnlockMonthDialog(
          monthLabel: monthLabel,
          accountName: accountName,
        ),
      );

  @override
  State<UnlockMonthDialog> createState() => _UnlockMonthDialogState();
}

class _UnlockMonthDialogState extends State<UnlockMonthDialog> {
  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  String get _reason => _reasonCtrl.text.trim();

  void _submit() {
    if (_reason.isEmpty) return;
    Navigator.of(context).pop(_reason);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unlock month?'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Unlocking ${widget.monthLabel} for ${widget.accountName} will '
              'allow transactions in that period to be edited again.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reasonCtrl,
              autofocus: true,
              maxLength: UnlockMonthDialog.maxReasonLength,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Reason for unlocking',
                helperText: 'Recorded in the audit log',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _reason.isEmpty ? null : _submit,
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}
