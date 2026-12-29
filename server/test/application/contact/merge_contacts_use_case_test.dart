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

import 'package:shedbooks_server/application/contact/merge_contacts_use_case.dart';
import 'package:shedbooks_server/domain/entities/contact.dart';
import 'package:shedbooks_server/domain/exceptions/contact_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_contact_repository.dart';

class MockContactRepository extends Mock implements IContactRepository {}

Contact _contact(
  String id, {
  ContactType type = ContactType.person,
  String? bsb,
  String? account,
  bool isBpay = false,
  String? biller,
  String? reference,
  String? address,
  String? memberId,
}) =>
    Contact(
      id: id,
      name: 'Name $id',
      contactType: type,
      gstRegistered: false,
      bsb: bsb,
      accountNumber: account,
      isBpay: isBpay,
      bpayBillerCode: biller,
      bpayReference: reference,
      address: address,
      memberId: memberId,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late MockContactRepository contacts;
  late MergeContactsUseCase sut;

  const String tEntityId = 'entity-1';

  setUpAll(() => registerFallbackValue(_contact('fallback')));

  setUp(() {
    contacts = MockContactRepository();
    sut = MergeContactsUseCase(contacts);
    when(() => contacts.findById(any(), entityId: tEntityId)).thenAnswer((_) async => null);
    when(() => contacts.merge(
          entityId: tEntityId,
          kept: any(named: 'kept'),
          mergeIds: any(named: 'mergeIds'),
        )).thenAnswer((i) async => i.namedArguments[#kept] as Contact);
  });

  void given(List<Contact> all) {
    for (final Contact c in all) {
      when(() => contacts.findById(c.id, entityId: tEntityId)).thenAnswer((_) async => c);
    }
  }

  Future<({Contact kept, List<String> mergedNames, String? paymentDetailsFrom})> merge(
          String keepId, List<String> mergeIds) =>
      sut.execute(keepId: keepId, mergeIds: mergeIds, entityId: tEntityId);

  void verifyNoMerge() => verifyNever(() => contacts.merge(
        entityId: any(named: 'entityId'),
        kept: any(named: 'kept'),
        mergeIds: any(named: 'mergeIds'),
      ));

  group('MergeContactsUseCase', () {
    test('merges every contact once and returns their names', () async {
      // Arrange
      given([_contact('a'), _contact('b'), _contact('c')]);

      // Act
      final result = await merge('a', ['b', 'c', 'b']);

      // Assert
      expect(result.kept.id, 'a');
      expect(result.mergedNames, ['Name b', 'Name c']);
      verify(() => contacts.merge(
          entityId: tEntityId, kept: any(named: 'kept'), mergeIds: ['b', 'c'])).called(1);
    });

    test('a survivor without bank details takes them from the merged contact', () async {
      // Arrange
      given([_contact('a'), _contact('b'), _contact('c', bsb: '062000', account: '12345678')]);

      // Act
      final result = await merge('a', ['b', 'c']);

      // Assert
      expect(result.kept.name, 'Name a');
      expect((result.kept.bsb, result.kept.accountNumber), ('062000', '12345678'));
      expect(result.paymentDetailsFrom, 'Name c');
    });

    test('BPAY details are carried over as a set', () async {
      // Arrange
      given([
        _contact('a', bsb: '062000'), // incomplete, so it can't be paid
        _contact('b', isBpay: true, biller: '1234', reference: '99'),
      ]);

      // Act
      final Contact kept = (await merge('a', ['b'])).kept;

      // Assert
      expect(
        (kept.isBpay, kept.bpayBillerCode, kept.bpayReference, kept.bsb),
        (true, '1234', '99', null),
      );
    });

    test('a survivor with its own bank details keeps them', () async {
      // Arrange
      given([
        _contact('a', bsb: '062000', account: '11111111'),
        _contact('b', bsb: '063000', account: '22222222'),
      ]);

      // Act
      final result = await merge('a', ['b']);

      // Assert
      expect((result.kept.bsb, result.kept.accountNumber), ('062000', '11111111'));
      expect(result.paymentDetailsFrom, isNull);
    });

    test('a missing address is filled, an existing one is kept', () async {
      // Arrange
      given([
        _contact('a'),
        _contact('b', address: '1 High St'),
        _contact('c', address: '2 Low St'),
      ]);

      // Act / Assert
      expect((await merge('a', ['b'])).kept.address, '1 High St');
      expect((await merge('c', ['b'])).kept.address, '2 Low St');
    });

    test('refuses to combine two members', () async {
      // Arrange
      given([_contact('a', memberId: 'm1'), _contact('b', memberId: 'm2')]);

      // Act / Assert
      await expectLater(() => merge('a', ['b']), throwsA(isA<ContactMemberConflictException>()));
      verifyNoMerge();
    });

    test('refuses to merge a member into a company', () async {
      // Arrange
      given([_contact('a', type: ContactType.company), _contact('b', memberId: 'm1')]);

      // Act / Assert
      await expectLater(() => merge('a', ['b']), throwsA(isA<ContactMemberConflictException>()));
      verifyNoMerge();
    });

    test('throws ContactNotFoundException when either contact does not exist', () async {
      // Arrange
      given([_contact('a')]);

      // Act / Assert
      await expectLater(() => merge('zz', ['a']), throwsA(isA<ContactNotFoundException>()));
      await expectLater(() => merge('a', ['zz']), throwsA(isA<ContactNotFoundException>()));
      verifyNoMerge();
    });
  });
}
