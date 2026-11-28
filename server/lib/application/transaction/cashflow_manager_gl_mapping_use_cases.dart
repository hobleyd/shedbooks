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

import '../../domain/entities/cashflow_manager_gl_mapping.dart';
import '../../domain/entities/general_ledger.dart';
import '../../domain/repositories/i_cashflow_manager_gl_mapping_repository.dart';
import '../../domain/repositories/i_general_ledger_repository.dart';

/// Thrown when a CashFlow Manager mapping is invalid. Maps to HTTP 400.
class CashflowManagerMappingValidationException implements Exception {
  final String message;
  const CashflowManagerMappingValidationException(this.message);

  @override
  String toString() => 'CashflowManagerMappingValidationException: $message';
}

/// Returns the entity's CashFlow Manager code → GL account mappings.
class GetCashflowManagerGlMappingsUseCase {
  final ICashflowManagerGlMappingRepository _repository;

  const GetCashflowManagerGlMappingsUseCase(this._repository);

  /// Every mapping for [entityId], ordered by code.
  Future<List<CashflowManagerGlMapping>> execute({required String entityId}) =>
      _repository.findAll(entityId: entityId);
}

/// Saves CashFlow Manager code → GL account mappings for the entity.
class SaveCashflowManagerGlMappingsUseCase {
  final ICashflowManagerGlMappingRepository _repository;
  final IGeneralLedgerRepository _generalLedger;

  /// Longest key accepted — a CFM code like `6-0400`, or `code|account name`
  /// when one code is used under several names.
  static const int maxCodeLength = 120;

  /// Most mappings accepted in one save.
  static const int maxMappings = 500;

  const SaveCashflowManagerGlMappingsUseCase(this._repository, this._generalLedger);

  /// Upserts [mappings] (codes not included are kept).
  ///
  /// Throws [CashflowManagerMappingValidationException] when a code is
  /// blank, too long or repeated, there are too many mappings, or a GL
  /// account doesn't exist in [entityId]'s chart.
  Future<void> execute(List<CashflowManagerGlMapping> mappings,
      {required String entityId}) async {
    if (mappings.length > maxMappings) {
      throw const CashflowManagerMappingValidationException(
          'At most $maxMappings mappings can be saved at once');
    }
    final Set<String> codes = {};
    final List<CashflowManagerGlMapping> trimmed = [];
    for (final CashflowManagerGlMapping m in mappings) {
      final String code = m.externalCode.trim();
      if (code.isEmpty || code.length > maxCodeLength) {
        throw const CashflowManagerMappingValidationException(
            'Each code must be 1-$maxCodeLength characters');
      }
      if (!codes.add(code)) {
        throw CashflowManagerMappingValidationException('Code "$code" appears twice');
      }
      trimmed.add(CashflowManagerGlMapping(
          externalCode: code, generalLedgerId: m.generalLedgerId));
    }

    // Only accounts in this entity's own chart — never another entity's.
    final Set<String> ownAccounts = {
      for (final GeneralLedger g in await _generalLedger.findAll(entityId: entityId)) g.id,
    };
    for (final CashflowManagerGlMapping m in trimmed) {
      if (!ownAccounts.contains(m.generalLedgerId)) {
        throw CashflowManagerMappingValidationException(
            'Code "${m.externalCode}" points at an unknown GL account');
      }
    }

    await _repository.upsertAll(trimmed, entityId: entityId);
  }
}
