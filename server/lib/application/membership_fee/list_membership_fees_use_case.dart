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
import '../../domain/repositories/i_membership_fee_repository.dart';

/// Returns all active membership fees for an entity, newest year first.
class ListMembershipFeesUseCase {
  final IMembershipFeeRepository _repository;

  const ListMembershipFeesUseCase(this._repository);

  /// Lists the fees for [entityId], ordered by year descending.
  Future<List<MembershipFee>> execute({required String entityId}) =>
      _repository.findAll(entityId: entityId);
}
