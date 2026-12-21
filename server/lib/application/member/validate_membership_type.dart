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
import '../../domain/exceptions/member_exception.dart';
import '../../domain/repositories/i_membership_type_repository.dart';

/// Throws [MemberValidationException] unless [membershipTypeId] is null or
/// names an active membership type of [entityId] — a member must never be
/// pointed at another entity's (or a deleted) type.
Future<void> validateMembershipType(
  IMembershipTypeRepository membershipTypes,
  String? membershipTypeId, {
  required String entityId,
}) async {
  if (membershipTypeId == null) return;
  final MembershipType? type =
      await membershipTypes.findById(membershipTypeId, entityId: entityId);
  if (type == null) {
    throw const MemberValidationException('Unknown membership type');
  }
}
