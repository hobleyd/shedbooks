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

import '../../domain/exceptions/membership_type_exception.dart';

/// Longest name a membership type may have.
const int membershipTypeNameMaxLength = 100;

/// Returns [name] trimmed, or throws [MembershipTypeValidationException]
/// when it is blank or longer than [membershipTypeNameMaxLength].
String normaliseMembershipTypeName(String name) {
  final String trimmed = name.trim();
  if (trimmed.isEmpty) {
    throw const MembershipTypeValidationException('Name must not be empty');
  }
  if (trimmed.length > membershipTypeNameMaxLength) {
    throw const MembershipTypeValidationException(
        'Name must be at most $membershipTypeNameMaxLength characters');
  }
  return trimmed;
}
