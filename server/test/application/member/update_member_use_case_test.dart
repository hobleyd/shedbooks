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

import 'package:shedbooks_server/application/member/update_member_use_case.dart';
import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/exceptions/member_exception.dart';
import 'package:shedbooks_server/domain/entities/membership_type.dart';
import 'package:shedbooks_server/domain/repositories/i_member_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_type_repository.dart';

class MockMemberRepository extends Mock implements IMemberRepository {}

class MockMembershipTypeRepository extends Mock implements IMembershipTypeRepository {}

const String tTypeId = '00000000-0000-0000-0000-0000000000a1';
final MembershipType tType = MembershipType(
  id: tTypeId,
  name: 'Ordinary',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  late MockMemberRepository repository;
  late MockMembershipTypeRepository membershipTypes;
  late UpdateMemberUseCase sut;

  const tId = '00000000-0000-0000-0000-000000000001';
  const tEntityId = 'entity-1';
  final tMember = Member(
    id: tId,
    entityId: tEntityId,
    firstName: 'Ron',
    lastName: 'Anderson',
    membershipStatus: '2026',
    etag: 'new-etag',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 6, 20),
  );

  setUp(() {
    repository = MockMemberRepository();
    membershipTypes = MockMembershipTypeRepository();
    sut = UpdateMemberUseCase(repository, membershipTypes);
    when(
      () => repository.update(
        id: any(named: 'id'),
        entityId: any(named: 'entityId'),
        firstName: any(named: 'firstName'),
        lastName: any(named: 'lastName'),
        dateJoined: any(named: 'dateJoined'),
        membershipStatus: any(named: 'membershipStatus'),
        streetAddress: any(named: 'streetAddress'),
        poBox: any(named: 'poBox'),
        email: any(named: 'email'),
        phone: any(named: 'phone'),
        dateOfBirth: any(named: 'dateOfBirth'),
        emergencyContactName: any(named: 'emergencyContactName'),
        emergencyContactPhone: any(named: 'emergencyContactPhone'),
      ),
    ).thenAnswer((_) async => tMember);
  });

  group('UpdateMemberUseCase', () {
    test('updates and returns the member', () async {
      final result = await sut.execute(
          id: tId, entityId: tEntityId, firstName: 'Ron', lastName: 'Anderson');

      expect(result, equals(tMember));
      verify(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          firstName: 'Ron',
          lastName: 'Anderson',
          dateJoined: any(named: 'dateJoined'),
          membershipStatus: any(named: 'membershipStatus'),
          streetAddress: any(named: 'streetAddress'),
          poBox: any(named: 'poBox'),
          email: any(named: 'email'),
          phone: any(named: 'phone'),
          dateOfBirth: any(named: 'dateOfBirth'),
          emergencyContactName: any(named: 'emergencyContactName'),
        emergencyContactPhone: any(named: 'emergencyContactPhone'),
        ),
      ).called(1);
    });

    test('trims names before persisting', () async {
      await sut.execute(
          id: tId,
          entityId: tEntityId,
          firstName: '  Ron  ',
          lastName: '  Anderson  ');

      verify(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          firstName: 'Ron',
          lastName: 'Anderson',
          dateJoined: any(named: 'dateJoined'),
          membershipStatus: any(named: 'membershipStatus'),
          streetAddress: any(named: 'streetAddress'),
          poBox: any(named: 'poBox'),
          email: any(named: 'email'),
          phone: any(named: 'phone'),
          dateOfBirth: any(named: 'dateOfBirth'),
          emergencyContactName: any(named: 'emergencyContactName'),
        emergencyContactPhone: any(named: 'emergencyContactPhone'),
        ),
      ).called(1);
    });

    test('throws MemberValidationException when lastName is empty', () async {
      expect(
        () => sut.execute(
            id: tId, entityId: tEntityId, firstName: 'Ron', lastName: ''),
        throwsA(isA<MemberValidationException>()),
      );
      verifyNever(() => repository.update(
            id: any(named: 'id'),
            entityId: any(named: 'entityId'),
            firstName: any(named: 'firstName'),
            lastName: any(named: 'lastName'),
            dateJoined: any(named: 'dateJoined'),
            membershipStatus: any(named: 'membershipStatus'),
            streetAddress: any(named: 'streetAddress'),
            poBox: any(named: 'poBox'),
            email: any(named: 'email'),
            phone: any(named: 'phone'),
            dateOfBirth: any(named: 'dateOfBirth'),
            emergencyContactName: any(named: 'emergencyContactName'),
        emergencyContactPhone: any(named: 'emergencyContactPhone'),
          ));
    });

    test('propagates MemberNotFoundException from repository', () async {
      when(
        () => repository.update(
          id: any(named: 'id'),
          entityId: any(named: 'entityId'),
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          dateJoined: any(named: 'dateJoined'),
          membershipStatus: any(named: 'membershipStatus'),
          streetAddress: any(named: 'streetAddress'),
          poBox: any(named: 'poBox'),
          email: any(named: 'email'),
          phone: any(named: 'phone'),
          dateOfBirth: any(named: 'dateOfBirth'),
          emergencyContactName: any(named: 'emergencyContactName'),
        emergencyContactPhone: any(named: 'emergencyContactPhone'),
        ),
      ).thenThrow(MemberNotFoundException(tId));

      expect(
        () => sut.execute(
            id: tId, entityId: tEntityId, firstName: 'Ron', lastName: 'Test'),
        throwsA(isA<MemberNotFoundException>()),
      );
    });

    test('saves a membership type that belongs to the entity', () async {
      // Arrange
      when(() => membershipTypes.findById(tTypeId, entityId: tEntityId))
          .thenAnswer((_) async => tType);
      when(
        () => repository.update(
          id: any(named: 'id'),
          entityId: any(named: 'entityId'),
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          membershipTypeId: tTypeId,
        ),
      ).thenAnswer((_) async => tMember);

      // Act
      await sut.execute(
          id: tId,
          entityId: tEntityId,
          firstName: 'Ron',
          lastName: 'Anderson',
          membershipTypeId: tTypeId);

      // Assert
      verify(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          firstName: 'Ron',
          lastName: 'Anderson',
          membershipTypeId: tTypeId,
        ),
      ).called(1);
    });

    test('rejects a membership type that is unknown to the entity', () async {
      // Arrange — e.g. another entity's type id, or a deleted type.
      when(() => membershipTypes.findById(tTypeId, entityId: tEntityId))
          .thenAnswer((_) async => null);

      // Act / Assert
      await expectLater(
        () => sut.execute(
            id: tId,
            entityId: tEntityId,
            firstName: 'Ron',
            lastName: 'Anderson',
            membershipTypeId: tTypeId),
        throwsA(isA<MemberValidationException>()),
      );
      verifyNever(() => repository.update(
            id: any(named: 'id'),
            entityId: any(named: 'entityId'),
            firstName: any(named: 'firstName'),
            lastName: any(named: 'lastName'),
            membershipTypeId: any(named: 'membershipTypeId'),
          ));
    });

    test('does not look up a type when none is chosen', () async {
      // Act
      await sut.execute(
          id: tId, entityId: tEntityId, firstName: 'Ron', lastName: 'Anderson');

      // Assert
      verifyZeroInteractions(membershipTypes);
    });
  });
}
