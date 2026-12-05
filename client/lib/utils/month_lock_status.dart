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

import '../models/bank_account_entry.dart';
import '../models/locked_month_entry.dart';

/// How an unlocked account gets locked for a month.
enum MonthLockRoute {
  /// A statement-backed bank account: locked by finishing its bank
  /// reconciliation.
  bankReconciliation,

  /// A term deposit: no monthly statement, so lock by carrying last
  /// month's balance over or entering this month's closing balance.
  termDeposit,

  /// Petty cash: nothing to reconcile, just lock it.
  cash,
}

/// Which route locks a [type] of account.
MonthLockRoute lockRouteFor(BankAccountType type) => switch (type) {
      BankAccountType.termDeposit => MonthLockRoute.termDeposit,
      BankAccountType.cash => MonthLockRoute.cash,
      BankAccountType.transaction ||
      BankAccountType.savings =>
        MonthLockRoute.bankReconciliation,
    };

/// `YYYY-MM` for [year] and [month].
String monthYearKey(int year, int month) =>
    '$year-${month.toString().padLeft(2, '0')}';

/// The [accounts] with no lock for [monthYear] (`YYYY-MM`) in [locks], in
/// the user's account order.
List<BankAccountEntry> unlockedAccountsForMonth(
  String monthYear,
  List<BankAccountEntry> accounts,
  List<LockedMonthEntry> locks,
) {
  final Set<String> lockedIds = {
    for (final LockedMonthEntry l in locks)
      if (l.monthYear == monthYear) l.bankAccountId,
  };
  return accounts.where((a) => !lockedIds.contains(a.id)).toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
}
