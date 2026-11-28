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

import 'dart:convert';

import 'package:test/test.dart';

import 'package:shedbooks_server/presentation/dto/sharepoint_upload_request.dart';

void main() {
  group('SharePointUploadRequest.fromJson', () {
    test('decodes the folder and base64 file content', () {
      // Arrange
      final json = {
        'folder': 'Treasurer/2026',
        'files': [
          {'name': 'a.pdf', 'contentBase64': base64Encode(utf8.encode('%PDF-'))},
        ],
      };

      // Act
      final dto = SharePointUploadRequest.fromJson(json);

      // Assert
      expect(dto.folder, 'Treasurer/2026');
      expect(dto.files.single.name, 'a.pdf');
      expect(utf8.decode(dto.files.single.bytes), '%PDF-');
    });

    test('rejects invalid base64 and missing fields', () {
      // Arrange
      final badContent = {
        'folder': 'x',
        'files': [
          {'name': 'a.pdf', 'contentBase64': '***'},
        ],
      };
      final noFiles = {'folder': 'x'};

      // Act & Assert
      expect(() => SharePointUploadRequest.fromJson(badContent),
          throwsFormatException);
      expect(() => SharePointUploadRequest.fromJson(noFiles), throwsFormatException);
    });
  });
}
