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

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/application/o365/save_o365_sync_settings_use_case.dart';
import 'package:shedbooks_server/domain/entities/o365_sync_settings.dart';
import 'package:shedbooks_server/domain/exceptions/o365_sync_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_o365_sync_settings_repository.dart';

class MockO365SyncSettingsRepository extends Mock
    implements IO365SyncSettingsRepository {}

void main() {
  late MockO365SyncSettingsRepository repository;
  late SaveO365SyncSettingsUseCase sut;

  const tEntityId = 'entity-1';
  const tSite = 'https://club.sharepoint.com/sites/Club';
  final tExisting = O365SyncSettings(
    entityId: tEntityId,
    tenantId: 'club.onmicrosoft.com',
    clientId: 'client-guid',
    certificatePfxBase64: 'b2xkLXBmeA==',
    certificatePassword: 'old-password',
    sharepointSiteUrl: tSite,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  setUp(() {
    repository = MockO365SyncSettingsRepository();
    sut = SaveO365SyncSettingsUseCase(repository);
    registerFallbackValue(tExisting);
    when(() => repository.find(tEntityId)).thenAnswer((_) async => tExisting);
    when(() => repository.save(any())).thenAnswer((_) async => tExisting);
  });

  Future<O365SyncSettings> saveWith(String? siteUrl) async {
    await sut.execute(
      entityId: tEntityId,
      tenantId: 'club.onmicrosoft.com',
      clientId: 'client-guid',
      sharepointSiteUrl: siteUrl,
    );
    return verify(() => repository.save(captureAny())).captured.single
        as O365SyncSettings;
  }

  group('SaveO365SyncSettingsUseCase SharePoint site URL', () {
    test('keeps the saved site when none is submitted', () async {
      // Arrange — setUp

      // Act
      final saved = await saveWith(null);

      // Assert
      expect(saved.sharepointSiteUrl, equals(tSite));
    });

    test('clears the site when a blank one is submitted', () async {
      // Arrange — setUp

      // Act
      final saved = await saveWith('  ');

      // Assert
      expect(saved.sharepointSiteUrl, isNull);
    });

    test('saves a new site with its trailing slash removed', () async {
      // Arrange — setUp

      // Act
      final saved =
          await saveWith(' https://club.sharepoint.com/sites/Treasury/ ');

      // Assert
      expect(saved.sharepointSiteUrl,
          equals('https://club.sharepoint.com/sites/Treasury'));
    });

    test('rejects a URL that is not a SharePoint site', () async {
      // Arrange — setUp

      // Act
      Future<void> act() => sut.execute(
            entityId: tEntityId,
            tenantId: 'club.onmicrosoft.com',
            clientId: 'client-guid',
            sharepointSiteUrl: 'https://evil.example.com/sites/Club',
          );

      // Assert
      await expectLater(act, throwsA(isA<O365SyncValidationException>()));
      verifyNever(() => repository.save(any()));
    });
  });
}
