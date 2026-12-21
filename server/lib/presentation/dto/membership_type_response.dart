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

import '../../domain/entities/membership_type.dart';

/// JSON response shape for a membership type.
class MembershipTypeResponse {
  final String id;
  final String name;
  final int memberCount;
  final String createdAt;
  final String updatedAt;

  const MembershipTypeResponse({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Builds the response from a domain [entity].
  factory MembershipTypeResponse.fromEntity(MembershipType entity) =>
      MembershipTypeResponse(
        id: entity.id,
        name: entity.name,
        memberCount: entity.memberCount,
        createdAt: entity.createdAt.toUtc().toIso8601String(),
        updatedAt: entity.updatedAt.toUtc().toIso8601String(),
      );

  /// Serialises to the API's JSON map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'memberCount': memberCount,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Serialises to a JSON string.
  String toJsonString() => jsonEncode(toJson());
}
