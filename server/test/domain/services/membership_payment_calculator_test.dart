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

import 'package:test/test.dart';

import 'package:shedbooks_server/domain/entities/membership_payment.dart';
import 'package:shedbooks_server/domain/services/membership_payment_calculator.dart';

MembershipPayment _pay(int y, int m, int d, int cents) => MembershipPayment(
      contactId: 'c1',
      contactName: 'David Hobley',
      transactionDate: DateTime.utc(y, m, d),
      amountCents: cents,
    );

void main() {
  const Map<int, int> fees = {2025: 6000, 2026: 6000, 2027: 7000};

  group('MembershipPaymentCalculator.targetYear', () {
    test('counts up to 30 September towards the same year', () {
      // Arrange / Act / Assert
      expect(MembershipPaymentCalculator.targetYear(DateTime.utc(2026, 9, 30)), 2026);
    });

    test('counts from 1 October towards the next year', () {
      // Arrange / Act / Assert
      expect(MembershipPaymentCalculator.targetYear(DateTime.utc(2026, 10, 1)), 2027);
      expect(MembershipPaymentCalculator.targetYear(DateTime.utc(2026, 12, 18)), 2027);
    });
  });

  group('MembershipPaymentCalculator.paidThroughYear', () {
    test('a full payment early in the year pays that year', () {
      // Arrange / Act
      final int? year = MembershipPaymentCalculator.paidThroughYear([_pay(2026, 2, 3, 6000)], fees);

      // Assert
      expect(year, 2026);
    });

    test('a December payment pays the next year', () {
      // Arrange / Act
      final int? year =
          MembershipPaymentCalculator.paidThroughYear([_pay(2026, 12, 10, 7000)], fees);

      // Assert
      expect(year, 2027);
    });

    test('part payments add up, in any order', () {
      // Arrange / Act
      final int? year = MembershipPaymentCalculator.paidThroughYear(
          [_pay(2026, 6, 1, 3000), _pay(2026, 3, 1, 3000)], fees);

      // Assert
      expect(year, 2026);
    });

    test('a part payment alone pays nothing', () {
      // Arrange / Act
      final int? year =
          MembershipPaymentCalculator.paidThroughYear([_pay(2026, 3, 1, 5999)], fees);

      // Assert
      expect(year, isNull);
    });

    test('an overpayment carries forward to the next year', () {
      // Arrange / Act
      final int? year =
          MembershipPaymentCalculator.paidThroughYear([_pay(2026, 1, 15, 13000)], fees);

      // Assert
      expect(year, 2027);
    });

    test('consecutive yearly payments pay through the latest year', () {
      // Arrange / Act
      final int? year = MembershipPaymentCalculator.paidThroughYear(
          [_pay(2025, 2, 1, 6000), _pay(2026, 2, 1, 6000), _pay(2026, 11, 1, 7000)], fees);

      // Assert
      expect(year, 2027);
    });

    test('a later payment abandons an unfinished earlier year', () {
      // Arrange — $30 towards 2025, then a full 2026 payment
      final List<MembershipPayment> payments = [_pay(2025, 3, 1, 3000), _pay(2026, 3, 1, 6000)];

      // Act
      final int? year = MembershipPaymentCalculator.paidThroughYear(payments, fees);

      // Assert
      expect(year, 2026);
    });

    test('a year with no fee set cannot be paid', () {
      // Arrange / Act
      final int? year =
          MembershipPaymentCalculator.paidThroughYear([_pay(2024, 3, 1, 6000)], fees);

      // Assert
      expect(year, isNull);
    });

    test('carry-forward stops at the first year with no fee', () {
      // Arrange / Act
      final int? year =
          MembershipPaymentCalculator.paidThroughYear([_pay(2027, 1, 1, 50000)], fees);

      // Assert
      expect(year, 2027);
    });
  });

  group('MembershipPaymentCalculator.normaliseName', () {
    test('ignores case and extra whitespace', () {
      // Arrange / Act / Assert
      expect(MembershipPaymentCalculator.normaliseName('  Peter   WALKINGTON '),
          'peter walkington');
    });
  });
}
