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
import 'package:shedbooks_client/models/membership_fee_entry.dart';

void main() {
  group('MembershipFeeEntry', () {
    test('fromJson reads year and feeCents', () {
      // Arrange
      final Map<String, dynamic> json = {'id': 'x', 'year': 2027, 'feeCents': 7000};

      // Act
      final MembershipFeeEntry entry = MembershipFeeEntry.fromJson(json);

      // Assert
      expect(entry.year, 2027);
      expect(entry.feeCents, 7000);
    });

    test('formatDollars drops cents for whole dollars and keeps two places otherwise', () {
      // Arrange / Act / Assert
      expect(MembershipFeeEntry.formatDollars(7000), '70');
      expect(MembershipFeeEntry.formatDollars(6550), '65.50');
      expect(MembershipFeeEntry.formatDollars(0), '0');
    });

    test('parseDollars converts valid amounts to cents', () {
      // Arrange / Act / Assert
      expect(MembershipFeeEntry.parseDollars('60'), 6000);
      expect(MembershipFeeEntry.parseDollars(' 65.5 '), 6550);
      expect(MembershipFeeEntry.parseDollars('65.05'), 6505);
      expect(MembershipFeeEntry.parseDollars('0'), 0);
    });

    test('parseDollars rejects malformed amounts', () {
      // Arrange / Act / Assert
      for (final String bad in ['', '.', '70.', '70.123', '-5', '1.2.3', 'abc']) {
        expect(MembershipFeeEntry.parseDollars(bad), isNull, reason: bad);
      }
    });
  });
}
