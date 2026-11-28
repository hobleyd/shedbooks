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

import 'package:test/test.dart';

import 'package:shedbooks_server/domain/exceptions/sharepoint_exception.dart';
import 'package:shedbooks_server/domain/services/sharepoint_paths.dart';

void main() {
  final Matcher throwsValidation =
      throwsA(isA<SharePointValidationException>());

  group('SharePointPaths.normaliseSiteUrl', () {
    test('accepts /sites/ and /teams/ URLs and strips trailing slashes', () {
      // Arrange
      const sites = 'https://woodgatemensshed.sharepoint.com/sites/WoodgateMensShed/';
      const teams = 'https://club.sharepoint.com/teams/Committee';

      // Act
      final a = SharePointPaths.normaliseSiteUrl(sites);
      final b = SharePointPaths.normaliseSiteUrl(teams);

      // Assert
      expect(a, 'https://woodgatemensshed.sharepoint.com/sites/WoodgateMensShed');
      expect(b, teams);
    });

    test('rejects http, other hosts and sub-paths', () {
      // Arrange
      const bad = [
        'http://club.sharepoint.com/sites/Club',
        'https://club.sharepoint.com.evil.com/sites/Club',
        'https://club.sharepoint.com/sites/Club/Shared Documents',
        'https://club.sharepoint.com/',
      ];

      // Act & Assert
      for (final url in bad) {
        expect(() => SharePointPaths.normaliseSiteUrl(url), throwsValidation,
            reason: url);
      }
    });
  });

  group('SharePointPaths.normaliseFolderPath', () {
    test('trims segments and drops empty ones', () {
      // Arrange
      const path = ' /Treasurer/ 2026 //Monthly Financial Reports/2026-10 October/ ';

      // Act
      final result = SharePointPaths.normaliseFolderPath(path);

      // Assert
      expect(result, 'Treasurer/2026/Monthly Financial Reports/2026-10 October');
    });

    test('rejects traversal, forbidden characters and empty paths', () {
      // Arrange
      const bad = ['', ' / ', 'Treasurer/../Other', 'a/./b', 'Tre:asurer',
          'Reports#1', 'trailing.', 'a/b?'];

      // Act & Assert
      for (final path in bad) {
        expect(() => SharePointPaths.normaliseFolderPath(path), throwsValidation,
            reason: path);
      }
    });
  });

  group('SharePointPaths.normalisePdfFileName', () {
    test('accepts a PDF name with an apostrophe and trims it', () {
      // Arrange
      const name = " 2026-10 Treasurer's Financial Report.pdf ";

      // Act
      final result = SharePointPaths.normalisePdfFileName(name);

      // Assert
      expect(result, "2026-10 Treasurer's Financial Report.pdf");
    });

    test('rejects non-PDF names, separators and bare extensions', () {
      // Arrange
      const bad = ['report.docx', 'a/b.pdf', '..', '.pdf', '', 'x|y.pdf'];

      // Act & Assert
      for (final name in bad) {
        expect(() => SharePointPaths.normalisePdfFileName(name), throwsValidation,
            reason: name);
      }
    });
  });
}
