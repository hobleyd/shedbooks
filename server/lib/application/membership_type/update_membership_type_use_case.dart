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
import '../../domain/repositories/i_membership_type_repository.dart';
import 'membership_type_name.dart';

/// Renames a membership type.
class UpdateMembershipTypeUseCase {
  final IMembershipTypeRepository _repository;

  const UpdateMembershipTypeUseCase(this._repository);

  /// Renames type [id] within [entityId] to [name] (trimmed).
  /// Throws [MembershipTypeValidationException] for a blank or over-long
  /// name, [MembershipTypeNotFoundException] if the type does not exist, or
  /// [MembershipTypeDuplicateNameException] if the name is taken.
  Future<MembershipType> execute(String id,
          {required String entityId, required String name}) =>
      _repository.update(id, entityId: entityId, name: normaliseMembershipTypeName(name));
}
