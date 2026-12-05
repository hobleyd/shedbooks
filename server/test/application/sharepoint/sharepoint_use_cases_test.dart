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
import 'dart:typed_data';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/application/sharepoint/list_sharepoint_folder_use_case.dart';
import 'package:shedbooks_server/application/sharepoint/upload_to_sharepoint_use_case.dart';
import 'package:shedbooks_server/domain/entities/o365_sync_settings.dart';
import 'package:shedbooks_server/domain/exceptions/sharepoint_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_o365_sync_settings_repository.dart';
import 'package:shedbooks_server/domain/services/i_sharepoint_service.dart';

class MockSettingsRepository extends Mock implements IO365SyncSettingsRepository {}

class MockSharePointService extends Mock implements ISharePointService {}

void main() {
  const tEntityId = 'entity-1';
  const tSite = 'https://club.sharepoint.com/sites/Club';
  const tFolder = 'Treasurer/2026/Monthly Financial Reports/2026-10 October';
  final tSettings = O365SyncSettings(
    entityId: tEntityId,
    tenantId: 'club.onmicrosoft.com',
    clientId: 'client-guid',
    certificatePfxBase64: 'cGZ4',
    certificatePassword: 'pw',
    sharepointSiteUrl: tSite,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
  final Uint8List tPdf = Uint8List.fromList(utf8.encode('%PDF-1.7 body'));

  late MockSettingsRepository repository;
  late MockSharePointService sharePoint;

  setUp(() {
    repository = MockSettingsRepository();
    sharePoint = MockSharePointService();
    registerFallbackValue(tSettings);
    when(() => repository.find(tEntityId)).thenAnswer((_) async => tSettings);
  });

  group('ListSharePointFolderUseCase', () {
    test('lists the normalised folder in the configured site', () async {
      // Arrange
      const listing = SharePointFolderListing(exists: true, files: [SharePointFileInfo(name: 'a.pdf', webUrl: 'https://f/a.pdf', size: 1)]);
      when(() => sharePoint.listFolder(
            settings: any(named: 'settings'),
            siteUrl: any(named: 'siteUrl'),
            folderPath: any(named: 'folderPath'),
          )).thenAnswer((_) async => listing);
      final sut = ListSharePointFolderUseCase(repository, sharePoint);

      // Act
      final result = await sut.execute(entityId: tEntityId, folderPath: '/$tFolder/');

      // Assert
      expect(result, same(listing));
      verify(() => sharePoint.listFolder(
          settings: tSettings, siteUrl: tSite, folderPath: tFolder)).called(1);
    });

    test('throws not-configured when no site URL is saved', () async {
      // Arrange
      when(() => repository.find(tEntityId)).thenAnswer((_) async => O365SyncSettings(
            entityId: tEntityId,
            tenantId: 't',
            clientId: 'c',
            certificatePfxBase64: 'p',
            certificatePassword: 'pw',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ));
      final sut = ListSharePointFolderUseCase(repository, sharePoint);

      // Act
      Future<void> act() => sut.execute(entityId: tEntityId, folderPath: tFolder);

      // Assert
      await expectLater(act, throwsA(isA<SharePointNotConfiguredException>()));
    });
  });

  group('UploadToSharePointUseCase', () {
    late UploadToSharePointUseCase sut;

    setUp(() {
      sut = UploadToSharePointUseCase(repository, sharePoint);
      when(() => sharePoint.uploadFiles(
            settings: any(named: 'settings'),
            siteUrl: any(named: 'siteUrl'),
            folderPath: any(named: 'folderPath'),
            files: any(named: 'files'),
          )).thenAnswer((_) async =>
          const SharePointUploadResult(folderWebUrl: 'https://x', files: []));
    });

    test('uploads trimmed names into the normalised folder', () async {
      // Arrange
      final files = [SharePointUploadFile(name: ' Report.pdf ', bytes: tPdf)];

      // Act
      await sut.execute(entityId: tEntityId, folderPath: tFolder, files: files);

      // Assert
      final captured = verify(() => sharePoint.uploadFiles(
            settings: tSettings,
            siteUrl: tSite,
            folderPath: tFolder,
            files: captureAny(named: 'files'),
          )).captured.single as List<SharePointUploadFile>;
      expect(captured.single.name, 'Report.pdf');
    });

    test('rejects duplicate names case-insensitively', () async {
      // Arrange
      final files = [
        SharePointUploadFile(name: 'Report.pdf', bytes: tPdf),
        SharePointUploadFile(name: 'report.PDF', bytes: tPdf),
      ];

      // Act
      Future<void> act() =>
          sut.execute(entityId: tEntityId, folderPath: tFolder, files: files);

      // Assert
      await expectLater(act, throwsA(isA<SharePointValidationException>()));
    });

    test('rejects content that is not a PDF', () async {
      // Arrange
      final files = [
        SharePointUploadFile(
            name: 'Report.pdf', bytes: Uint8List.fromList(utf8.encode('<html>'))),
      ];

      // Act
      Future<void> act() =>
          sut.execute(entityId: tEntityId, folderPath: tFolder, files: files);

      // Assert
      await expectLater(act, throwsA(isA<SharePointValidationException>()));
    });

    test('rejects an empty file list without calling SharePoint', () async {
      // Arrange — no files

      // Act
      Future<void> act() =>
          sut.execute(entityId: tEntityId, folderPath: tFolder, files: const []);

      // Assert
      await expectLater(act, throwsA(isA<SharePointValidationException>()));
      verifyNever(() => repository.find(any()));
    });
  });
}
