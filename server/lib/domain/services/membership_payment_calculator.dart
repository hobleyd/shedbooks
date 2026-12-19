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

import '../entities/membership_payment.dart';

/// Works out which membership years a run of payments has fully paid for.
///
/// Rules:
/// - A payment counts towards the calendar year it was made in, or the
///   following year when made on or after 1 October ([cutoffMonth]).
/// - Part payments towards the same year add up; once they reach that
///   year's fee the year is paid, and any excess carries forward to the
///   next year.
/// - A payment aimed at a later year than the one still being filled
///   abandons the earlier year's part payment (that year stays unpaid).
/// - A year with no fee set can't be paid, which stops the run there.
abstract final class MembershipPaymentCalculator {
  /// Label of the Membership income GL account. Credits coded to it, or to
  /// any of its child accounts, are membership payments.
  static const String membershipGlLabel = '4-2010-90';

  /// First month (1-based) whose payments count towards the next year.
  static const int cutoffMonth = 10;

  /// The membership year a payment made on [date] counts towards.
  static int targetYear(DateTime date) =>
      date.month >= cutoffMonth ? date.year + 1 : date.year;

  /// Returns the latest year [payments] fully paid for, given the fee in
  /// cents for each year in [feesByYear], or null when no year is fully
  /// paid. [payments] may be in any order.
  static int? paidThroughYear(
    Iterable<MembershipPayment> payments,
    Map<int, int> feesByYear,
  ) {
    final List<MembershipPayment> ordered = payments.toList()
      ..sort((a, b) => a.transactionDate.compareTo(b.transactionDate));

    int? paidThrough;
    int? fillingYear;
    int balance = 0;
    for (final MembershipPayment p in ordered) {
      final int target = targetYear(p.transactionDate);
      if (fillingYear == null || target > fillingYear) {
        fillingYear = target;
        balance = 0;
      }
      balance += p.amountCents;
      int? fee = feesByYear[fillingYear];
      while (fee != null && balance >= fee) {
        paidThrough = fillingYear;
        balance -= fee;
        fillingYear = fillingYear! + 1;
        fee = feesByYear[fillingYear];
      }
    }
    return paidThrough;
  }

  /// Normalises a person's name for matching a contact to a member:
  /// lower-cased, trimmed, with runs of whitespace collapsed to one space.
  static String normaliseName(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
