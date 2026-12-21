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

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'package:shedbooks_server/domain/entities/member.dart';
import 'package:shedbooks_server/domain/entities/membership_type.dart';
import 'package:shedbooks_server/domain/exceptions/membership_type_exception.dart';
import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/encryption/field_encryptor.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_member_repository.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_membership_type_repository.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];

  group('PostgresMembershipTypeRepository', () {
    late Pool pool;
    late PostgresMembershipTypeRepository sut;
    late PostgresMemberRepository members;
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
      sut = PostgresMembershipTypeRepository(pool);
      members = PostgresMemberRepository(
          pool, FieldEncryptor(base64.encode(List<int>.filled(32, 7))));
    });

    tearDownAll(() => pool.close());

    // A fresh entity per test keeps tests independent of each other and of
    // any rows earlier runs left behind.
    setUp(() => entityId = 'type-test-${const Uuid().v4()}');

    test('findAll is ordered by name, scoped to the entity, with member counts', () async {
      // Arrange
      final MembershipType ordinary = await sut.create(entityId: entityId, name: 'Ordinary');
      await sut.create(entityId: entityId, name: 'associate');
      await sut.create(entityId: '$entityId-other', name: 'Honorary');
      await members.create(
          entityId: entityId, firstName: 'A', lastName: 'B', membershipTypeId: ordinary.id);
      final Member gone = await members.create(
          entityId: entityId, firstName: 'C', lastName: 'D', membershipTypeId: ordinary.id);
      await members.delete(gone.id, entityId: entityId);

      // Act
      final List<MembershipType> all = await sut.findAll(entityId: entityId);

      // Assert
      expect(all.map((t) => (t.name, t.memberCount)), [('associate', 0), ('Ordinary', 1)]);
    });

    test('names are unique ignoring case, but a deleted name can be reused', () async {
      // Arrange
      final MembershipType first = await sut.create(entityId: entityId, name: 'Honorary');

      // Act / Assert
      await expectLater(() => sut.create(entityId: entityId, name: 'HONORARY'),
          throwsA(isA<MembershipTypeDuplicateNameException>()));
      await sut.delete(first.id, entityId: entityId);
      final MembershipType again = await sut.create(entityId: entityId, name: 'Honorary');
      expect(again.id, isNot(first.id));
    });

    test('update renames, and rejects a name another type has', () async {
      // Arrange
      final MembershipType a = await sut.create(entityId: entityId, name: 'Life');
      await sut.create(entityId: entityId, name: 'Associate');

      // Act
      final MembershipType renamed =
          await sut.update(a.id, entityId: entityId, name: 'Active Life');

      // Assert
      expect(renamed.name, 'Active Life');
      await expectLater(() => sut.update(a.id, entityId: entityId, name: 'associate'),
          throwsA(isA<MembershipTypeDuplicateNameException>()));
    });

    test('another entity cannot read, rename or delete the type', () async {
      // Arrange
      final MembershipType t = await sut.create(entityId: entityId, name: 'Ordinary');
      final String other = '$entityId-other';

      // Act / Assert
      expect(await sut.findById(t.id, entityId: other), isNull);
      await expectLater(() => sut.update(t.id, entityId: other, name: 'X'),
          throwsA(isA<MembershipTypeNotFoundException>()));
      await expectLater(() => sut.delete(t.id, entityId: other),
          throwsA(isA<MembershipTypeNotFoundException>()));
    });

    test("the database refuses a member pointing at another entity's type", () async {
      // Arrange
      final MembershipType foreign =
          await sut.create(entityId: '$entityId-other', name: 'Ordinary');

      // Act / Assert
      await expectLater(
        () => members.create(
            entityId: entityId, firstName: 'A', lastName: 'B', membershipTypeId: foreign.id),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23503')),
      );
    });

    test('member create/update round-trips the type id', () async {
      // Arrange
      final MembershipType t = await sut.create(entityId: entityId, name: 'Ordinary');
      final Member m = await members.create(entityId: entityId, firstName: 'A', lastName: 'B');

      // Act
      final Member updated = await members.update(
          id: m.id, entityId: entityId, firstName: 'A', lastName: 'B', membershipTypeId: t.id);
      final Member cleared = await members.update(
          id: m.id, entityId: entityId, firstName: 'A', lastName: 'B');

      // Assert
      expect(m.membershipTypeId, isNull);
      expect(updated.membershipTypeId, t.id);
      expect(cleared.membershipTypeId, isNull);
    });

    test('migration grants the page to administrators only', () async {
      // Arrange / Act
      final Result rows = await pool.execute(
        "SELECT role, can_read, can_write FROM role_page_permission_defaults "
        "WHERE page_key = 'admin-membership-types' ORDER BY role",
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
