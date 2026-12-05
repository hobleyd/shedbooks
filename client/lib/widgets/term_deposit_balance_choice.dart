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

/// How a term deposit's closing balance is determined when locking a month,
/// since term deposits receive no routine monthly statement.
enum TermDepositBalanceMode { carryOver, manualEntry }

/// The standard term-deposit question asked when locking a month: carry
/// last month's balance over, or enter this month's closing balance.
class TermDepositBalanceChoice extends StatelessWidget {
  /// The selected mode.
  final TermDepositBalanceMode mode;

  /// Called with the newly selected mode.
  final ValueChanged<TermDepositBalanceMode> onModeChanged;

  /// Holds the manual closing balance, shown for [TermDepositBalanceMode.manualEntry].
  final TextEditingController manualBalanceController;

  /// False while a save is in flight.
  final bool enabled;

  /// Creates the choice.
  const TermDepositBalanceChoice({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.manualBalanceController,
    this.enabled = true,
  });

  /// Parses a typed dollar amount (`1,234.56`, `$1234.5`) to cents, or null.
  static int? parseCents(String s) {
    final String cleaned = s.replaceAll(',', '').replaceAll('\$', '').trim();
    final double? d = double.tryParse(cleaned);
    if (d == null) return null;
    return (d * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Term deposits get no monthly statement, so choose how this '
          'month\'s closing balance is determined:',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        RadioGroup<TermDepositBalanceMode>(
          groupValue: mode,
          onChanged: (v) {
            if (enabled && v != null) onModeChanged(v);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<TermDepositBalanceMode>(
                value: TermDepositBalanceMode.carryOver,
                enabled: enabled,
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Carry over last month\'s balance'),
              ),
              RadioListTile<TermDepositBalanceMode>(
                value: TermDepositBalanceMode.manualEntry,
                enabled: enabled,
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Enter this month\'s closing balance'),
              ),
            ],
          ),
        ),
        if (mode == TermDepositBalanceMode.manualEntry)
          Padding(
            padding: const EdgeInsets.only(left: 32, bottom: 8),
            child: SizedBox(
              width: 180,
              child: TextField(
                controller: manualBalanceController,
                enabled: enabled,
                decoration: const InputDecoration(
                  labelText: 'Closing Balance',
                  border: OutlineInputBorder(),
                  prefixText: '\$ ',
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
          ),
      ],
    );
  }
}
