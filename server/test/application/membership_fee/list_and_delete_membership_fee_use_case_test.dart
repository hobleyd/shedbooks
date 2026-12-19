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

import 'package:shedbooks_server/application/membership_fee/delete_membership_fee_use_case.dart';
import 'package:shedbooks_server/application/membership_fee/list_membership_fees_use_case.dart';
import 'package:shedbooks_server/domain/entities/membership_fee.dart';
import 'package:shedbooks_server/domain/exceptions/membership_fee_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_fee_repository.dart';

class MockMembershipFeeRepository extends Mock implements IMembershipFeeRepository {}

void main() {
  late MockMembershipFeeRepository repository;
  const String tEntityId = 'entity-1';

  setUp(() => repository = MockMembershipFeeRepository());

  group('ListMembershipFeesUseCase', () {
    test('returns the repository fees for the entity', () async {
      // Arrange
      final List<MembershipFee> fees = [
        MembershipFee(
          id: 'a',
          year: 2027,
          feeCents: 7000,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ];
      when(() => repository.findAll(entityId: tEntityId)).thenAnswer((_) async => fees);

      // Act
      final List<MembershipFee> result =
          await ListMembershipFeesUseCase(repository).execute(entityId: tEntityId);

      // Assert
      expect(result, fees);
    });
  });

  group('DeleteMembershipFeeUseCase', () {
    test('deletes the fee for the year', () async {
      // Arrange
      when(() => repository.delete(2027, entityId: tEntityId)).thenAnswer((_) async {});

      // Act
      await DeleteMembershipFeeUseCase(repository).execute(2027, entityId: tEntityId);

      // Assert
      verify(() => repository.delete(2027, entityId: tEntityId)).called(1);
    });

    test('propagates MembershipFeeNotFoundException', () {
      // Arrange
      when(() => repository.delete(2030, entityId: tEntityId))
          .thenThrow(MembershipFeeNotFoundException(2030));

      // Act / Assert
      expect(
        () => DeleteMembershipFeeUseCase(repository).execute(2030, entityId: tEntityId),
        throwsA(isA<MembershipFeeNotFoundException>()),
      );
    });
  });
}
