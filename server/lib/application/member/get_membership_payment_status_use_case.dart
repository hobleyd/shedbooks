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

import '../../domain/entities/member.dart';
import '../../domain/entities/membership_fee.dart';
import '../../domain/entities/membership_payment.dart';
import '../../domain/repositories/i_member_repository.dart';
import '../../domain/repositories/i_membership_fee_repository.dart';
import '../../domain/repositories/i_membership_payment_repository.dart';
import '../../domain/services/membership_payment_calculator.dart';

/// Membership payments from a contact whose name matches no member.
class UnmatchedMembershipPayer {
  final String contactId;
  final String contactName;
  final int paymentCount;
  final int totalCents;
  final DateTime lastPaymentDate;

  const UnmatchedMembershipPayer({
    required this.contactId,
    required this.contactName,
    required this.paymentCount,
    required this.totalCents,
    required this.lastPaymentDate,
  });
}

/// The membership payment position for an entity.
class MembershipPaymentStatus {
  /// Latest fully-paid year per member id. Members with no fully-paid year
  /// (including those with no membership payments) are absent.
  final Map<String, int> paidThroughByMemberId;

  /// Ids of the contacts whose membership payments count towards each
  /// member, sorted. Members with no matching payments are absent.
  final Map<String, List<String>> payerContactIdsByMemberId;

  /// Contacts with membership payments that match no member by name,
  /// ordered by contact name.
  final List<UnmatchedMembershipPayer> unmatchedPayers;

  const MembershipPaymentStatus({
    required this.paidThroughByMemberId,
    required this.payerContactIdsByMemberId,
    required this.unmatchedPayers,
  });
}

/// Works out each member's latest fully-paid membership year from the
/// Money-In transactions coded to the Membership GL account, matching each
/// paying contact to members by name ("First Last", case- and
/// whitespace-insensitive).
class GetMembershipPaymentStatusUseCase {
  final IMemberRepository _members;
  final IMembershipPaymentRepository _payments;
  final IMembershipFeeRepository _fees;

  const GetMembershipPaymentStatusUseCase(this._members, this._payments, this._fees);

  /// Returns the payment status for [entityId].
  Future<MembershipPaymentStatus> execute({required String entityId}) async {
    final List<Member> members = await _members.findAll(entityId: entityId);
    final List<MembershipPayment> payments = await _payments.findPayments(
      entityId: entityId,
      glLabel: MembershipPaymentCalculator.membershipGlLabel,
    );
    final List<MembershipFee> fees = await _fees.findAll(entityId: entityId);
    final Map<int, int> feesByYear = {for (final MembershipFee f in fees) f.year: f.feeCents};

    final Map<String, List<Member>> membersByName = {};
    for (final Member m in members) {
      final String key = MembershipPaymentCalculator.normaliseName('${m.firstName} ${m.lastName}');
      membersByName.putIfAbsent(key, () => []).add(m);
    }

    // Payments grouped by normalised contact name, so two contacts spelt the
    // same way (e.g. a duplicate contact) pool towards one member.
    final Map<String, List<MembershipPayment>> paymentsByName = {};
    for (final MembershipPayment p in payments) {
      final String key = MembershipPaymentCalculator.normaliseName(p.contactName);
      paymentsByName.putIfAbsent(key, () => []).add(p);
    }

    final Map<String, int> paidThrough = {};
    final Map<String, List<String>> payerContactIds = {};
    final List<UnmatchedMembershipPayer> unmatched = [];
    paymentsByName.forEach((String name, List<MembershipPayment> group) {
      final List<Member>? matched = membersByName[name];
      if (matched == null) {
        unmatched.addAll(_unmatchedByContact(group));
        return;
      }
      final List<String> contactIds =
          group.map((MembershipPayment p) => p.contactId).toSet().toList()..sort();
      for (final Member m in matched) {
        payerContactIds[m.id] = contactIds;
      }
      final int? year = MembershipPaymentCalculator.paidThroughYear(group, feesByYear);
      if (year == null) return;
      for (final Member m in matched) {
        paidThrough[m.id] = year;
      }
    });

    unmatched.sort((a, b) => a.contactName.toLowerCase().compareTo(b.contactName.toLowerCase()));
    return MembershipPaymentStatus(
      paidThroughByMemberId: paidThrough,
      payerContactIdsByMemberId: payerContactIds,
      unmatchedPayers: unmatched,
    );
  }

  static Iterable<UnmatchedMembershipPayer> _unmatchedByContact(List<MembershipPayment> group) {
    final Map<String, List<MembershipPayment>> byContact = {};
    for (final MembershipPayment p in group) {
      byContact.putIfAbsent(p.contactId, () => []).add(p);
    }
    return byContact.entries.map((e) => UnmatchedMembershipPayer(
          contactId: e.key,
          contactName: e.value.first.contactName,
          paymentCount: e.value.length,
          totalCents: e.value.fold(0, (sum, p) => sum + p.amountCents),
          lastPaymentDate: e.value
              .map((p) => p.transactionDate)
              .reduce((a, b) => a.isAfter(b) ? a : b),
        ));
  }
}
