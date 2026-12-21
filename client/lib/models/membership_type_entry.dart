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

/// A membership type (e.g. "Ordinary", "Honorary"), as returned by
/// `GET /membership-types` and `GET /members/membership-types`.
class MembershipTypeEntry {
  /// Unique identifier (UUID).
  final String id;

  /// Display name, unique (ignoring case) within the entity.
  final String name;

  /// Number of active members assigned this type.
  final int memberCount;

  const MembershipTypeEntry({required this.id, required this.name, this.memberCount = 0});

  /// Parses one element of the list response.
  factory MembershipTypeEntry.fromJson(Map<String, dynamic> json) => MembershipTypeEntry(
        id: json['id'] as String,
        name: json['name'] as String,
        memberCount: json['memberCount'] as int? ?? 0,
      );

  /// Returns the name of the type with [id] in [types], or null when [id] is
  /// null or not among them.
  static String? nameOf(List<MembershipTypeEntry> types, String? id) {
    if (id == null) return null;
    for (final MembershipTypeEntry t in types) {
      if (t.id == id) return t.name;
    }
    return null;
  }
}
