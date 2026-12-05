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

import 'package:flutter_test/flutter_test.dart';
import 'package:shedbooks_client/models/bank_account_entry.dart';
import 'package:shedbooks_client/models/locked_month_entry.dart';
import 'package:shedbooks_client/utils/month_lock_status.dart';

BankAccountEntry _account(String id, BankAccountType type, int sortOrder) =>
    BankAccountEntry(
      id: id,
      bankName: 'CBA',
      accountName: 'Account $id',
      bsb: '062000',
      accountNumber: '1',
      accountType: type,
      currency: 'AUD',
      isSystem: false,
      sortOrder: sortOrder,
    );

LockedMonthEntry _lock(String monthYear, String accountId) =>
    LockedMonthEntry(monthYear: monthYear, bankAccountId: accountId, lockedAt: DateTime(2026));

void main() {
  group('unlockedAccountsForMonth', () {
    test('returns only accounts without a lock for that month, in sort order', () {
      // Arrange
      final List<BankAccountEntry> accounts = [
        _account('a', BankAccountType.transaction, 2),
        _account('b', BankAccountType.termDeposit, 1),
        _account('c', BankAccountType.cash, 0),
      ];
      final List<LockedMonthEntry> locks = [
        _lock('2026-11', 'a'),
        _lock('2026-10', 'b'), // a different month doesn't count
      ];

      // Act
      final List<BankAccountEntry> result =
          unlockedAccountsForMonth('2026-11', accounts, locks);

      // Assert
      expect(result.map((a) => a.id), ['c', 'b']);
    });

    test('returns nothing when every account is locked', () {
      // Arrange
      final List<BankAccountEntry> accounts = [_account('a', BankAccountType.savings, 0)];

      // Act
      final List<BankAccountEntry> result =
          unlockedAccountsForMonth('2026-11', accounts, [_lock('2026-11', 'a')]);

      // Assert
      expect(result, isEmpty);
    });
  });

  group('lockRouteFor', () {
    test('maps each account type to how it is locked', () {
      // Arrange / Act / Assert
      expect(lockRouteFor(BankAccountType.transaction), MonthLockRoute.bankReconciliation);
      expect(lockRouteFor(BankAccountType.savings), MonthLockRoute.bankReconciliation);
      expect(lockRouteFor(BankAccountType.termDeposit), MonthLockRoute.termDeposit);
      expect(lockRouteFor(BankAccountType.cash), MonthLockRoute.cash);
    });
  });

  test('monthYearKey zero-pads the month', () {
    // Arrange / Act / Assert
    expect(monthYearKey(2026, 3), '2026-03');
    expect(monthYearKey(2026, 12), '2026-12');
  });
}
