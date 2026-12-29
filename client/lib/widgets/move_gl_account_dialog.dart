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

import '../models/general_ledger_entry.dart';

/// Where an account is being moved to: its new parent (null for top level)
/// and its new label.
typedef GlAccountMove = ({String? parentId, String label});

/// Chooses a new parent and label for a general ledger account. Pops a
/// [GlAccountMove], or null when cancelled.
class MoveGlAccountDialog extends StatefulWidget {
  /// The account being moved.
  final GeneralLedgerEntry account;

  /// Every account, including [account].
  final List<GeneralLedgerEntry> accounts;

  /// Creates the dialog.
  const MoveGlAccountDialog({super.key, required this.account, required this.accounts});

  /// The accounts [account] can go under: same direction, and neither itself
  /// nor anything beneath it.
  static List<GeneralLedgerEntry> parentOptions(
      GeneralLedgerEntry account, List<GeneralLedgerEntry> accounts) {
    final Set<String> own = glIdsWithDescendants({account.id}, accounts);
    return sortGlHierarchically(accounts
        .where((a) => a.direction == account.direction && !own.contains(a.id))
        .toList());
  }

  /// The next free `parent-NN` label under [parent], counting in tens.
  static String suggestLabel(GeneralLedgerEntry parent, List<GeneralLedgerEntry> accounts) {
    final RegExp child = RegExp('^${RegExp.escape(parent.label)}-(\\d+)\$');
    int highest = 0;
    for (final GeneralLedgerEntry a in accounts) {
      final int? n = int.tryParse(child.firstMatch(a.label)?.group(1) ?? '');
      if (n != null && n > highest) highest = n;
    }
    return '${parent.label}-${(highest ~/ 10 + 1) * 10}';
  }

  @override
  State<MoveGlAccountDialog> createState() => _MoveGlAccountDialogState();
}

class _MoveGlAccountDialogState extends State<MoveGlAccountDialog> {
  /// Dropdown value standing for "no parent".
  static const String _topLevel = '';

  late final List<GeneralLedgerEntry> _options =
      MoveGlAccountDialog.parentOptions(widget.account, widget.accounts);
  late final TextEditingController _label =
      TextEditingController(text: widget.account.label);
  late String _parentId = _options.any((o) => o.id == widget.account.parentId)
      ? widget.account.parentId!
      : _topLevel;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _pickParent(String id) {
    setState(() {
      _parentId = id;
      _error = null;
      _label.text = id == _topLevel || id == widget.account.parentId
          ? widget.account.label
          : MoveGlAccountDialog.suggestLabel(
              _options.firstWhere((o) => o.id == id), widget.accounts);
    });
  }

  void _submit() {
    final String label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'Enter a label');
      return;
    }
    final GeneralLedgerEntry? clash = widget.accounts
        .where((a) => a.id != widget.account.id && a.label.trim() == label)
        .firstOrNull;
    if (clash != null) {
      setState(() => _error = 'Already used by ${clash.description}');
      return;
    }
    Navigator.of(context)
        .pop((parentId: _parentId == _topLevel ? null : _parentId, label: label));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasChildren = widget.accounts.any((a) => a.parentId == widget.account.id);
    return AlertDialog(
      title: Text('Move ${widget.account.label} ${widget.account.description}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            InputDecorator(
              decoration: const InputDecoration(
                  labelText: 'Move under', border: OutlineInputBorder(), isDense: true),
              child: DropdownButton<String>(
                value: _parentId,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(value: _topLevel, child: Text('Top level (no parent)')),
                  for (final GeneralLedgerEntry o in _options)
                    DropdownMenuItem(
                      value: o.id,
                      child: Padding(
                        padding: EdgeInsets.only(left: glDepth(_options, o.id) * 16.0),
                        child: Text('${o.label}  ${o.description}',
                            overflow: TextOverflow.ellipsis),
                      ),
                    ),
                ],
                onChanged: (id) => id == null ? null : _pickParent(id),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _label,
              decoration: InputDecoration(
                  labelText: 'New label',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            Text(
              'Transactions and budgets stay with the account.'
              '${hasChildren ? ' Its sub-accounts move with it but keep their own labels.' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Move')),
      ],
    );
  }
}
