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

/// A kind of club membership an entity offers, e.g. "Ordinary" or
/// "Honorary". Each member may be assigned one.
class MembershipType {
  /// Unique identifier (UUID v4).
  final String id;

  /// Display name, unique (ignoring case) within the entity.
  final String name;

  /// Number of active members currently assigned this type.
  final int memberCount;

  /// Timestamp when the record was created.
  final DateTime createdAt;

  /// Timestamp when the record was last updated.
  final DateTime updatedAt;

  const MembershipType({
    required this.id,
    required this.name,
    this.memberCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });
}
