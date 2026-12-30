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
import 'package:shedbooks_client/models/membership_payment_status.dart';
import 'package:shedbooks_client/utils/membership_status.dart';

void main() {
  group('effectiveMembershipStatus', () {
    test('payments win over the typed status', () {
      // Arrange / Act / Assert
      expect(effectiveMembershipStatus('2024', 2026), '2026');
      expect(effectiveMembershipStatus('Guest', 2027), '2027');
    });

    test('falls back to the typed status when there is no paid year', () {
      // Arrange / Act / Assert
      expect(effectiveMembershipStatus(' 2024 ', null), '2024');
      expect(effectiveMembershipStatus('', null), '');
    });

    test('life members stay FLM whatever they have paid', () {
      // Arrange / Act / Assert
      expect(effectiveMembershipStatus('FLM', 2026), 'FLM');
      expect(effectiveMembershipStatus('flm', null), 'FLM');
    });
  });

  test('collectEmails lists each address once and names those without one', () {
    // Act
    final result = collectEmails([
      (name: 'Ada', email: ' ada@example.org '),
      (name: 'Bob', email: 'ADA@example.org'),
      (name: 'Cat', email: 'cat@example.org, cat@work.example'),
      (name: 'Dan', email: 'N/A'),
      (name: 'Eve', email: ''),
    ]);

    // Assert
    expect(result.addresses, ['ada@example.org', 'cat@example.org', 'cat@work.example']);
    expect(result.withoutEmail, ['Dan', 'Eve']);
  });

  group('isMembershipOverdue', () {
    final DateTime dec2026 = DateTime(2026, 12, 19);
    final DateTime jan2027 = DateTime(2027, 1, 1);

    test('a 2026 member is fine until 2026 ends, then overdue', () {
      // Arrange / Act / Assert
      expect(isMembershipOverdue('2026', dec2026), isFalse);
      expect(isMembershipOverdue('2026', jan2027), isTrue);
    });

    test('a 2027 member is fine in both', () {
      // Arrange / Act / Assert
      expect(isMembershipOverdue('2027', dec2026), isFalse);
      expect(isMembershipOverdue('2027', jan2027), isFalse);
    });

    test('life members are never overdue', () {
      // Arrange / Act / Assert
      expect(isMembershipOverdue('FLM', jan2027), isFalse);
    });

    test('blank and non-year statuses are overdue', () {
      // Arrange / Act / Assert
      expect(isMembershipOverdue('', dec2026), isTrue);
      expect(isMembershipOverdue('Guest', dec2026), isTrue);
      expect(isMembershipOverdue('GN 2024', dec2026), isTrue);
    });
  });

  group('MembershipPaymentStatus.fromJson', () {
    test('parses paid years and unmatched payers', () {
      // Arrange
      final Map<String, dynamic> json = {
        'paidThroughByMemberId': {'m1': 2026, 'm2': 2027},
        'payerContactIdsByMemberId': {
          'm1': ['c1'],
          'm2': ['c2', 'c9'],
        },
        'unmatchedPayers': [
          {
            'contactId': 'c3',
            'contactName': 'D Hobley',
            'paymentCount': 2,
            'totalCents': 6000,
            'lastPaymentDate': '2026-05-01',
          },
        ],
      };

      // Act
      final MembershipPaymentStatus status = MembershipPaymentStatus.fromJson(json);

      // Assert
      expect(status.paidThroughByMemberId, {'m1': 2026, 'm2': 2027});
      expect(status.unmatchedPayers.single.contactName, 'D Hobley');
      expect(status.unmatchedPayers.single.totalCents, 6000);
      expect(status.unmatchedPayers.single.lastPaymentDate, DateTime(2026, 5, 1));
      expect(status.payerContactIdsByMemberId, {
        'm1': ['c1'],
        'm2': ['c2', 'c9'],
      });
    });

    test('treats a missing payerContactIdsByMemberId as empty', () {
      // Arrange
      final Map<String, dynamic> json = {
        'paidThroughByMemberId': <String, dynamic>{},
        'unmatchedPayers': <dynamic>[],
      };

      // Act
      final MembershipPaymentStatus status = MembershipPaymentStatus.fromJson(json);

      // Assert
      expect(status.payerContactIdsByMemberId, isEmpty);
    });
  });

  group('membershipTransactionsYear', () {
    final DateTime now = DateTime(2026, 12, 19);

    test('opens on the paid-through year', () {
      // Arrange / Act
      final int year = membershipTransactionsYear(2025, now);

      // Assert
      expect(year, 2025);
    });

    test('uses the current year when nothing is paid', () {
      // Arrange / Act
      final int year = membershipTransactionsYear(null, now);

      // Assert
      expect(year, 2026);
    });

    test('caps a future paid year at the current year', () {
      // Arrange / Act
      final int year = membershipTransactionsYear(2027, now);

      // Assert
      expect(year, 2026);
    });
  });
}
