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

import 'package:flutter_test/flutter_test.dart';

import 'package:shedbooks_client/models/membership_type_entry.dart';

void main() {
  group('MembershipTypeEntry', () {
    test('fromJson reads id, name and member count', () {
      // Arrange / Act
      final MembershipTypeEntry e = MembershipTypeEntry.fromJson(
          {'id': 't1', 'name': 'Honorary', 'memberCount': 3});

      // Assert
      expect((e.id, e.name, e.memberCount), ('t1', 'Honorary', 3));
    });

    test('fromJson defaults a missing member count to 0', () {
      // Arrange / Act
      final MembershipTypeEntry e =
          MembershipTypeEntry.fromJson({'id': 't1', 'name': 'Ordinary'});

      // Assert
      expect(e.memberCount, 0);
    });

    test('nameOf finds the name, or null for no or an unknown id', () {
      // Arrange
      const List<MembershipTypeEntry> types = [
        MembershipTypeEntry(id: 't1', name: 'Ordinary'),
        MembershipTypeEntry(id: 't2', name: 'Associate'),
      ];

      // Act / Assert
      expect(MembershipTypeEntry.nameOf(types, 't2'), 'Associate');
      expect(MembershipTypeEntry.nameOf(types, null), isNull);
      expect(MembershipTypeEntry.nameOf(types, 'gone'), isNull);
    });
  });
}
