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

import 'dart:convert';

import '../../application/member/get_membership_payment_status_use_case.dart';

/// JSON response for GET /members/membership-payments.
class MembershipPaymentStatusResponse {
  final MembershipPaymentStatus _status;

  const MembershipPaymentStatusResponse(this._status);

  /// Serialises to the API's JSON map.
  Map<String, dynamic> toJson() => {
        'paidThroughByMemberId': _status.paidThroughByMemberId,
        'payerContactIdsByMemberId': _status.payerContactIdsByMemberId,
        'unmatchedPayers': _status.unmatchedPayers
            .map((u) => {
                  'contactId': u.contactId,
                  'contactName': u.contactName,
                  'paymentCount': u.paymentCount,
                  'totalCents': u.totalCents,
                  'lastPaymentDate': u.lastPaymentDate.toIso8601String().substring(0, 10),
                })
            .toList(),
      };

  /// Serialises to a JSON string.
  String toJsonString() => jsonEncode(toJson());
}
