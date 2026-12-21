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

/// Base class for all membership type domain exceptions.
sealed class MembershipTypeException implements Exception {
  final String message;
  const MembershipTypeException(this.message);

  @override
  String toString() => message;
}

/// Thrown when no active membership type has the requested id.
final class MembershipTypeNotFoundException extends MembershipTypeException {
  final String id;
  MembershipTypeNotFoundException(this.id)
      : super('Membership type not found: $id');
}

/// Thrown when input data fails domain validation.
final class MembershipTypeValidationException extends MembershipTypeException {
  const MembershipTypeValidationException(super.message);
}

/// Thrown when another active type already has the same name.
final class MembershipTypeDuplicateNameException extends MembershipTypeException {
  final String name;
  MembershipTypeDuplicateNameException(this.name)
      : super('A membership type named "$name" already exists');
}

/// Thrown when deleting a type that active members are still assigned.
final class MembershipTypeInUseException extends MembershipTypeException {
  final int memberCount;
  MembershipTypeInUseException(String name, this.memberCount)
      : super('"$name" is assigned to $memberCount member(s) — '
            'change their membership type first');
}
