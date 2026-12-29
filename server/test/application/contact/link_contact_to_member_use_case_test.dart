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

import 'package:shedbooks_server/application/contact/link_contact_to_member_use_case.dart';
import 'package:shedbooks_server/application/contact/merge_contacts_use_case.dart';
import 'package:shedbooks_server/domain/entities/contact.dart';
import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/exceptions/contact_exception.dart';
import 'package:shedbooks_server/domain/exceptions/member_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_contact_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_member_repository.dart';

class MockContactRepository extends Mock implements IContactRepository {}

class MockMemberRepository extends Mock implements IMemberRepository {}

Contact _contact(String id, {ContactType type = ContactType.person, String? memberId}) => Contact(
      id: id,
      name: 'Name $id',
      contactType: type,
      gstRegistered: false,
      memberId: memberId,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

Member _member({String? contactId}) => Member(
      id: 'm1',
      entityId: 'e1',
      contactId: contactId,
      firstName: 'Ada',
      lastName: 'Lovelace',
      etag: 'x',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late MockContactRepository contacts;
  late MockMemberRepository members;
  late LinkContactToMemberUseCase sut;

  setUpAll(() => registerFallbackValue(_contact('fallback')));

  setUp(() {
    contacts = MockContactRepository();
    members = MockMemberRepository();
    sut = LinkContactToMemberUseCase(contacts, members, MergeContactsUseCase(contacts));
    when(() => contacts.findById(any(), entityId: 'e1')).thenAnswer((_) async => null);
    when(() => members.findById(any(), entityId: 'e1')).thenAnswer((_) async => null);
  });

  void given(List<Contact> all, Member member) {
    for (final Contact c in all) {
      when(() => contacts.findById(c.id, entityId: 'e1')).thenAnswer((_) async => c);
    }
    when(() => members.findById('m1', entityId: 'e1')).thenAnswer((_) async => member);
  }

  Future<({Contact contact, bool merged})> link() =>
      sut.execute(contactId: 'payer', memberId: 'm1', entityId: 'e1');

  test('links directly when the member has no contact yet', () async {
    // Arrange
    given([_contact('payer')], _member());
    when(() => contacts.linkToMember(entityId: 'e1', contactId: 'payer', memberId: 'm1'))
        .thenAnswer((_) async => _contact('payer', memberId: 'm1'));

    // Act
    final result = await link();

    // Assert
    expect(result.contact.memberId, 'm1');
    expect(result.merged, isFalse);
  });

  test("merges into the member's own contact when there is one", () async {
    // Arrange
    given([_contact('payer'), _contact('own', memberId: 'm1')], _member(contactId: 'own'));
    when(() => contacts.merge(entityId: 'e1', kept: any(named: 'kept'), mergeIds: ['payer']))
        .thenAnswer((i) async => i.namedArguments[#kept] as Contact);

    // Act
    final result = await link();

    // Assert
    expect(result.contact.id, 'own');
    expect(result.merged, isTrue);
  });

  test('does nothing when already linked', () async {
    // Arrange
    given([_contact('payer', memberId: 'm1')], _member(contactId: 'payer'));

    // Act / Assert
    expect((await link()).merged, isFalse);
  });

  test("refuses a company or another member's contact", () async {
    // Arrange / Act / Assert
    given([_contact('payer', type: ContactType.company)], _member());
    await expectLater(link, throwsA(isA<ContactMemberConflictException>()));
    given([_contact('payer', memberId: 'm2')], _member());
    await expectLater(link, throwsA(isA<ContactMemberConflictException>()));
  });

  test('throws when the contact or member does not exist', () async {
    // Arrange / Act / Assert
    await expectLater(link, throwsA(isA<ContactNotFoundException>()));
    when(() => contacts.findById('payer', entityId: 'e1'))
        .thenAnswer((_) async => _contact('payer'));
    await expectLater(link, throwsA(isA<MemberNotFoundException>()));
  });
}
