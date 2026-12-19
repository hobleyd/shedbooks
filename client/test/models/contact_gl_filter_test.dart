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
import 'package:shedbooks_client/models/contact_gl_filter.dart';
import 'package:shedbooks_client/models/general_ledger_entry.dart';

GeneralLedgerEntry _gl(String id, String label, {String? parentId}) => GeneralLedgerEntry(
      id: id,
      label: label,
      description: label,
      gstApplicable: false,
      direction: GlDirection.moneyIn,
      parentId: parentId,
    );

void main() {
  group('ContactGlFilter.glIdsUnder', () {
    test('returns the account and all its descendants', () {
      // Arrange
      final List<GeneralLedgerEntry> all = [
        _gl('grandchild', '4-2010-92', parentId: 'child'),
        _gl('root', '4-2010-90'),
        _gl('child', '4-2010-91', parentId: 'root'),
        _gl('other', '4-3000-00'),
      ];

      // Act
      final Set<String> ids = ContactGlFilter.glIdsUnder('4-2010-90', all);

      // Assert
      expect(ids, {'root', 'child', 'grandchild'});
    });

    test('is empty when no account has the label', () {
      // Arrange
      final List<GeneralLedgerEntry> all = [_gl('other', '4-3000-00')];

      // Act
      final Set<String> ids = ContactGlFilter.glIdsUnder('4-2010-90', all);

      // Assert
      expect(ids, isEmpty);
    });
  });

  group('ContactGlFilter.matches', () {
    const ContactGlFilter filter = ContactGlFilter(
      contactIds: {'c1', 'c9'},
      glIds: {'gl1'},
      title: 'David Hobley — Membership',
      year: 2026,
    );

    test('matches a listed contact on a listed account', () {
      // Arrange / Act
      final bool result = filter.matches('c9', 'gl1');

      // Assert
      expect(result, isTrue);
    });

    test('rejects another contact or another account', () {
      // Arrange / Act
      final bool otherContact = filter.matches('c2', 'gl1');
      final bool otherAccount = filter.matches('c1', 'gl2');

      // Assert
      expect(otherContact, isFalse);
      expect(otherAccount, isFalse);
    });
  });
}
