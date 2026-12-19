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

import '../../domain/entities/membership_fee.dart';
import '../../domain/exceptions/membership_fee_exception.dart';
import '../../domain/repositories/i_membership_fee_repository.dart';

/// Sets (creates or replaces) the membership fee for one year.
class SetMembershipFeeUseCase {
  /// Earliest year a fee may be set for.
  static const int minYear = 2000;

  /// Latest year a fee may be set for.
  static const int maxYear = 2100;

  final IMembershipFeeRepository _repository;

  const SetMembershipFeeUseCase(this._repository);

  /// Sets the fee for [year] within [entityId] to [feeCents].
  /// Throws [MembershipFeeValidationException] when [year] is outside
  /// [minYear]–[maxYear] or [feeCents] is negative.
  Future<MembershipFee> execute({
    required String entityId,
    required int year,
    required int feeCents,
  }) {
    if (year < minYear || year > maxYear) {
      throw const MembershipFeeValidationException(
        'Year must be between $minYear and $maxYear',
      );
    }
    if (feeCents < 0) {
      throw const MembershipFeeValidationException('Fee must not be negative');
    }
    return _repository.upsert(entityId: entityId, year: year, feeCents: feeCents);
  }
}
