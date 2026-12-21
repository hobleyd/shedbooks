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

import '../entities/membership_type.dart';

/// Contract for membership type persistence.
abstract interface class IMembershipTypeRepository {
  /// Returns all active types for [entityId], ordered by name, each with its
  /// active-member count.
  Future<List<MembershipType>> findAll({required String entityId});

  /// Returns the active type [id] within [entityId], or null if none.
  Future<MembershipType?> findById(String id, {required String entityId});

  /// Creates a type named [name] and returns it.
  /// Throws [MembershipTypeDuplicateNameException] if the name is taken.
  Future<MembershipType> create({required String entityId, required String name});

  /// Renames type [id] and returns it.
  /// Throws [MembershipTypeNotFoundException] if there is no active type, or
  /// [MembershipTypeDuplicateNameException] if the name is taken.
  Future<MembershipType> update(String id,
      {required String entityId, required String name});

  /// Soft-deletes type [id] within [entityId].
  /// Throws [MembershipTypeNotFoundException] if there is no active type.
  Future<void> delete(String id, {required String entityId});
}
