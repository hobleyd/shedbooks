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
// postgres_transaction_repository_split_test.dart for how to start a
// throwaway container.
//
// Never point it at a database holding real data: it applies every migration
// and writes rows it does not clean up.

import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'package:shedbooks_server/domain/entities/membership_fee.dart';
import 'package:shedbooks_server/domain/exceptions/membership_fee_exception.dart';
import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_membership_fee_repository.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];

  group('PostgresMembershipFeeRepository', () {
    late Pool pool;
    late PostgresMembershipFeeRepository sut;
    late String entityId;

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
      sut = PostgresMembershipFeeRepository(pool);
    });

    tearDownAll(() => pool.close());

    // A fresh entity per test keeps tests independent of each other and of
    // any rows earlier runs left behind.
    setUp(() => entityId = 'fee-test-${const Uuid().v4()}');

    test('upsert creates a fee, then replaces it in place', () async {
      // Arrange
      final MembershipFee created =
          await sut.upsert(entityId: entityId, year: 2027, feeCents: 6000);

      // Act
      final MembershipFee updated =
          await sut.upsert(entityId: entityId, year: 2027, feeCents: 7000);

      // Assert
      expect(updated.id, created.id);
      expect(updated.feeCents, 7000);
      final List<MembershipFee> all = await sut.findAll(entityId: entityId);
      expect(all.map((f) => (f.year, f.feeCents)), [(2027, 7000)]);
    });

    test('findAll is newest year first and scoped to the entity', () async {
      // Arrange
      await sut.upsert(entityId: entityId, year: 2025, feeCents: 6000);
      await sut.upsert(entityId: entityId, year: 2027, feeCents: 7000);
      await sut.upsert(entityId: '$entityId-other', year: 2026, feeCents: 9900);

      // Act
      final List<MembershipFee> all = await sut.findAll(entityId: entityId);

      // Assert
      expect(all.map((f) => f.year), [2027, 2025]);
    });

    test('delete soft-deletes, and the year can be set again afterwards', () async {
      // Arrange
      await sut.upsert(entityId: entityId, year: 2026, feeCents: 6000);

      // Act
      await sut.delete(2026, entityId: entityId);
      final MembershipFee? afterDelete = await sut.findByYear(2026, entityId: entityId);
      final MembershipFee recreated =
          await sut.upsert(entityId: entityId, year: 2026, feeCents: 6500);

      // Assert
      expect(afterDelete, isNull);
      expect(recreated.feeCents, 6500);
      expect((await sut.findByYear(2026, entityId: entityId))?.feeCents, 6500);
    });

    test('delete throws MembershipFeeNotFoundException when no fee is set', () {
      // Arrange / Act / Assert
      expect(
        () => sut.delete(2040, entityId: entityId),
        throwsA(isA<MembershipFeeNotFoundException>()),
      );
    });

    test('migration grants the page to administrators only', () async {
      // Arrange / Act
      final Result rows = await pool.execute(
        "SELECT role, can_read, can_write FROM role_page_permission_defaults "
        "WHERE page_key = 'admin-membership-fees' ORDER BY role",
      );

      // Assert
      expect(rows.map((r) => r.toList()), [
        ['administrator', true, true],
        ['contributor', false, false],
        ['viewer', false, false],
      ]);
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);
}
