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

import 'package:shedbooks_server/application/membership_fee/set_membership_fee_use_case.dart';
import 'package:shedbooks_server/domain/entities/membership_fee.dart';
import 'package:shedbooks_server/domain/exceptions/membership_fee_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_membership_fee_repository.dart';

class MockMembershipFeeRepository extends Mock implements IMembershipFeeRepository {}

void main() {
  late MockMembershipFeeRepository repository;
  late SetMembershipFeeUseCase sut;

  const String tEntityId = 'entity-1';
  final MembershipFee tFee = MembershipFee(
    id: '00000000-0000-0000-0000-000000000001',
    year: 2027,
    feeCents: 7000,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  setUp(() {
    repository = MockMembershipFeeRepository();
    sut = SetMembershipFeeUseCase(repository);
  });

  group('SetMembershipFeeUseCase', () {
    test('upserts the fee and returns the persisted entity', () async {
      // Arrange
      when(() => repository.upsert(entityId: tEntityId, year: 2027, feeCents: 7000))
          .thenAnswer((_) async => tFee);

      // Act
      final MembershipFee result =
          await sut.execute(entityId: tEntityId, year: 2027, feeCents: 7000);

      // Assert
      expect(result, tFee);
      verify(() => repository.upsert(entityId: tEntityId, year: 2027, feeCents: 7000))
          .called(1);
    });

    test('accepts a zero fee', () async {
      // Arrange
      when(() => repository.upsert(entityId: tEntityId, year: 2027, feeCents: 0))
          .thenAnswer((_) async => tFee);

      // Act
      await sut.execute(entityId: tEntityId, year: 2027, feeCents: 0);

      // Assert
      verify(() => repository.upsert(entityId: tEntityId, year: 2027, feeCents: 0))
          .called(1);
    });

    test('throws MembershipFeeValidationException for a negative fee', () {
      // Arrange / Act / Assert
      expect(
        () => sut.execute(entityId: tEntityId, year: 2027, feeCents: -1),
        throwsA(isA<MembershipFeeValidationException>()),
      );
      verifyNever(() => repository.upsert(
          entityId: any(named: 'entityId'),
          year: any(named: 'year'),
          feeCents: any(named: 'feeCents')));
    });

    for (final int year in [1999, 2101]) {
      test('throws MembershipFeeValidationException for year $year', () {
        // Arrange / Act / Assert
        expect(
          () => sut.execute(entityId: tEntityId, year: year, feeCents: 6000),
          throwsA(isA<MembershipFeeValidationException>()),
        );
      });
    }
  });
}
