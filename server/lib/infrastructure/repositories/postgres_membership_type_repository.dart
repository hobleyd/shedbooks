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

import '../../domain/entities/membership_type.dart';
import '../../domain/exceptions/membership_type_exception.dart';
import '../../domain/repositories/i_membership_type_repository.dart';

/// PostgreSQL implementation of [IMembershipTypeRepository].
class PostgresMembershipTypeRepository implements IMembershipTypeRepository {
  final Pool _pool;

  /// Creates a repository backed by [_pool].
  PostgresMembershipTypeRepository(this._pool);

  /// Selects a type with its active-member count. Expects the table alias
  /// `mt`; members are matched on entity too, so counts never cross tenants.
  static const String _select = '''
    SELECT mt.id, mt.name, mt.created_at, mt.updated_at,
           (SELECT COUNT(*)::int FROM members m
             WHERE m.membership_type_id = mt.id
               AND m.entity_id = mt.entity_id
               AND m.deleted_at IS NULL) AS member_count
    FROM membership_types mt
  ''';

  /// Parameters: @entityId — the authenticated entity.
  @override
  Future<List<MembershipType>> findAll({required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        $_select
        WHERE mt.entity_id = @entityId
          AND mt.deleted_at IS NULL
        ORDER BY lower(mt.name)
      '''),
      parameters: {'entityId': entityId},
    );
    return result.map((row) => _mapRow(row.toColumnMap())).toList();
  }

  /// Parameters: @id — type id; @entityId — the authenticated entity.
  @override
  Future<MembershipType?> findById(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        $_select
        WHERE mt.id = @id::uuid
          AND mt.entity_id = @entityId
          AND mt.deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );
    if (result.isEmpty) return null;
    return _mapRow(result.first.toColumnMap());
  }

  /// Parameters: @entityId — the authenticated entity; @name — trimmed name.
  @override
  Future<MembershipType> create({required String entityId, required String name}) async {
    try {
      final result = await _pool.execute(
        Sql.named('''
          INSERT INTO membership_types (entity_id, name)
          VALUES (@entityId, @name)
          RETURNING id, name, created_at, updated_at, 0 AS member_count
        '''),
        parameters: {'entityId': entityId, 'name': name},
      );
      return _mapRow(result.first.toColumnMap());
    } on ServerException catch (e) {
      if (e.code == '23505') throw MembershipTypeDuplicateNameException(name);
      rethrow;
    }
  }

  /// Parameters: @id — type id; @entityId — the authenticated entity;
  /// @name — trimmed new name.
  @override
  Future<MembershipType> update(String id,
      {required String entityId, required String name}) async {
    try {
      final result = await _pool.execute(
        Sql.named('''
          UPDATE membership_types
          SET name = @name,
              updated_at = NOW()
          WHERE id = @id::uuid
            AND entity_id = @entityId
            AND deleted_at IS NULL
          RETURNING id
        '''),
        parameters: {'id': id, 'entityId': entityId, 'name': name},
      );
      if (result.isEmpty) throw MembershipTypeNotFoundException(id);
    } on ServerException catch (e) {
      if (e.code == '23505') throw MembershipTypeDuplicateNameException(name);
      rethrow;
    }
    return (await findById(id, entityId: entityId))!;
  }

  /// Parameters: @id — type id; @entityId — the authenticated entity.
  @override
  Future<void> delete(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        UPDATE membership_types
        SET deleted_at = NOW(),
            updated_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );
    if (result.affectedRows == 0) throw MembershipTypeNotFoundException(id);
  }

  MembershipType _mapRow(Map<String, dynamic> row) => MembershipType(
        id: row['id'].toString(),
        name: row['name'] as String,
        memberCount: row['member_count'] as int,
        createdAt: row['created_at'] as DateTime,
        updatedAt: row['updated_at'] as DateTime,
      );
}
