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

import '../models/contact_entry.dart';

/// The contact to suggest keeping when merging [contacts]: a member's, then
/// one with complete payment details, then the first.
ContactEntry suggestedSurvivor(List<ContactEntry> contacts) =>
    contacts.where((c) => c.isMember).firstOrNull ??
    contacts.where((c) => c.hasPaymentDetails).firstOrNull ??
    contacts.first;

/// Asks which of several contacts to keep when merging them. Pops with the
/// chosen contact's id, or null when cancelled.
class MergeContactsDialog extends StatefulWidget {
  /// The contacts being merged (at least two, at most one of them a member).
  final List<ContactEntry> contacts;

  const MergeContactsDialog({super.key, required this.contacts});

  @override
  State<MergeContactsDialog> createState() => _MergeContactsDialogState();
}

class _MergeContactsDialogState extends State<MergeContactsDialog> {
  late String _keepId = suggestedSurvivor(widget.contacts).id;

  ContactEntry get _kept => widget.contacts.firstWhere((c) => c.id == _keepId);

  /// What will happen to the payment details, or null when nobody has any
  /// that this user can see.
  String? get _paymentNote {
    final List<ContactEntry> others = widget.contacts
        .where((c) => c.id != _keepId && c.hasPaymentDetails)
        .toList();
    if (others.isEmpty) return null;
    if (!_kept.hasPaymentDetails) {
      return 'Bank details will be copied from "${others.first.name}".';
    }
    final bool differ = others.any((c) =>
        c.isBpay != _kept.isBpay ||
        c.bsb != _kept.bsb ||
        c.accountNumber != _kept.accountNumber ||
        c.bpayBillerCode != _kept.bpayBillerCode ||
        c.bpayReference != _kept.bpayReference);
    return differ
        ? 'These contacts have different bank details. Only those of the '
            'contact you keep will remain.'
        : null;
  }

  String _describe(ContactEntry c) => [
        if (c.isMember) 'Member',
        c.contactType == ContactType.company ? 'Company' : 'Person',
        if (c.hasPaymentDetails) c.isBpay ? 'Has BPAY details' : 'Has bank details',
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final bool hasMember = widget.contacts.any((c) => c.isMember);
    final String? note = _paymentNote;
    return AlertDialog(
      title: const Text('Merge contacts'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Which contact do you want to keep?'),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: _keepId,
                onChanged: (String? id) {
                  if (id != null) setState(() => _keepId = id);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final ContactEntry c in widget.contacts)
                      RadioListTile<String>(
                        value: c.id,
                        // A member is always a person.
                        enabled: !hasMember || c.contactType == ContactType.person,
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.name),
                        subtitle: Text(_describe(c)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (note != null) ...[
                Text(note, style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
              ],
              const Text(
                'Transactions and invoices of the other contacts will move to '
                'it, and the others will be deleted. This cannot be undone.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_keepId),
          child: const Text('Merge'),
        ),
      ],
    );
  }
}
