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
import 'package:shedbooks_client/models/general_ledger_entry.dart';
import 'package:shedbooks_client/utils/cashflow_manager_parser.dart';

void main() {
  GeneralLedgerEntry gl(String id, String label, String description, GlDirection d) =>
      GeneralLedgerEntry(
        id: id,
        label: label,
        description: description,
        gstApplicable: false,
        direction: d,
      );

  CashflowManagerRow row(String code, String name, int cents, {bool credit = false}) =>
      CashflowManagerRow(
        date: '2025-03-01',
        ref: '',
        description: 'narrative',
        externalCode: code,
        externalName: name,
        amountCents: cents,
        gstCents: 0,
        guessedCredit: credit,
      );

  final accounts = [
    gl('interest', '4-5020-10', 'Bank Interest', GlDirection.moneyIn),
    gl('rent', '6-0400-30', 'Rent', GlDirection.moneyOut),
    gl('rates', '6-0400-40', 'Rates', GlDirection.moneyOut),
  ];

  group('proposeCfmMappings', () {
    test('uses a saved mapping even when it is the opposite direction to the guess', () {
      // Arrange — CFM files term-deposit interest "199" under Money Out.
      final rows = [row('199', 'Interest Received', 97000)];

      // Act
      final result = proposeCfmMappings(rows, {'199': 'interest'}, accounts);

      // Assert
      expect(result.single.glId, 'interest');
      expect(result.single.source, CfmMappingSource.saved);
    });

    test('falls back to a suggestion when the saved account no longer exists', () {
      // Arrange
      final rows = [row('6-0550', 'Rates', 1500)];

      // Act
      final result = proposeCfmMappings(rows, {'6-0550': 'deleted-account'}, accounts);

      // Assert
      expect(result.single.glId, 'rates');
      expect(result.single.source, CfmMappingSource.suggested);
    });

    test('groups rows per code in code order with counts and totals', () {
      // Arrange
      final rows = [
        row('6-0180', 'Rental charges', 5000),
        row('4-9999', 'Something unknown', 100, credit: true),
        row('6-0180', 'Rental charges', 6100),
      ];

      // Act
      final result = proposeCfmMappings(rows, {'6-0180': 'rent'}, accounts);

      // Assert
      expect(result.map((p) => p.code), ['4-9999', '6-0180']);
      expect(result[1].occurrences, 2);
      expect(result[1].totalGrossCents, 11100);
      expect(result[0].guessedDirection, GlDirection.moneyIn);
    });

    test('splits a code used under two CFM names into per-name keys', () {
      // Arrange — 6-0170 is both building maintenance and cleaning in CFM.
      final cleaning = gl('cleaning', '6-0110-10', 'Cleaning', GlDirection.moneyOut);
      final building = gl('building', '6-0170', 'Building Maintenance', GlDirection.moneyOut);
      final rows = [
        row('6-0170', 'Building repair and maintenance expenses', 1000),
        row('6-0170', 'Cleaning Expenses - General', 200),
        row('6-0180', 'Rental charges', 5000),
      ];
      final saved = {
        '6-0170': 'building',
        '6-0170|Cleaning Expenses - General': 'cleaning',
      };

      // Act
      final result = proposeCfmMappings(rows, saved, [...accounts, cleaning, building]);
      final keys = cfmMultiNameCodes(rows);

      // Assert
      expect(result.map((p) => p.code), [
        '6-0170|Building repair and maintenance expenses',
        '6-0170|Cleaning Expenses - General',
        '6-0180',
      ]);
      expect(result[0].glId, 'building'); // falls back to the bare code
      expect(result[1].glId, 'cleaning');
      expect(cfmMappingKey(rows[2], keys), '6-0180');
    });
  });
}
