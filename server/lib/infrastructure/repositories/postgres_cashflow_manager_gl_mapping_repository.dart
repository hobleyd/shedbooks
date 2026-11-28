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

import 'package:postgres/postgres.dart';

import '../../domain/entities/cashflow_manager_gl_mapping.dart';
import '../../domain/repositories/i_cashflow_manager_gl_mapping_repository.dart';

/// PostgreSQL implementation of [ICashflowManagerGlMappingRepository].
class PostgresCashflowManagerGlMappingRepository
    implements ICashflowManagerGlMappingRepository {
  final Pool _pool;

  const PostgresCashflowManagerGlMappingRepository(this._pool);

  /// @param entityId  owning entity
  @override
  Future<List<CashflowManagerGlMapping>> findAll({required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT external_code, general_ledger_id::text AS general_ledger_id
        FROM cashflow_manager_gl_mappings
        WHERE entity_id = @entityId
        ORDER BY external_code
      '''),
      parameters: {'entityId': entityId},
    );
    return result.map((ResultRow row) {
      final Map<String, dynamic> m = row.toColumnMap();
      return CashflowManagerGlMapping(
        externalCode: m['external_code'] as String,
        generalLedgerId: m['general_ledger_id'] as String,
      );
    }).toList();
  }

  /// @param entityId  owning entity
  /// @param code      CFM account code
  /// @param glId      GL account id (already verified to belong to entityId)
  @override
  Future<void> upsertAll(List<CashflowManagerGlMapping> mappings,
      {required String entityId}) async {
    await _pool.runTx((TxSession tx) async {
      for (final CashflowManagerGlMapping m in mappings) {
        await tx.execute(
          Sql.named('''
            INSERT INTO cashflow_manager_gl_mappings
              (entity_id, external_code, general_ledger_id)
            VALUES (@entityId, @code, @glId::uuid)
            ON CONFLICT (entity_id, external_code) DO UPDATE
              SET general_ledger_id = EXCLUDED.general_ledger_id,
                  updated_at        = NOW()
          '''),
          parameters: {
            'entityId': entityId,
            'code': m.externalCode,
            'glId': m.generalLedgerId,
          },
        );
      }
    });
  }
}
