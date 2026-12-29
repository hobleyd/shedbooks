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

import 'package:shedbooks_server/domain/entities/contact.dart';
import 'package:shedbooks_server/domain/exceptions/contact_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_contact_repository.dart';
import 'package:shedbooks_server/application/contact/update_contact_use_case.dart';

class MockContactRepository extends Mock implements IContactRepository {}

void main() {
  late MockContactRepository repository;
  late UpdateContactUseCase sut;

  const tId = '00000000-0000-0000-0000-000000000001';
  final tUpdated = Contact(
    id: tId,
    name: 'Acme Pty Ltd',
    contactType: ContactType.company,
    gstRegistered: true,
    abn: '51824753556',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 2, 1),
  );

  setUp(() {
    repository = MockContactRepository();
    sut = UpdateContactUseCase(repository);
    registerFallbackValue(ContactType.person);
    when(() => repository.findById(tId, entityId: any(named: 'entityId')))
        .thenAnswer((_) async => tUpdated);
  });

  group('UpdateContactUseCase', () {
    test("a member's contact can't be renamed or made a company", () async {
      // Arrange
      when(() => repository.findById(tId, entityId: 'entity-1')).thenAnswer((_) async => Contact(
            id: tId,
            name: 'Ada Lovelace',
            contactType: ContactType.person,
            gstRegistered: false,
            memberId: 'm1',
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ));

      // Act / Assert
      await expectLater(
        () => sut.execute(
            id: tId,
            entityId: 'entity-1',
            name: 'Ada King',
            contactType: ContactType.person,
            gstRegistered: false),
        throwsA(isA<ContactValidationException>()),
      );
      await expectLater(
        () => sut.execute(
            id: tId,
            entityId: 'entity-1',
            name: 'Ada Lovelace',
            contactType: ContactType.company,
            gstRegistered: false,
            abn: '51824753556'),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('updates and returns the updated entity', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: any(named: 'entityId'),
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      final result = await sut.execute(
        id: tId,
        entityId: 'entity-1',
        name: 'Acme Pty Ltd',
        contactType: ContactType.company,
        gstRegistered: true,
        abn: '51824753556',
      );

      // Assert
      expect(result, equals(tUpdated));
    });

    test('throws ContactValidationException when company ABN is missing',
        () async {
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: false,
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('throws ContactValidationException when company ABN is not 11 digits',
        () async {
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: false,
          abn: '123456',
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('throws ContactValidationException when changing person to gstRegistered true',
        () async {
      // Arrange / Act / Assert
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Jane Smith',
          contactType: ContactType.person,
          gstRegistered: true,
        ),
        throwsA(isA<ContactValidationException>()),
      );
      verifyNever(
        () => repository.update(
          id: any(named: 'id'),
          entityId: any(named: 'entityId'),
          name: any(named: 'name'),
          contactType: any(named: 'contactType'),
          gstRegistered: any(named: 'gstRegistered'),
          abn: any(named: 'abn'),
        ),
      );
    });

    test('throws ContactValidationException when name is empty', () async {
      // Arrange / Act / Assert
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: '',
          contactType: ContactType.company,
          gstRegistered: false,
          abn: '51824753556',
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('throws ContactNotFoundException propagated from repository', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: any(named: 'entityId'),
          name: any(named: 'name'),
          contactType: any(named: 'contactType'),
          gstRegistered: any(named: 'gstRegistered'),
          abn: any(named: 'abn'),
        ),
      ).thenThrow(ContactNotFoundException(tId));

      // Act / Assert
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Valid Name',
          contactType: ContactType.company,
          gstRegistered: false,
          abn: '51824753556',
        ),
        throwsA(isA<ContactNotFoundException>()),
      );
    });

    test('updates a contact to BPAY with biller code and reference', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          bsb: null,
          accountNumber: null,
          isBpay: true,
          bpayBillerCode: '123456',
          bpayReference: '9876543210',
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      await sut.execute(
        id: tId,
        entityId: 'entity-1',
        name: 'Acme Pty Ltd',
        contactType: ContactType.company,
        gstRegistered: true,
        abn: '51824753556',
        isBpay: true,
        bpayBillerCode: '123456',
        bpayReference: '9876543210',
      );

      // Assert
      verify(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          bsb: null,
          accountNumber: null,
          isBpay: true,
          bpayBillerCode: '123456',
          bpayReference: '9876543210',
        ),
      ).called(1);
    });

    test('throws ContactValidationException when BPAY contact also has BSB set',
        () async {
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          isBpay: true,
          bsb: '123456',
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('throws ContactValidationException when BPAY biller code is not 3-10 digits',
        () async {
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          isBpay: true,
          bpayBillerCode: 'abc',
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test(
        'throws ContactValidationException when biller code is set but payment method is bank transfer',
        () async {
      expect(
        () => sut.execute(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          bpayBillerCode: '123456',
        ),
        throwsA(isA<ContactValidationException>()),
      );
    });

    test('trims whitespace from address before persisting', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          address: '1 Main St\nSydney NSW 2000',
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      await sut.execute(
        id: tId,
        entityId: 'entity-1',
        name: 'Acme Pty Ltd',
        contactType: ContactType.company,
        gstRegistered: true,
        abn: '51824753556',
        address: '  1 Main St\nSydney NSW 2000  ',
      );

      // Assert
      verify(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          address: '1 Main St\nSydney NSW 2000',
        ),
      ).called(1);
    });

    test('passes null address when address is blank or omitted', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          address: null,
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      await sut.execute(
        id: tId,
        entityId: 'entity-1',
        name: 'Acme Pty Ltd',
        contactType: ContactType.company,
        gstRegistered: true,
        abn: '51824753556',
        address: '   ',
      );

      // Assert
      verify(
        () => repository.update(
          id: tId,
          entityId: 'entity-1',
          name: 'Acme Pty Ltd',
          contactType: ContactType.company,
          gstRegistered: true,
          abn: '51824753556',
          address: null,
        ),
      ).called(1);
    });
  });
}
