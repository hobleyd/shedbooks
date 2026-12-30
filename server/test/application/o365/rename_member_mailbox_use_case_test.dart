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

import 'package:shedbooks_server/application/o365/rename_member_mailbox_use_case.dart';
import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/entities/o365_sync_settings.dart';
import 'package:shedbooks_server/domain/exceptions/member_exception.dart';
import 'package:shedbooks_server/domain/exceptions/o365_sync_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_member_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_o365_sync_settings_repository.dart';
import 'package:shedbooks_server/domain/services/i_o365_mailbox_service.dart';

class _MockSettings extends Mock implements IO365SyncSettingsRepository {}

class _MockMembers extends Mock implements IMemberRepository {}

class _MockMailboxes extends Mock implements IO365MailboxService {}

void main() {
  late _MockSettings settings;
  late _MockMembers members;
  late _MockMailboxes mailboxes;
  late RenameMemberMailboxUseCase sut;

  final O365SyncSettings tSettings = O365SyncSettings(
    entityId: 'e',
    tenantId: 'club.onmicrosoft.com',
    clientId: 'client',
    certificatePfxBase64: 'ZmFrZQ==',
    certificatePassword: 'secret',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Member member({String? upn = 'jane.smith@club.com', String lastName = "O'Néil"}) => Member(
        id: 'm',
        entityId: 'e',
        firstName: 'Jane',
        lastName: lastName,
        etag: 'etag',
        o365MailboxUpn: upn,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  Future<void> renameCall() => mailboxes.renameMailbox(
        settings: any(named: 'settings'),
        currentAddress: any(named: 'currentAddress'),
        newAddress: any(named: 'newAddress'),
        firstName: any(named: 'firstName'),
        lastName: any(named: 'lastName'),
      );
  Future<void> saveCall() => members.setO365MailboxUpn(
        id: any(named: 'id'),
        entityId: any(named: 'entityId'),
        upn: any(named: 'upn'),
      );
  Future<RenameMailboxResult> run([String localPart = 'jane.oneil']) =>
      sut.execute(memberId: 'm', entityId: 'e', localPart: localPart);

  setUpAll(() => registerFallbackValue(tSettings));

  setUp(() {
    settings = _MockSettings();
    members = _MockMembers();
    mailboxes = _MockMailboxes();
    sut = RenameMemberMailboxUseCase(settings, members, mailboxes);
    when(() => settings.find('e')).thenAnswer((_) async => tSettings);
    when(() => members.findById('m', entityId: 'e')).thenAnswer((_) async => member());
    when(renameCall).thenAnswer((_) async {});
    when(saveCall).thenAnswer((_) async {});
  });

  test('renames within the same domain, using the saved name, then saves', () async {
    // Act
    final RenameMailboxResult result = await run(' Jane.ONeil ');

    // Assert
    expect(result.previousUpn, 'jane.smith@club.com');
    expect(result.upn, 'jane.oneil@club.com');
    verifyInOrder([
      () => mailboxes.renameMailbox(
            settings: tSettings,
            currentAddress: 'jane.smith@club.com',
            newAddress: 'jane.oneil@club.com',
            firstName: 'Jane',
            lastName: "O'Néil",
          ),
      () => members.setO365MailboxUpn(id: 'm', entityId: 'e', upn: 'jane.oneil@club.com'),
    ]);
  });

  test('keeps the saved address when O365 refuses', () async {
    // Arrange
    when(renameCall).thenThrow(const O365MailboxConflictException('taken'));

    // Act / Assert
    await expectLater(run(), throwsA(isA<O365MailboxConflictException>()));
    verifyNever(saveCall);
  });

  test('rejects unusable addresses without contacting O365', () async {
    // Act / Assert
    for (final String bad in ['', 'a b', "o'neil", '.jane', 'jane..x', 'a@b', 'é', 'a' * 65]) {
      await expectLater(run(bad), throwsA(isA<MemberValidationException>()), reason: bad);
    }
    verifyNever(renameCall);
  });

  test('rejects a member without a mailbox, an unknown member and missing settings', () async {
    // Act / Assert
    when(() => members.findById('m', entityId: 'e')).thenAnswer((_) async => member(upn: null));
    await expectLater(run(), throwsA(isA<MemberValidationException>()));
    when(() => members.findById('m', entityId: 'e')).thenAnswer((_) async => null);
    await expectLater(run(), throwsA(isA<MemberNotFoundException>()));
    when(() => settings.find('e')).thenAnswer((_) async => null);
    await expectLater(run(), throwsA(isA<O365SyncNotConfiguredException>()));
    verifyNever(renameCall);
  });

  test('suggestedO365Upn follows the current name', () {
    // Act / Assert
    expect(member().suggestedO365Upn, 'jane.oneil@club.com');
    expect(member(upn: null).suggestedO365Upn, isNull);
  });
}
