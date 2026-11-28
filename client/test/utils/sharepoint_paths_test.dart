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
import 'package:shedbooks_client/utils/sharepoint_paths.dart';

void main() {
  group('SharePointPaths defaults', () {
    test('monthlyReportFolder uses the year, zero-padded month and month name', () {
      // Arrange
      const year = 2026;
      const month = 3;

      // Act
      final folder = SharePointPaths.monthlyReportFolder(year, month);

      // Assert
      expect(folder, 'Treasurer/2026/Monthly Financial Reports/2026-03 March');
    });

    test('monthlyReportFileName is a valid PDF name', () {
      // Arrange & Act
      final name = SharePointPaths.monthlyReportFileName(2026, 10);

      // Assert
      expect(name, "2026-10 Treasurer's Financial Report.pdf");
      expect(SharePointPaths.pdfFileNameError(name), isNull);
    });
  });

  group('SharePointPaths validation', () {
    test('folderError accepts the default and rejects traversal or bad characters', () {
      // Arrange
      final good = SharePointPaths.monthlyReportFolder(2026, 10);

      // Act & Assert
      expect(SharePointPaths.folderError(good), isNull);
      expect(SharePointPaths.folderError(' / '), isNotNull);
      expect(SharePointPaths.folderError('Treasurer/../x'), isNotNull);
      expect(SharePointPaths.folderError('Tre:asurer'), isNotNull);
    });

    test('pdfFileNameError rejects non-PDF names and separators', () {
      // Arrange
      const bad = ['statement.docx', 'a/b.pdf', '.pdf', '', 'x#1.pdf'];

      // Act & Assert
      for (final name in bad) {
        expect(SharePointPaths.pdfFileNameError(name), isNotNull, reason: name);
      }
      expect(SharePointPaths.pdfFileNameError('Statement Oct.PDF'), isNull);
    });

    test('normaliseFolder trims segments and drops empty ones', () {
      // Arrange
      const folder = ' /Treasurer/ 2026 // x/ ';

      // Act
      final result = SharePointPaths.normaliseFolder(folder);

      // Assert
      expect(result, 'Treasurer/2026/x');
    });
  });
}
