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

// Integration test — runs against a real PostgreSQL database and is skipped
// unless TEST_DB_HOST is set. See
// test/infrastructure/repositories/postgres_transaction_repository_split_test.dart
// for how to start a throwaway container.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/encryption/backup_crypto.dart';
import 'package:shedbooks_server/presentation/handlers/backup_handler.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];

  group('Membership types — backup and restore', () {
    late Pool pool;
    late BackupHandler sut;
    late String tEntityId;
    final BackupCrypto crypto = BackupCrypto('test-backup-key-0123456789abcdef');

    Map<String, Object> authContext() => {
          'auth.claims': <String, dynamic>{
            'https://shedbooks.com/entity_id': tEntityId,
            'sub': 'user-1',
            'email': 'admin@example.org',
          },
        };

    Future<List<Map<String, dynamic>>> rows(String sql) async {
      final Result result = await pool.execute(Sql.named(sql), parameters: {'e': tEntityId});
      return result.map((r) => r.toColumnMap()).toList();
    }

    Future<String> insertId(String sql, [Map<String, dynamic> extra = const {}]) async {
      final Result result =
          await pool.execute(Sql.named(sql), parameters: {'e': tEntityId, ...extra});
      return result.first.toColumnMap()['id'].toString();
    }

    Future<Uint8List> backup() async {
      final Response res = await sut.handleBackup(
          Request('GET', Uri.parse('http://localhost/admin/backup'), context: authContext()));
      expect(res.statusCode, 200);
      return Uint8List.fromList(await res.read().expand((c) => c).toList());
    }

    Future<Response> restore(List<int> bytes) => sut.handleRestore(Request(
        'POST', Uri.parse('http://localhost/admin/restore'),
        body: bytes, context: authContext()));

    const String memberTypes = 'SELECT m.first_name, mt.name FROM members m '
        'LEFT JOIN membership_types mt ON mt.id = m.membership_type_id '
        'WHERE m.entity_id = @e ORDER BY m.first_name';

    setUpAll(() async {
      pool = Pool.withEndpoints(
        [
          Endpoint(
            host: host!,
            port: int.parse(Platform.environment['TEST_DB_PORT'] ?? '5432'),
            database: Platform.environment['TEST_DB_NAME'] ?? 'shedbooks_test',
            username: Platform.environment['TEST_DB_USER'] ?? 'shedbooks',
            password: Platform.environment['TEST_DB_PASSWORD'],
          ),
        ],
        settings: const PoolSettings(maxConnectionCount: 4, sslMode: SslMode.disable),
      );
      await DatabaseMigrator(pool).migrate();
      sut = BackupHandler(pool: pool, crypto: crypto);
    });

    tearDownAll(() => pool.close());

    setUp(() async {
      // A fresh entity per test — the test database is not cleaned.
      tEntityId = 'type-bk-${DateTime.now().microsecondsSinceEpoch}';
      final String honorary = await insertId(
          "INSERT INTO membership_types (entity_id, name) VALUES (@e, 'Honorary') RETURNING id");
      // A deleted type still referenced by a deleted member.
      final String old = await insertId(
          "INSERT INTO membership_types (entity_id, name, deleted_at) "
          "VALUES (@e, 'Old', NOW()) RETURNING id");
      await insertId(
          "INSERT INTO members (entity_id, first_name, last_name, membership_type_id) "
          "VALUES (@e, 'Ada', 'L', @t::uuid) RETURNING id",
          {'t': honorary});
      await insertId(
          "INSERT INTO members (entity_id, first_name, last_name, membership_type_id, deleted_at) "
          "VALUES (@e, 'Bob', 'M', @t::uuid, NOW()) RETURNING id",
          {'t': old});
    });

    test('a restore brings back the types, deleted ones included, and each '
        "member's type", () async {
      // Arrange
      const String allTypes = 'SELECT id::text, name, deleted_at FROM membership_types '
          'WHERE entity_id = @e ORDER BY name';
      final List<Map<String, dynamic>> typesBefore = await rows(allTypes);
      final Uint8List bytes = await backup();
      await pool.execute(
          Sql.named('UPDATE members SET membership_type_id = NULL WHERE entity_id = @e'),
          parameters: {'e': tEntityId});

      // Act
      final Response res = await restore(bytes);

      // Assert
      expect(res.statusCode, 200, reason: await res.readAsString());
      expect(await rows(allTypes), equals(typesBefore));
      expect((await rows(memberTypes)).map((r) => (r['first_name'], r['name'])),
          [('Ada', 'Honorary'), ('Bob', 'Old')]);
    });

    test('a backup taken before membership types existed keeps the current '
        'types and leaves members without one', () async {
      // Arrange
      final Map<String, dynamic> legacy = jsonDecode(
              utf8.decode(crypto.decryptAndDecompress(await backup())))
          as Map<String, dynamic>;
      legacy.remove('membership_types');
      for (final Object? m in legacy['members'] as List<dynamic>) {
        (m as Map<String, dynamic>).remove('membership_type_id');
      }

      // Act — plain JSON is accepted as a legacy backup.
      final Response res = await restore(utf8.encode(jsonEncode(legacy)));

      // Assert
      expect(res.statusCode, 200, reason: await res.readAsString());
      expect(await rows('SELECT name FROM membership_types WHERE entity_id = @e'), hasLength(2));
      expect((await rows(memberTypes)).map((r) => r['name']), [null, null]);
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);
}
