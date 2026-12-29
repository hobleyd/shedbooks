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

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/application/member/get_membership_payment_status_use_case.dart';
import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/entities/membership_fee.dart';
import 'package:shedbooks_server/domain/entities/membership_payment.dart';
import 'package:shedbooks_server/domain/repositories/i_member_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_fee_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_payment_repository.dart';

class _MockMembers extends Mock implements IMemberRepository {}

class _MockPayments extends Mock implements IMembershipPaymentRepository {}

class _MockFees extends Mock implements IMembershipFeeRepository {}

Member _member(String id, String first, String last, {String? contactId}) => Member(
      id: id,
      contactId: contactId,
      entityId: 'e1',
      firstName: first,
      lastName: last,
      etag: 'x',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

MembershipFee _fee(int year, int cents) => MembershipFee(
      id: '$year',
      year: year,
      feeCents: cents,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

MembershipPayment _pay(String contactId, String name, DateTime date, int cents) =>
    MembershipPayment(
        contactId: contactId, contactName: name, transactionDate: date, amountCents: cents);

void main() {
  late _MockMembers members;
  late _MockPayments payments;
  late _MockFees fees;
  late GetMembershipPaymentStatusUseCase sut;

  setUp(() {
    members = _MockMembers();
    payments = _MockPayments();
    fees = _MockFees();
    sut = GetMembershipPaymentStatusUseCase(members, payments, fees);
    when(() => fees.findAll(entityId: 'e1'))
        .thenAnswer((_) async => [_fee(2027, 7000), _fee(2026, 6000), _fee(2025, 6000)]);
  });

  test('matches payers to members by name and lists the rest as unmatched', () async {
    // Arrange
    when(() => members.findAll(entityId: 'e1')).thenAnswer((_) async => [
          _member('m1', 'David', 'Hobley'),
          _member('m2', 'Peter', 'Walkington'),
          _member('m3', 'No', 'Payments'),
        ]);
    when(() => payments.findPayments(entityId: 'e1', glLabel: '4-2010-90'))
        .thenAnswer((_) async => [
              _pay('c1', 'David Hobley', DateTime.utc(2026, 2, 1), 6000),
              _pay('c2', 'peter  walkington', DateTime.utc(2026, 12, 5), 7000),
              _pay('c3', 'D Hobley', DateTime.utc(2026, 3, 1), 3000),
              _pay('c3', 'D Hobley', DateTime.utc(2026, 5, 1), 3000),
            ]);

    // Act
    final MembershipPaymentStatus result = await sut.execute(entityId: 'e1');

    // Assert
    expect(result.paidThroughByMemberId, {'m1': 2026, 'm2': 2027});
    expect(result.payerContactIdsByMemberId, {
      'm1': ['c1'],
      'm2': ['c2'],
    });
    expect(result.unmatchedPayers, hasLength(1));
    final UnmatchedMembershipPayer u = result.unmatchedPayers.single;
    expect(u.contactId, 'c3');
    expect(u.contactName, 'D Hobley');
    expect(u.paymentCount, 2);
    expect(u.totalCents, 6000);
    expect(u.lastPaymentDate, DateTime.utc(2026, 5, 1));
  });

  test('pools payments from two contacts with the same name', () async {
    // Arrange
    when(() => members.findAll(entityId: 'e1'))
        .thenAnswer((_) async => [_member('m1', 'David', 'Hobley')]);
    when(() => payments.findPayments(entityId: 'e1', glLabel: '4-2010-90'))
        .thenAnswer((_) async => [
              _pay('c1', 'David Hobley', DateTime.utc(2026, 2, 1), 3000),
              _pay('c9', 'DAVID HOBLEY', DateTime.utc(2026, 4, 1), 3000),
            ]);

    // Act
    final MembershipPaymentStatus result = await sut.execute(entityId: 'e1');

    // Assert
    expect(result.paidThroughByMemberId, {'m1': 2026});
    expect(result.payerContactIdsByMemberId, {
      'm1': ['c1', 'c9'],
    });
    expect(result.unmatchedPayers, isEmpty);
  });

  test('the link wins over the name, and tells apart members sharing a name', () async {
    // Arrange
    when(() => members.findAll(entityId: 'e1')).thenAnswer((_) async => [
          _member('m1', 'John', 'Smith', contactId: 'c1'),
          _member('m2', 'John', 'Smith', contactId: 'c2'),
        ]);
    when(() => payments.findPayments(entityId: 'e1', glLabel: '4-2010-90'))
        .thenAnswer((_) async => [
              _pay('c1', 'John Smith', DateTime.utc(2026, 2, 1), 6000),
              _pay('c2', 'J Smith', DateTime.utc(2025, 2, 1), 6000),
            ]);

    // Act
    final MembershipPaymentStatus result = await sut.execute(entityId: 'e1');

    // Assert
    expect(result.paidThroughByMemberId, {'m1': 2026, 'm2': 2025});
    expect(result.unmatchedPayers, isEmpty);
  });

  test('a member with only part payments has no paid year', () async {
    // Arrange
    when(() => members.findAll(entityId: 'e1'))
        .thenAnswer((_) async => [_member('m1', 'David', 'Hobley')]);
    when(() => payments.findPayments(entityId: 'e1', glLabel: '4-2010-90'))
        .thenAnswer((_) async => [_pay('c1', 'David Hobley', DateTime.utc(2026, 2, 1), 1000)]);

    // Act
    final MembershipPaymentStatus result = await sut.execute(entityId: 'e1');

    // Assert
    expect(result.paidThroughByMemberId, isEmpty);
    expect(result.payerContactIdsByMemberId, {
      'm1': ['c1'],
    });
  });
}
