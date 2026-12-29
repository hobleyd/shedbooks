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

import '../models/balance_sheet.dart';
import '../utils/formatters.dart';
import 'term_deposit_balance_choice.dart';

/// Edits the figures typed in for one balance date: GST, equipment value,
/// and any number of bills, loans, prepayments and so on. Pops `true` once
/// saved.
class BalanceSheetItemsDialog extends StatefulWidget {
  final BalanceSheet sheet;

  /// Saves the complete set of figures; returns an error message, or null.
  final Future<String?> Function(List<BalanceSheetItem>) onSave;

  /// Creates the dialog.
  const BalanceSheetItemsDialog({super.key, required this.sheet, required this.onSave});

  @override
  State<BalanceSheetItemsDialog> createState() => _BalanceSheetItemsDialogState();
}

class _ItemRow {
  BalanceSheetItemCategory category;
  final TextEditingController description;
  final TextEditingController amount;

  _ItemRow(this.category, {String description = '', int? cents})
      : description = TextEditingController(text: description),
        amount = TextEditingController(text: _dollars(cents));

  void dispose() {
    description.dispose();
    amount.dispose();
  }
}

String _dollars(int? cents) => cents == null ? '' : (cents / 100).toStringAsFixed(2);

class _BalanceSheetItemsDialogState extends State<BalanceSheetItemsDialog> {
  static const _decoration = InputDecoration(
    border: OutlineInputBorder(),
    isDense: true,
    floatingLabelBehavior: FloatingLabelBehavior.always,
  );

  bool _gstPayable = true;
  final TextEditingController _gst = TextEditingController();
  final TextEditingController _equipment = TextEditingController();
  final List<_ItemRow> _rows = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _gstPayable = widget.sheet.suggestedGstCents >= 0;
    for (final BalanceSheetItem i in widget.sheet.items) {
      if (i.category.isGst) {
        _gstPayable = i.category == BalanceSheetItemCategory.gstPayable;
        _gst.text = _dollars(i.amountCents);
      } else if (i.category == BalanceSheetItemCategory.equipment) {
        _equipment.text = _dollars(i.amountCents);
      } else {
        _rows.add(_ItemRow(i.category, description: i.description, cents: i.amountCents));
      }
    }
  }

  @override
  void dispose() {
    _gst.dispose();
    _equipment.dispose();
    for (final _ItemRow r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  /// Reads an amount field; null when it isn't a non-negative number.
  static int? _cents(TextEditingController c) {
    final int? cents = TermDepositBalanceChoice.parseCents(c.text);
    return cents == null || cents < 0 ? null : cents;
  }

  Future<void> _save() async {
    final List<BalanceSheetItem> items = [];
    String? error;
    void add(BalanceSheetItemCategory category, String description, TextEditingController c) {
      final int? cents = _cents(c);
      if (cents == null) {
        error ??= 'Enter an amount of zero or more for "$description"';
      } else {
        items.add(BalanceSheetItem(
            category: category, description: description, amountCents: cents));
      }
    }

    if (_gst.text.trim().isNotEmpty) {
      final BalanceSheetItemCategory c = _gstPayable
          ? BalanceSheetItemCategory.gstPayable
          : BalanceSheetItemCategory.gstRefundable;
      add(c, c.label, _gst);
    }
    if (_equipment.text.trim().isNotEmpty) {
      add(BalanceSheetItemCategory.equipment, 'Equipment (value entered for this date)',
          _equipment);
    }
    for (final _ItemRow r in _rows) {
      final String description = r.description.text.trim();
      if (description.isEmpty && r.amount.text.trim().isEmpty) continue;
      if (description.isEmpty) {
        error ??= 'Every item needs a description';
      } else {
        add(r.category, description, r.amount);
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final String? failure = await widget.onSave(items);
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = failure;
      });
    }
  }

  Widget _amountField(TextEditingController c, String label, {Key? key}) => SizedBox(
        width: 150,
        child: TextField(
          key: key,
          controller: c,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.right,
          decoration: _decoration.copyWith(labelText: label, prefixText: '\$ '),
        ),
      );

  Widget _dropdown<T>(T value, Map<T, String> options, ValueChanged<T> onChanged,
          {required String label, required double width}) =>
      SizedBox(
        width: width,
        child: InputDecorator(
          decoration: _decoration.copyWith(labelText: label),
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            underline: const SizedBox.shrink(),
            items: [
              for (final MapEntry<T, String> e in options.entries)
                DropdownMenuItem(
                    value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: _saving ? null : (T? v) => v == null ? null : onChanged(v),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final BalanceSheet sheet = widget.sheet;
    final int suggested = sheet.suggestedGstCents;
    final TextStyle? hint = Theme.of(context).textTheme.bodySmall;
    final TextStyle? title = Theme.of(context).textTheme.titleSmall;
    return AlertDialog(
      title: Text('Figures at ${Formatters.formatDateShort(sheet.date)}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('GST', style: title),
              const SizedBox(height: 4),
              Text(
                'Shedbooks works out ${Formatters.formatCents(suggested.abs())} '
                '${suggested >= 0 ? 'owed' : 'refundable'} for the quarter up to this date. '
                'Add any earlier BAS not yet settled. Enter 0 if nothing is outstanding.',
                style: hint,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _dropdown<bool>(
                    _gstPayable,
                    const {true: 'Owed to the ATO', false: 'Refundable'},
                    (v) => setState(() => _gstPayable = v),
                    label: 'GST position',
                    width: 200,
                  ),
                  _amountField(_gst, 'GST amount', key: const ValueKey('gst-amount')),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _gstPayable = suggested >= 0;
                              _gst.text = _dollars(suggested.abs());
                            }),
                    child: Text('Use ${Formatters.formatCents(suggested.abs())}'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Equipment', style: title),
              const SizedBox(height: 4),
              Text(
                'Leave blank to use the Asset Register as it is today '
                '(${Formatters.formatCents(sheet.registerEquipmentCents)}). Enter a value to '
                'fix it for this date, so later changes to the register do not alter this '
                'balance sheet.',
                style: hint,
              ),
              const SizedBox(height: 12),
              _amountField(_equipment, 'Equipment value',
                  key: const ValueKey('equipment-amount')),
              const SizedBox(height: 20),
              Text('Unpaid bills and other items', style: title),
              const SizedBox(height: 4),
              Text(
                'Bills owed on this date, loans, grants or memberships received in advance, '
                'prepaid expenses, stock and so on.',
                style: hint,
              ),
              for (final (int index, _ItemRow row) in _rows.indexed)
                Padding(
                  key: ObjectKey(row),
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      _dropdown<BalanceSheetItemCategory>(
                        row.category,
                        {for (final c in BalanceSheetItemCategory.freeForm) c: c.label},
                        (v) => setState(() => row.category = v),
                        label: 'Type',
                        width: 230,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: ValueKey('item-description-$index'),
                          controller: row.description,
                          enabled: !_saving,
                          maxLength: 200,
                          decoration: _decoration.copyWith(
                              labelText: 'Description', counterText: ''),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _amountField(row.amount, 'Amount', key: ValueKey('item-amount-$index')),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Remove item',
                        onPressed: _saving
                            ? null
                            : () {
                                setState(() => _rows.remove(row));
                                // The fields still hold the controllers until
                                // the next frame removes them.
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) => row.dispose());
                              },
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => setState(
                        () => _rows.add(_ItemRow(BalanceSheetItemCategory.unpaidBills))),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add item'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}
