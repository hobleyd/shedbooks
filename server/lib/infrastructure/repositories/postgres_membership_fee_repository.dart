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

import '../../domain/entities/membership_fee.dart';
import '../../domain/exceptions/membership_fee_exception.dart';
import '../../domain/repositories/i_membership_fee_repository.dart';

/// PostgreSQL implementation of [IMembershipFeeRepository].
class PostgresMembershipFeeRepository implements IMembershipFeeRepository {
  final Pool _pool;

  /// Creates a repository backed by [_pool].
  PostgresMembershipFeeRepository(this._pool);

  static const String _columns =
      'id, year, fee_cents, created_at, updated_at';

  /// Parameters: @entityId — the authenticated entity.
  @override
  Future<List<MembershipFee>> findAll({required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM membership_fees
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
        ORDER BY year DESC
      '''),
      parameters: {'entityId': entityId},
    );
    return result.map((row) => _mapRow(row.toColumnMap())).toList();
  }

  /// Parameters: @year — calendar year; @entityId — the authenticated entity.
  @override
  Future<MembershipFee?> findByYear(int year, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM membership_fees
        WHERE entity_id = @entityId
          AND year = @year
          AND deleted_at IS NULL
      '''),
      parameters: {'entityId': entityId, 'year': year},
    );
    if (result.isEmpty) return null;
    return _mapRow(result.first.toColumnMap());
  }

  /// Parameters: @entityId — the authenticated entity; @year — calendar
  /// year; @feeCents — fee in cents. Conflicts on the partial unique index
  /// over active (entity_id, year) rows update the existing row in place.
  @override
  Future<MembershipFee> upsert({
    required String entityId,
    required int year,
    required int feeCents,
  }) async {
    final result = await _pool.execute(
      Sql.named('''
        INSERT INTO membership_fees (entity_id, year, fee_cents)
        VALUES (@entityId, @year, @feeCents)
        ON CONFLICT (entity_id, year) WHERE deleted_at IS NULL
        DO UPDATE SET fee_cents  = EXCLUDED.fee_cents,
                      updated_at = NOW()
        RETURNING $_columns
      '''),
      parameters: {'entityId': entityId, 'year': year, 'feeCents': feeCents},
    );
    return _mapRow(result.first.toColumnMap());
  }

  /// Parameters: @year — calendar year; @entityId — the authenticated entity.
  @override
  Future<void> delete(int year, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        UPDATE membership_fees
        SET deleted_at = NOW(),
            updated_at = NOW()
        WHERE entity_id = @entityId
          AND year = @year
          AND deleted_at IS NULL
      '''),
      parameters: {'entityId': entityId, 'year': year},
    );
    if (result.affectedRows == 0) throw MembershipFeeNotFoundException(year);
  }

  MembershipFee _mapRow(Map<String, dynamic> row) => MembershipFee(
        id: row['id'].toString(),
        year: row['year'] as int,
        feeCents: row['fee_cents'] as int,
        createdAt: row['created_at'] as DateTime,
        updatedAt: row['updated_at'] as DateTime,
      );
}
