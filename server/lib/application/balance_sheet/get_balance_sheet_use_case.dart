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

import '../../domain/entities/balance_sheet.dart';
import '../../domain/repositories/i_balance_sheet_repository.dart';

/// Builds an entity's balance sheet as at a date.
class GetBalanceSheetUseCase {
  final IBalanceSheetRepository _repository;
  final DateTime Function() _now;

  /// Creates the use case. [now] is replaceable for tests.
  const GetBalanceSheetUseCase(this._repository, {DateTime Function() now = DateTime.now})
      : _now = now;

  /// Returns the balance sheet for [entityId] as at [date].
  Future<BalanceSheet> execute(DateTime date, {required String entityId}) async {
    final DateTime quarterStart = DateTime.utc(date.year, (date.month - 1) ~/ 3 * 3 + 1);
    final (banks, cash, invoices, equipment, gst, items) = await (
      _repository.findBankBalances(date, entityId: entityId),
      _repository.findCashBalance(date, entityId: entityId),
      _repository.findUnpaidInvoices(date, entityId: entityId),
      _repository.findEquipment(entityId: entityId),
      _repository.findNetGst(quarterStart, date, entityId: entityId),
      _repository.findItems(date, entityId: entityId),
    ).wait;

    final List<BalanceSheetLine> lines = [];
    final List<String> warnings = [];
    void add(String key, BalanceSheetSection section, String label, int cents) => lines.add(
        BalanceSheetLine(key: key, section: section, label: label, amountCents: cents));
    // An overdrawn account is money owed, not a negative asset.
    void addMoney(String key, String label, int cents) => cents >= 0
        ? add(key, BalanceSheetSection.currentAssets, label, cents)
        : add(key, BalanceSheetSection.currentLiabilities, '$label (overdrawn)', -cents);

    for (final BankBalanceAt b in banks) {
      final DateTime? balanceDate = b.balanceDate;
      if (balanceDate == null) {
        warnings.add('${b.accountName}: no closing balance is recorded on or before '
            '${_format(date)}, so it is left out.');
        continue;
      }
      if (_dayOf(balanceDate) != _dayOf(date)) {
        warnings.add('${b.accountName}: the latest closing balance is from '
            '${_format(balanceDate)}, not ${_format(date)}.');
      }
      addMoney('bank:${b.bankAccountId}', b.accountName, b.balanceCents);
    }
    if (cash != null) addMoney('cash', 'Cash on hand', cash);

    if (invoices.totalCents != 0) {
      add('receivables', BalanceSheetSection.currentAssets, 'Unpaid invoices (including GST)',
          invoices.totalCents);
    }
    if (invoices.gstCents != 0) {
      add('receivables-gst', BalanceSheetSection.currentLiabilities,
          'GST included in unpaid invoices', invoices.gstCents);
    }

    if (!items.any((i) => i.category == BalanceSheetItemCategory.equipment)) {
      if (equipment.totalCents != 0) {
        add('equipment', BalanceSheetSection.nonCurrentAssets,
            'Equipment (estimated market value)', equipment.totalCents);
      }
      final DateTime now = _now();
      if (_dayOf(date) != _dayOf(now)) {
        warnings.add("Equipment uses the Asset Register's values as they are today "
            '(${_format(now)}), not on ${_format(date)}.');
      }
      if (equipment.unvaluedCount > 0) {
        final int n = equipment.unvaluedCount;
        warnings.add('$n ${n == 1 ? 'asset has' : 'assets have'} no estimated value in the '
            'Asset Register and ${n == 1 ? 'is' : 'are'} counted as nil.');
      }
    }

    for (final BalanceSheetItem i in items) {
      // A confirmed nil GST position needs no line of its own.
      if (i.category.isGst && i.amountCents == 0) continue;
      final String key = switch (i.category) {
        BalanceSheetItemCategory.equipment => 'equipment',
        BalanceSheetItemCategory.gstPayable || BalanceSheetItemCategory.gstRefundable =>
          i.category.name,
        _ => 'item:${i.category.name}:${i.description.toLowerCase()}',
      };
      add(key, i.category.section, i.description, i.amountCents);
    }
    if (!items.any((i) => i.category.isGst)) {
      warnings.add('The GST owed to or refundable from the ATO on ${_format(date)} has not '
          'been confirmed, so it is left out.');
    }

    return BalanceSheet(
      date: date,
      lines: lines,
      items: items,
      warnings: warnings,
      suggestedGstCents: gst,
      registerEquipmentCents: equipment.totalCents,
      hasBankBalances: cash != null || banks.any((b) => b.balanceDate != null),
    );
  }

  static (int, int, int) _dayOf(DateTime d) => (d.year, d.month, d.day);

  static String _format(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}
