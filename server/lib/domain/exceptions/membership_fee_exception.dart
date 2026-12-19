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

/// Base class for all membership fee domain exceptions.
sealed class MembershipFeeException implements Exception {
  final String message;
  const MembershipFeeException(this.message);

  @override
  String toString() => message;
}

/// Thrown when no active fee exists for the requested year.
final class MembershipFeeNotFoundException extends MembershipFeeException {
  final int year;
  MembershipFeeNotFoundException(this.year)
      : super('No membership fee set for $year');
}

/// Thrown when input data fails domain validation.
final class MembershipFeeValidationException extends MembershipFeeException {
  const MembershipFeeValidationException(super.message);
}
