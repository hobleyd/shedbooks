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

/// Deserialised request body for PUT /membership-fees/:year.
class SetMembershipFeeRequest {
  final int feeCents;

  const SetMembershipFeeRequest({required this.feeCents});

  /// Parses [json]; throws [FormatException] when `feeCents` is not an
  /// integer.
  factory SetMembershipFeeRequest.fromJson(Map<String, dynamic> json) {
    final Object? feeCents = json['feeCents'];
    if (feeCents is! int) {
      throw const FormatException('feeCents must be a whole number of cents');
    }
    return SetMembershipFeeRequest(feeCents: feeCents);
  }
}
