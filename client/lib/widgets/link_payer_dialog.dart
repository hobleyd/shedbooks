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

/// Asks which member a paying contact is. Pops with the member's id, or null
/// when cancelled.
class LinkPayerDialog extends StatefulWidget {
  /// Name of the contact that made the payments.
  final String contactName;

  /// The members to choose from, in display order.
  final List<({String id, String name})> members;

  const LinkPayerDialog({super.key, required this.contactName, required this.members});

  @override
  State<LinkPayerDialog> createState() => _LinkPayerDialogState();
}

class _LinkPayerDialogState extends State<LinkPayerDialog> {
  String _query = '';
  String? _memberId;

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<({String id, String name})> matches =
        widget.members.where((m) => m.name.toLowerCase().contains(q)).toList();
    return AlertDialog(
      title: Text('Which member is "${widget.contactName}"?'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The contact will be merged into the member\'s own contact and '
              'take the member\'s name. This cannot be undone. Don\'t use it '
              'for somebody who paid on a member\'s behalf.',
            ),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search members',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              // A choice scrolled or filtered out of sight must not be used.
              onChanged: (String v) => setState(() {
                _query = v;
                _memberId = null;
              }),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('No members match'))
                  : RadioGroup<String>(
                      groupValue: _memberId,
                      onChanged: (String? id) => setState(() => _memberId = id),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (_, int i) => RadioListTile<String>(
                            value: matches[i].id,
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(matches[i].name),
                          ),
                        ),
                      ),
                    ),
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
          onPressed: _memberId == null ? null : () => Navigator.of(context).pop(_memberId),
          child: const Text('Link'),
        ),
      ],
    );
  }
}
