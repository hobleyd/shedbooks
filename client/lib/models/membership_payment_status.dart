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

/// Contact with membership payments whose name matches no member.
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

  /// Parses one element of `unmatchedPayers`.
  factory UnmatchedMembershipPayer.fromJson(Map<String, dynamic> json) =>
      UnmatchedMembershipPayer(
        contactId: json['contactId'] as String,
        contactName: json['contactName'] as String,
        paymentCount: json['paymentCount'] as int,
        totalCents: json['totalCents'] as int,
        lastPaymentDate: DateTime.parse(json['lastPaymentDate'] as String),
      );
}

/// Response of `GET /members/membership-payments`.
class MembershipPaymentStatus {
  /// Latest fully-paid membership year per member id.
  final Map<String, int> paidThroughByMemberId;

  /// Ids of the contacts whose membership payments are matched to each
  /// member by name. Members with no matching payments are absent.
  final Map<String, List<String>> payerContactIdsByMemberId;

  /// Paying contacts that match no member, by name.
  final List<UnmatchedMembershipPayer> unmatchedPayers;

  const MembershipPaymentStatus({
    required this.paidThroughByMemberId,
    required this.payerContactIdsByMemberId,
    required this.unmatchedPayers,
  });

  /// An empty status — used when the payment data can't be loaded.
  static const MembershipPaymentStatus empty =
      MembershipPaymentStatus(
          paidThroughByMemberId: {}, payerContactIdsByMemberId: {}, unmatchedPayers: []);

  /// Parses the response body's JSON map.
  factory MembershipPaymentStatus.fromJson(Map<String, dynamic> json) => MembershipPaymentStatus(
        paidThroughByMemberId: (json['paidThroughByMemberId'] as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, v as int)),
        payerContactIdsByMemberId:
            ((json['payerContactIdsByMemberId'] as Map<String, dynamic>?) ?? const {})
                .map((k, v) => MapEntry(k, (v as List).cast<String>())),
        unmatchedPayers: (json['unmatchedPayers'] as List)
            .map((j) => UnmatchedMembershipPayer.fromJson(j as Map<String, dynamic>))
            .toList(),
      );
}
