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

/// Deserialised request body for POST /membership-types and
/// PUT /membership-types/:id.
class MembershipTypeRequest {
  final String name;

  const MembershipTypeRequest({required this.name});

  /// Parses [json]; throws [FormatException] when `name` is not a string.
  factory MembershipTypeRequest.fromJson(Map<String, dynamic> json) {
    final Object? name = json['name'];
    if (name is! String) throw const FormatException('name must be a string');
    return MembershipTypeRequest(name: name);
  }
}
