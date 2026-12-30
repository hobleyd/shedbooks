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

import '../models/transaction_entry.dart';
import '../utils/formatters.dart';
import '../utils/missing_gst.dart';

/// Lists purchases with no GST on accounts that normally carry it, so they
/// can be checked before a BAS is lodged. Ticking one confirms it is right.
class MissingGstDialog extends StatefulWidget {
  /// The purchases to check, from [findMissingGst].
  final Map<MissingGstReason, List<TransactionEntry>> groups;

  final String periodLabel;

  /// The GST rate used to work out how much may be missing.
  final double gstRate;

  final String Function(TransactionEntry) contactName;
  final String Function(TransactionEntry) accountName;

  /// Opens a purchase; null when the user can't open Transactions.
  final void Function(TransactionEntry)? onOpen;

  /// Saves whether the purchases rightly have no GST. Returns null, or what
  /// went wrong. Null when the user can't change transactions.
  final Future<String?> Function(List<TransactionEntry>, bool confirmed)? onConfirm;

  const MissingGstDialog({
    super.key,
    required this.groups,
    required this.periodLabel,
    required this.gstRate,
    required this.contactName,
    required this.accountName,
    this.onOpen,
    this.onConfirm,
  });

  @override
  State<MissingGstDialog> createState() => _MissingGstDialogState();
}

class _MissingGstDialogState extends State<MissingGstDialog> {
  // Rows stay where they were when the dialog opened, so a slip of the mouse
  // can be undone on the spot.
  late final Set<String> _confirmedIds = {
    for (final TransactionEntry t in widget.groups[MissingGstReason.confirmed] ?? const []) t.id,
  };
  bool _saving = false;
  String? _error;

  Future<void> _confirm(List<TransactionEntry> transactions, bool confirmed) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final String? error = await widget.onConfirm!(transactions, confirmed);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
      if (error != null) return;
      final Iterable<String> ids = transactions.map((t) => t.id);
      confirmed ? _confirmedIds.addAll(ids) : _confirmedIds.removeAll(ids.toList());
    });
  }

  static (String, String) _heading(MissingGstReason reason) => switch (reason) {
        MissingGstReason.registered => (
            'Supplier is GST registered',
            'GST was probably left out. Check the invoice and correct the payment, or '
                'tick it if the invoice really has no GST.',
          ),
        MissingGstReason.person => (
            'Paid to a person',
            'If it was a reimbursement, edit it, tick Reimbursement and check the '
                'GST against the receipt. Otherwise \$0.00 is right, so tick it.',
          ),
        MissingGstReason.confirmed => (
            'Confirmed as correct',
            'These are no longer queried. Untick one to check it again.',
          ),
      };

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Size screen = MediaQuery.sizeOf(context);

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Purchases with no GST'),
          Text(widget.periodLabel, style: text.bodySmall?.copyWith(color: Colors.black54)),
        ],
      ),
      content: SizedBox(
        width: screen.width * 0.8 > 1100 ? 1100 : screen.width * 0.8,
        height: screen.height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'These are coded to accounts that normally include GST. "GST if '
              'included" is what the total would contain if all of it had GST. '
              'It is a guide, not an amount to claim. Tick a purchase to confirm '
              'that no GST is right, and it won\'t be queried again unless its '
              'contact, account or amount changes.',
              style: text.bodySmall,
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 8),
            _line(
              date: 'Date',
              receipt: 'Receipt',
              contact: 'Contact',
              account: 'GL account',
              total: 'Total',
              gst: 'GST if included',
              correct: Text('Correct', style: text.labelLarge),
              style: text.labelLarge,
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: [
                  for (final MapEntry<MissingGstReason, List<TransactionEntry>> g
                      in widget.groups.entries) ...[
                    _groupHeading(context, g.key, g.value),
                    for (final TransactionEntry t in g.value) ...[
                      _row(t),
                      const Divider(height: 1),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _groupHeading(
      BuildContext context, MissingGstReason reason, List<TransactionEntry> transactions) {
    final TextTheme text = Theme.of(context).textTheme;
    final (String title, String advice) = _heading(reason);
    final List<TransactionEntry> open =
        transactions.where((t) => !_confirmedIds.contains(t.id)).toList();
    final int gst = open.fold(0, (s, t) => s + gstWithin(t.totalAmount, widget.gstRate));
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withAlpha(80),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(4, 8, 30 + _correctWidth, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$title (${transactions.length})', style: text.titleSmall),
                Text(advice, style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 16),
          if (widget.onConfirm != null &&
              reason != MissingGstReason.confirmed &&
              open.length > 1) ...[
            TextButton(
              onPressed: _saving ? null : () => _confirm(open, true),
              child: Text('Confirm all ${open.length}'),
            ),
            const SizedBox(width: 16),
          ],
          if (open.isNotEmpty) Text(Formatters.formatCents(gst), style: text.titleSmall),
        ],
      ),
    );
  }

  Widget _row(TransactionEntry t) {
    final bool confirmed = _confirmedIds.contains(t.id);
    final Widget line = _line(
      date: _formatDate(t.transactionDate),
      receipt: t.receiptNumber,
      contact: widget.contactName(t),
      account: widget.accountName(t),
      total: Formatters.formatCents(t.totalAmount),
      gst: Formatters.formatCents(gstWithin(t.totalAmount, widget.gstRate)),
      correct: Tooltip(
        message: confirmed ? 'Check this again' : 'No GST is right',
        child: Checkbox(
          value: confirmed,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: widget.onConfirm == null || _saving
              ? null
              : (bool? v) => _confirm([t], v ?? false),
        ),
      ),
      showArrow: widget.onOpen != null,
    );
    if (widget.onOpen == null) return line;
    return InkWell(onTap: () => widget.onOpen!(t), child: line);
  }

  static const double _correctWidth = 72;

  static Widget _line({
    required String date,
    required String receipt,
    required String contact,
    required String account,
    required String total,
    required String gst,
    required Widget correct,
    TextStyle? style,
    bool showArrow = false,
  }) {
    final TextStyle amountStyle =
        (style ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          SizedBox(width: 96, child: Text(date, style: style)),
          SizedBox(width: 100, child: Text(receipt, style: style)),
          Expanded(flex: 3, child: Text(contact, style: style)),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: Text(account, style: style)),
          SizedBox(
              width: 110, child: Text(total, style: amountStyle, textAlign: TextAlign.right)),
          SizedBox(
              width: 130, child: Text(gst, style: amountStyle, textAlign: TextAlign.right)),
          SizedBox(width: _correctWidth, child: Center(child: correct)),
          SizedBox(
            width: 26,
            child: showArrow
                ? const Icon(Icons.chevron_right, size: 18, color: Colors.black38)
                : null,
          ),
        ],
      ),
    );
  }

  static String _formatDate(String iso) {
    final List<String> parts = iso.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : iso;
  }
}
