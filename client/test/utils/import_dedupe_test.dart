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
import 'package:shedbooks_client/utils/import_dedupe.dart';

void main() {
  String fp(String s) => s;

  group('splitOutExisting', () {
    test('keeps two identical-looking lines from the same file', () {
      // Arrange — two $800 donations, same day, no receipt number.
      const items = ['2025-02-27|donations|Import|80000', '2025-02-27|donations|Import|80000'];

      // Act
      final result = splitOutExisting(items, fp, const []);

      // Assert
      expect(result.toImport, hasLength(2));
      expect(result.duplicates, 0);
    });

    test('a re-run imports only what is missing, counting multiplicity', () {
      // Arrange — the file has the pair, the database has one of them.
      const items = ['a', 'a', 'b'];
      const existing = ['a', 'b'];

      // Act
      final result = splitOutExisting(items, fp, existing);

      // Assert
      expect(result.toImport, ['a']);
      expect(result.duplicates, 2);
    });

    test('re-running a complete import adds nothing', () {
      // Arrange
      const items = ['a', 'a', 'b'];

      // Act
      final result = splitOutExisting(items, fp, items);

      // Assert
      expect(result.toImport, isEmpty);
      expect(result.duplicates, 3);
    });
  });
}
