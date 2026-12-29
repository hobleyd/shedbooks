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
import 'package:shedbooks_server/domain/repositories/i_invoice_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_transaction_repository.dart';
import 'package:shedbooks_server/application/contact/delete_contact_use_case.dart';

class MockContactRepository extends Mock implements IContactRepository {}

class MockTransactionRepository extends Mock implements ITransactionRepository {}

class MockInvoiceRepository extends Mock implements IInvoiceRepository {}

void main() {
  late MockContactRepository repository;
  late MockTransactionRepository transactions;
  late MockInvoiceRepository invoices;
  late DeleteContactUseCase sut;

  const tId = '00000000-0000-0000-0000-000000000001';
  const tEntityId = 'entity-1';
  final tContact = Contact(
    id: tId,
    name: 'Acme Corp',
    contactType: ContactType.company,
    gstRegistered: true,
    abn: '51824753556',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  setUp(() {
    repository = MockContactRepository();
    transactions = MockTransactionRepository();
    invoices = MockInvoiceRepository();
    when(() => invoices.hasInvoicesForContact(tId, entityId: tEntityId))
        .thenAnswer((_) async => false);
    sut = DeleteContactUseCase(repository, transactions, invoices);
  });

  group('DeleteContactUseCase', () {
    test('calls repository delete when contact exists and has no transactions',
        () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId))
          .thenAnswer((_) async => tContact);
      when(() => transactions.hasTransactions(tId, entityId: tEntityId))
          .thenAnswer((_) async => false);
      when(() => repository.delete(tId, entityId: tEntityId))
          .thenAnswer((_) async {});

      // Act
      await sut.execute(tId, entityId: tEntityId);

      // Assert
      verify(() => repository.delete(tId, entityId: tEntityId)).called(1);
    });

    test('throws ContactHasTransactionsException when contact has transactions',
        () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId))
          .thenAnswer((_) async => tContact);
      when(() => transactions.hasTransactions(tId, entityId: tEntityId))
          .thenAnswer((_) async => true);

      // Act / Assert
      expect(
        () => sut.execute(tId, entityId: tEntityId),
        throwsA(isA<ContactInUseException>()),
      );
      verifyNever(
        () => repository.delete(any(), entityId: any(named: 'entityId')),
      );
    });

    test('throws ContactInUseException when contact has invoices', () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId))
          .thenAnswer((_) async => tContact);
      when(() => transactions.hasTransactions(tId, entityId: tEntityId))
          .thenAnswer((_) async => false);
      when(() => invoices.hasInvoicesForContact(tId, entityId: tEntityId))
          .thenAnswer((_) async => true);

      // Act / Assert
      await expectLater(
        () => sut.execute(tId, entityId: tEntityId),
        throwsA(isA<ContactInUseException>()),
      );
      verifyNever(() => repository.delete(any(), entityId: any(named: 'entityId')));
    });

    test("refuses to delete a member's contact", () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId)).thenAnswer((_) async => Contact(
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
        () => sut.execute(tId, entityId: tEntityId),
        throwsA(isA<ContactMemberConflictException>()),
      );
      verifyNever(() => repository.delete(any(), entityId: any(named: 'entityId')));
    });

    test('throws ContactNotFoundException when contact does not exist',
        () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId))
          .thenAnswer((_) async => null);

      // Act / Assert
      expect(
        () => sut.execute(tId, entityId: tEntityId),
        throwsA(isA<ContactNotFoundException>()),
      );
      verifyNever(
        () => repository.delete(any(), entityId: any(named: 'entityId')),
      );
    });
  });
}
