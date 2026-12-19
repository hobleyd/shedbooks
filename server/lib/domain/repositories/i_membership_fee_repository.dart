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

import '../entities/membership_fee.dart';

/// Contract for membership fee persistence.
abstract interface class IMembershipFeeRepository {
  /// Returns all active fees for [entityId], ordered by year descending.
  Future<List<MembershipFee>> findAll({required String entityId});

  /// Returns the active fee for [year] within [entityId], or null if none.
  Future<MembershipFee?> findByYear(int year, {required String entityId});

  /// Creates the fee for [year], or replaces the existing one, and returns
  /// the persisted entity.
  Future<MembershipFee> upsert({
    required String entityId,
    required int year,
    required int feeCents,
  });

  /// Soft-deletes the fee for [year] within [entityId].
  /// Throws [MembershipFeeNotFoundException] if there is no active fee.
  Future<void> delete(int year, {required String entityId});
}
