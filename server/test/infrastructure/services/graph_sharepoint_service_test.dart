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
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:shedbooks_server/domain/entities/o365_sync_settings.dart';
import 'package:shedbooks_server/domain/exceptions/sharepoint_exception.dart';
import 'package:shedbooks_server/domain/services/i_sharepoint_service.dart';
import 'package:shedbooks_server/infrastructure/services/graph_sharepoint_service.dart';

void main() {
  const tSite = 'https://club.sharepoint.com/sites/Club';
  const tFolder = 'Treasurer/2026/Monthly Financial Reports/2026-10 October';
  final tSettings = O365SyncSettings(
    entityId: 'entity-1',
    tenantId: 'club.onmicrosoft.com',
    clientId: 'client-guid',
    certificatePfxBase64: base64Encode(utf8.encode('fake-pfx')),
    certificatePassword: 'pw',
    sharepointSiteUrl: tSite,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  String argAfter(List<String> args, String flag) => args[args.indexOf(flag) + 1];

  GraphSharePointService serviceWith(
      Future<ProcessResult> Function(Map<String, dynamic> config, String outputPath) onPwsh) {
    return GraphSharePointService(
      scriptPath: 'scripts/sharepoint_files.ps1',
      runProcess: (executable, arguments) async {
        if (executable != 'pwsh') return ProcessResult(0, 0, '', '');
        final config = jsonDecode(
                await File(argAfter(arguments, '-ConfigPath')).readAsString())
            as Map<String, dynamic>;
        return onPwsh(config, argAfter(arguments, '-OutputPath'));
      },
    );
  }

  group('GraphSharePointService', () {
    test('listFolder passes the site and folder and reads a single-file listing with details',
        () async {
      // Arrange
      final sut = serviceWith((config, outputPath) async {
        expect(config['action'], 'list');
        expect(config['siteUrl'], tSite);
        expect(config['folderPath'], tFolder);
        expect(config['appId'], 'client-guid');
        // ConvertTo-Json unwraps a one-element array into a bare string.
        await File(outputPath).writeAsString(jsonEncode({
          'exists': true,
          'webUrl': 'https://f',
          'files': {
            'name': 'Report.pdf',
            'webUrl': 'https://f/Report.pdf',
            'size': 20480,
            'lastModified': '2026-12-05T00:40:00.0000000Z',
          },
        }));
        return ProcessResult(0, 0, '', '');
      });

      // Act
      final result = await sut.listFolder(
          settings: tSettings, siteUrl: tSite, folderPath: tFolder);

      // Assert
      expect(result.exists, isTrue);
      expect(result.fileNames, ['Report.pdf']);
      expect(result.files.single.webUrl, 'https://f/Report.pdf');
      expect(result.files.single.size, 20480);
      expect(result.files.single.lastModified, DateTime.utc(2026, 12, 5, 0, 40));
      expect(result.webUrl, 'https://f');
    });

    test('uploadFiles writes each file to a temp path and returns the links',
        () async {
      // Arrange
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.7'));
      final sut = serviceWith((config, outputPath) async {
        expect(config['action'], 'upload');
        final files = (config['files'] as List).cast<Map<String, dynamic>>();
        expect(files.single['name'], 'Report.pdf');
        expect(await File(files.single['path'] as String).readAsBytes(), bytes);
        await File(outputPath).writeAsString(jsonEncode({
          'folderWebUrl': 'https://folder',
          'files': {'name': 'Report.pdf', 'webUrl': 'https://file'},
        }));
        return ProcessResult(0, 0, '', '');
      });

      // Act
      final result = await sut.uploadFiles(
        settings: tSettings,
        siteUrl: tSite,
        folderPath: tFolder,
        files: [SharePointUploadFile(name: 'Report.pdf', bytes: bytes)],
      );

      // Assert
      expect(result.folderWebUrl, 'https://folder');
      expect(result.files.single.webUrl, 'https://file');
    });

    test('a non-zero exit becomes a SharePointServiceException with stderr',
        () async {
      // Arrange
      final sut = serviceWith((config, outputPath) async =>
          ProcessResult(0, 1, '', 'Could not open SharePoint site'));

      // Act
      Future<void> act() => sut.listFolder(
          settings: tSettings, siteUrl: tSite, folderPath: tFolder);

      // Assert
      await expectLater(
          act,
          throwsA(isA<SharePointServiceException>().having(
              (e) => e.message, 'message', contains('Could not open SharePoint site'))));
    });
  });
}
