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

import 'package:shedbooks_server/domain/entities/general_ledger.dart';
import 'package:shedbooks_server/domain/exceptions/general_ledger_exception.dart';
import 'package:shedbooks_server/domain/repositories/i_general_ledger_repository.dart';
import 'package:shedbooks_server/application/general_ledger/update_general_ledger_use_case.dart';

class MockGeneralLedgerRepository extends Mock
    implements IGeneralLedgerRepository {}

void main() {
  late MockGeneralLedgerRepository repository;
  late UpdateGeneralLedgerUseCase sut;

  const tId = '00000000-0000-0000-0000-000000000001';
  const tEntityId = 'entity-1';
  final tUpdated = GeneralLedger(
    id: tId,
    label: 'Office Supplies',
    description: 'Stationery and consumables',
    gstApplicable: true,
    direction: GlDirection.moneyOut,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 2),
  );

  setUpAll(() => registerFallbackValue(GlDirection.moneyIn));

  setUp(() {
    repository = MockGeneralLedgerRepository();
    sut = UpdateGeneralLedgerUseCase(repository);
  });

  group('UpdateGeneralLedgerUseCase', () {
    test('updates and returns the updated entity', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          label: 'Office Supplies',
          description: 'Stationery and consumables',
          gstApplicable: true,
          direction: GlDirection.moneyOut,
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      final result = await sut.execute(
        id: tId,
        entityId: tEntityId,
        label: 'Office Supplies',
        description: 'Stationery and consumables',
        gstApplicable: true,
        direction: GlDirection.moneyOut,
      );

      // Assert
      expect(result, equals(tUpdated));
    });

    test('trims whitespace before calling repository', () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          label: 'Office Supplies',
          description: 'Stationery and consumables',
          gstApplicable: false,
          direction: GlDirection.moneyIn,
        ),
      ).thenAnswer((_) async => tUpdated);

      // Act
      await sut.execute(
        id: tId,
        entityId: tEntityId,
        label: '  Office Supplies  ',
        description: '  Stationery and consumables  ',
        gstApplicable: false,
        direction: GlDirection.moneyIn,
      );

      // Assert
      verify(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          label: 'Office Supplies',
          description: 'Stationery and consumables',
          gstApplicable: false,
          direction: GlDirection.moneyIn,
        ),
      ).called(1);
    });

    test('throws GeneralLedgerValidationException when label is empty',
        () async {
      // Arrange / Act / Assert
      expect(
        () => sut.execute(
          id: tId,
          entityId: tEntityId,
          label: '',
          description: 'desc',
          gstApplicable: true,
          direction: GlDirection.moneyIn,
        ),
        throwsA(isA<GeneralLedgerValidationException>()),
      );
    });

    group('moving under another account', () {
      GeneralLedger account(String id,
              {String? parentId, GlDirection direction = GlDirection.moneyOut}) =>
          GeneralLedger(
            id: id,
            label: id,
            description: id,
            gstApplicable: true,
            direction: direction,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            parentId: parentId,
          );

      Future<GeneralLedger> move(String? parentId) {
        when(() => repository.findAll(entityId: tEntityId)).thenAnswer((_) async => [
              account(tId, parentId: 'income'),
              account('child', parentId: tId),
              account('grandchild', parentId: 'child'),
              account('other'),
              account('income', direction: GlDirection.moneyIn),
              account('income2', direction: GlDirection.moneyIn),
            ]);
        when(() => repository.update(
              id: tId,
              entityId: tEntityId,
              label: 'L',
              description: 'D',
              gstApplicable: true,
              direction: GlDirection.moneyOut,
              parentId: any(named: 'parentId'),
            )).thenAnswer((_) async => tUpdated);
        return sut.execute(
          id: tId,
          entityId: tEntityId,
          label: 'L',
          description: 'D',
          gstApplicable: true,
          direction: GlDirection.moneyOut,
          parentId: parentId,
        );
      }

      test('accepts another account, top level, or the parent it already has', () async {
        for (final String? parentId in ['other', null, 'income']) {
          expect(await move(parentId), tUpdated);
        }
      });

      test('rejects itself, its sub-accounts, unknown and other-direction parents',
          () async {
        for (final String parentId in [tId, 'child', 'grandchild', 'missing', 'income2']) {
          await expectLater(
              move(parentId), throwsA(isA<GeneralLedgerValidationException>()),
              reason: parentId);
        }
      });
    });

    test('throws GeneralLedgerNotFoundException propagated from repository',
        () async {
      // Arrange
      when(
        () => repository.update(
          id: tId,
          entityId: tEntityId,
          label: any(named: 'label'),
          description: any(named: 'description'),
          gstApplicable: any(named: 'gstApplicable'),
          direction: any(named: 'direction'),
        ),
      ).thenThrow(GeneralLedgerNotFoundException(tId));

      // Act / Assert
      expect(
        () => sut.execute(
          id: tId,
          entityId: tEntityId,
          label: 'Valid',
          description: 'Valid',
          gstApplicable: false,
          direction: GlDirection.moneyIn,
        ),
        throwsA(isA<GeneralLedgerNotFoundException>()),
      );
    });
  });
}
