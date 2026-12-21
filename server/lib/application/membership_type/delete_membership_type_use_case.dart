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

import '../../domain/entities/membership_type.dart';
import '../../domain/exceptions/membership_type_exception.dart';
import '../../domain/repositories/i_membership_type_repository.dart';

/// Soft-deletes a membership type that no active member is assigned.
class DeleteMembershipTypeUseCase {
  final IMembershipTypeRepository _repository;

  const DeleteMembershipTypeUseCase(this._repository);

  /// Deletes type [id] within [entityId] and returns it as it was.
  /// Throws [MembershipTypeNotFoundException] if it does not exist, or
  /// [MembershipTypeInUseException] while members are still assigned it.
  Future<MembershipType> execute(String id, {required String entityId}) async {
    final MembershipType? type = await _repository.findById(id, entityId: entityId);
    if (type == null) throw MembershipTypeNotFoundException(id);
    if (type.memberCount > 0) {
      throw MembershipTypeInUseException(type.name, type.memberCount);
    }
    await _repository.delete(id, entityId: entityId);
    return type;
  }
}
