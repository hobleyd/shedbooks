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

import '../../domain/entities/membership_fee.dart';

/// JSON response shape for a membership fee.
class MembershipFeeResponse {
  final String id;
  final int year;
  final int feeCents;
  final String createdAt;
  final String updatedAt;

  const MembershipFeeResponse({
    required this.id,
    required this.year,
    required this.feeCents,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Builds the response from a domain [entity].
  factory MembershipFeeResponse.fromEntity(MembershipFee entity) =>
      MembershipFeeResponse(
        id: entity.id,
        year: entity.year,
        feeCents: entity.feeCents,
        createdAt: entity.createdAt.toUtc().toIso8601String(),
        updatedAt: entity.updatedAt.toUtc().toIso8601String(),
      );

  /// Serialises to the API's JSON map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'year': year,
        'feeCents': feeCents,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Serialises to a JSON string.
  String toJsonString() => jsonEncode(toJson());
}
