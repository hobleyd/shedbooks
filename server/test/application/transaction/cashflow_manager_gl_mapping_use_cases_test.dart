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

import 'package:shedbooks_server/application/transaction/cashflow_manager_gl_mapping_use_cases.dart';
import 'package:shedbooks_server/domain/entities/cashflow_manager_gl_mapping.dart';
import 'package:shedbooks_server/domain/entities/general_ledger.dart';
import 'package:shedbooks_server/domain/repositories/i_cashflow_manager_gl_mapping_repository.dart';
import 'package:shedbooks_server/domain/repositories/i_general_ledger_repository.dart';

class MockMappingRepository extends Mock implements ICashflowManagerGlMappingRepository {}

class MockGeneralLedgerRepository extends Mock implements IGeneralLedgerRepository {}

void main() {
  const tEntityId = 'entity-1';
  late MockMappingRepository repository;
  late MockGeneralLedgerRepository generalLedger;
  late SaveCashflowManagerGlMappingsUseCase sut;

  GeneralLedger account(String id) => GeneralLedger(
        id: id,
        label: '6-0400-30',
        description: 'Rent',
        gstApplicable: true,
        direction: GlDirection.moneyOut,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  setUp(() {
    repository = MockMappingRepository();
    generalLedger = MockGeneralLedgerRepository();
    sut = SaveCashflowManagerGlMappingsUseCase(repository, generalLedger);
    when(() => generalLedger.findAll(entityId: tEntityId))
        .thenAnswer((_) async => [account('gl-rent')]);
    when(() => repository.upsertAll(any(), entityId: any(named: 'entityId')))
        .thenAnswer((_) async {});
  });

  group('SaveCashflowManagerGlMappingsUseCase', () {
    test('saves trimmed codes that point at the entity\'s own accounts', () async {
      // Arrange
      const mappings = [
        CashflowManagerGlMapping(externalCode: ' 6-0180 ', generalLedgerId: 'gl-rent'),
      ];

      // Act
      await sut.execute(mappings, entityId: tEntityId);

      // Assert
      final saved = verify(() => repository.upsertAll(captureAny(), entityId: tEntityId))
          .captured
          .single as List<CashflowManagerGlMapping>;
      expect(saved.single.externalCode, '6-0180');
      expect(saved.single.generalLedgerId, 'gl-rent');
    });

    test('rejects an account outside the entity\'s chart without saving', () async {
      // Arrange
      const mappings = [
        CashflowManagerGlMapping(externalCode: '6-0180', generalLedgerId: 'gl-other-entity'),
      ];

      // Act
      Future<void> act() => sut.execute(mappings, entityId: tEntityId);

      // Assert
      await expectLater(act, throwsA(isA<CashflowManagerMappingValidationException>()));
      verifyNever(() => repository.upsertAll(any(), entityId: any(named: 'entityId')));
    });

    test('rejects blank and repeated codes', () async {
      // Arrange
      const blank = [CashflowManagerGlMapping(externalCode: ' ', generalLedgerId: 'gl-rent')];
      const repeated = [
        CashflowManagerGlMapping(externalCode: '6-0180', generalLedgerId: 'gl-rent'),
        CashflowManagerGlMapping(externalCode: '6-0180 ', generalLedgerId: 'gl-rent'),
      ];

      // Act & Assert
      await expectLater(() => sut.execute(blank, entityId: tEntityId),
          throwsA(isA<CashflowManagerMappingValidationException>()));
      await expectLater(() => sut.execute(repeated, entityId: tEntityId),
          throwsA(isA<CashflowManagerMappingValidationException>()));
    });
  });
}
