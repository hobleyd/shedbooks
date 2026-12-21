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

import 'package:shedbooks_server/application/membership_type/create_membership_type_use_case.dart';
import 'package:shedbooks_server/application/membership_type/delete_membership_type_use_case.dart';
import 'package:shedbooks_server/application/membership_type/list_membership_types_use_case.dart';
import 'package:shedbooks_server/application/membership_type/update_membership_type_use_case.dart';
import 'package:shedbooks_server/domain/entities/membership_type.dart';
import 'package:shedbooks_server/domain/exceptions/membership_type_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_type_repository.dart';

class MockMembershipTypeRepository extends Mock implements IMembershipTypeRepository {}

void main() {
  late MockMembershipTypeRepository repository;

  const String tEntityId = 'entity-1';
  const String tId = '00000000-0000-0000-0000-000000000001';

  MembershipType type({String name = 'Ordinary', int memberCount = 0}) => MembershipType(
        id: tId,
        name: name,
        memberCount: memberCount,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

  setUp(() => repository = MockMembershipTypeRepository());

  group('ListMembershipTypesUseCase', () {
    test('returns the repository list', () async {
      // Arrange
      final List<MembershipType> types = [type()];
      when(() => repository.findAll(entityId: tEntityId)).thenAnswer((_) async => types);

      // Act
      final List<MembershipType> result =
          await ListMembershipTypesUseCase(repository).execute(entityId: tEntityId);

      // Assert
      expect(result, types);
    });
  });

  group('CreateMembershipTypeUseCase', () {
    test('trims the name before creating', () async {
      // Arrange
      when(() => repository.create(entityId: tEntityId, name: 'Honorary'))
          .thenAnswer((_) async => type(name: 'Honorary'));

      // Act
      final MembershipType result = await CreateMembershipTypeUseCase(repository)
          .execute(entityId: tEntityId, name: '  Honorary  ');

      // Assert
      expect(result.name, 'Honorary');
      verify(() => repository.create(entityId: tEntityId, name: 'Honorary')).called(1);
    });

    for (final String bad in ['', '   ', 'x' * 101]) {
      test('rejects the name "${bad.length > 10 ? '101 chars' : bad}"', () {
        // Arrange / Act / Assert
        expect(
          () => CreateMembershipTypeUseCase(repository).execute(entityId: tEntityId, name: bad),
          throwsA(isA<MembershipTypeValidationException>()),
        );
        verifyNever(() => repository.create(
            entityId: any(named: 'entityId'), name: any(named: 'name')));
      });
    }
  });

  group('UpdateMembershipTypeUseCase', () {
    test('trims the name before renaming', () async {
      // Arrange
      when(() => repository.update(tId, entityId: tEntityId, name: 'Associate'))
          .thenAnswer((_) async => type(name: 'Associate'));

      // Act
      await UpdateMembershipTypeUseCase(repository)
          .execute(tId, entityId: tEntityId, name: ' Associate ');

      // Assert
      verify(() => repository.update(tId, entityId: tEntityId, name: 'Associate')).called(1);
    });

    test('rejects a blank name', () {
      // Arrange / Act / Assert
      expect(
        () => UpdateMembershipTypeUseCase(repository).execute(tId, entityId: tEntityId, name: ' '),
        throwsA(isA<MembershipTypeValidationException>()),
      );
    });
  });

  group('DeleteMembershipTypeUseCase', () {
    test('deletes an unused type and returns it', () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId)).thenAnswer((_) async => type());
      when(() => repository.delete(tId, entityId: tEntityId)).thenAnswer((_) async {});

      // Act
      final MembershipType deleted =
          await DeleteMembershipTypeUseCase(repository).execute(tId, entityId: tEntityId);

      // Assert
      expect(deleted.name, 'Ordinary');
      verify(() => repository.delete(tId, entityId: tEntityId)).called(1);
    });

    test('refuses while members are assigned the type', () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId))
          .thenAnswer((_) async => type(memberCount: 3));

      // Act / Assert
      await expectLater(
        () => DeleteMembershipTypeUseCase(repository).execute(tId, entityId: tEntityId),
        throwsA(isA<MembershipTypeInUseException>()
            .having((e) => e.memberCount, 'memberCount', 3)),
      );
      verifyNever(() => repository.delete(any(), entityId: any(named: 'entityId')));
    });

    test('throws MembershipTypeNotFoundException for an unknown id', () async {
      // Arrange
      when(() => repository.findById(tId, entityId: tEntityId)).thenAnswer((_) async => null);

      // Act / Assert
      await expectLater(
        () => DeleteMembershipTypeUseCase(repository).execute(tId, entityId: tEntityId),
        throwsA(isA<MembershipTypeNotFoundException>()),
      );
    });
  });
}
