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

/// The annual membership fee an entity charges for one calendar [year].
class MembershipFee {
  /// Unique identifier (UUID v4).
  final String id;

  /// Calendar year the fee applies to, e.g. 2027.
  final int year;

  /// Fee in cents, e.g. 7000 for $70.00.
  final int feeCents;

  /// Timestamp when the record was created.
  final DateTime createdAt;

  /// Timestamp when the record was last updated.
  final DateTime updatedAt;

  const MembershipFee({
    required this.id,
    required this.year,
    required this.feeCents,
    required this.createdAt,
    required this.updatedAt,
  });
}
