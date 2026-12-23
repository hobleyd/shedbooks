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
import 'package:shedbooks_client/models/gl_pair_filter.dart';

GeneralLedgerEntry _gl(String id, GlDirection direction, {String? parentId}) =>
    GeneralLedgerEntry(
      id: id,
      label: id,
      description: id,
      gstApplicable: false,
      direction: direction,
      parentId: parentId,
    );

void main() {
  final List<GeneralLedgerEntry> all = [
    _gl('inc', GlDirection.moneyIn),
    _gl('inc-child', GlDirection.moneyIn, parentId: 'inc'),
    _gl('inc-grandchild', GlDirection.moneyIn, parentId: 'inc-child'),
    _gl('exp', GlDirection.moneyOut),
    _gl('exp-child', GlDirection.moneyOut, parentId: 'exp'),
    _gl('other', GlDirection.moneyOut),
  ];

  group('glIdsWithDescendants', () {
    test('returns the roots plus every descendant', () {
      // Arrange
      final Set<String> roots = {'inc'};

      // Act
      final Set<String> ids = glIdsWithDescendants(roots, all);

      // Assert
      expect(ids, {'inc', 'inc-child', 'inc-grandchild'});
    });

    test('returns just the root for an account with no children', () {
      // Arrange
      final Set<String> roots = {'other'};

      // Act
      final Set<String> ids = glIdsWithDescendants(roots, all);

      // Assert
      expect(ids, {'other'});
    });
  });

  group('GlPairFilter.rollUp', () {
    test('rolls up sub-accounts on both the income and expense side', () {
      // Arrange
      final GeneralLedgerEntry income = all.firstWhere((g) => g.id == 'inc');
      final GeneralLedgerEntry expense = all.firstWhere((g) => g.id == 'exp');

      // Act
      final GlPairFilter filter =
          GlPairFilter.rollUp(incomeGl: income, expenseGl: expense, all: all);

      // Assert
      expect(filter.incomeGlIds, {'inc', 'inc-child', 'inc-grandchild'});
      expect(filter.expenseGlIds, {'exp', 'exp-child'});
      expect(filter.matches('inc-grandchild'), isTrue);
      expect(filter.matches('exp-child'), isTrue);
      expect(filter.matches('other'), isFalse);
    });
  });
}
