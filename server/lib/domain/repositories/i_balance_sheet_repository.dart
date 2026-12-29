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

import '../entities/balance_sheet.dart';

/// Reads the figures a balance sheet is made of. Everything is scoped to one
/// entity and stated as at a date, except the Asset Register, which only
/// holds present-day values.
abstract class IBalanceSheetRepository {
  /// Latest closing balance on or before [date] for every non-cash account.
  /// Deleted accounts are included only with a balance on [date] itself.
  Future<List<BankBalanceAt>> findBankBalances(DateTime date, {required String entityId});

  /// Running total of cash transactions up to [date]; null when there are none.
  Future<int?> findCashBalance(DateTime date, {required String entityId});

  /// Invoices raised by [date] and not paid by then, as GST-inclusive total
  /// and the GST within it.
  Future<({int totalCents, int gstCents})> findUnpaidInvoices(DateTime date,
      {required String entityId});

  /// Present-day totals of the Asset Register.
  Future<EquipmentTotals> findEquipment({required String entityId});

  /// GST collected less GST paid between [from] and [to] inclusive.
  Future<int> findNetGst(DateTime from, DateTime to, {required String entityId});

  /// The figures typed in for [date], in entry order.
  Future<List<BalanceSheetItem>> findItems(DateTime date, {required String entityId});

  /// Replaces every figure typed in for [date] with [items].
  Future<void> replaceItems(DateTime date, List<BalanceSheetItem> items,
      {required String entityId});
}
