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

import 'package:shedbooks_server/domain/entities/membership_payment.dart';
import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_membership_payment_repository.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];

  group('PostgresMembershipPaymentRepository', () {
    late Pool pool;
    late PostgresMembershipPaymentRepository sut;
    final String entityId = 'pay-test-${const Uuid().v4()}';
    int receiptSeq = 0;

    Future<String> insertId(String sql, Map<String, dynamic> params) async {
      final Result r = await pool.execute(Sql.named(sql), parameters: params);
      return r.first.toColumnMap()['id'].toString();
    }

    Future<String> gl(String label, {String? parentId}) => insertId(
          "INSERT INTO general_ledger (entity_id, label, description, gst_applicable, direction, parent_id) "
          "VALUES (@e, @l, @d, FALSE, 'money_in', @p::uuid) RETURNING id",
          {'e': entityId, 'l': label, 'd': label, 'p': parentId},
        );

    Future<String> contact(String name) => insertId(
          "INSERT INTO contacts (entity_id, name, contact_type, gst_registered) "
          "VALUES (@e, @n, 'person', FALSE) RETURNING id",
          {'e': entityId, 'n': name},
        );

    Future<String> txn(String contactId, String glId, String date, int amount,
            {String type = 'credit', bool deleted = false}) =>
        insertId(
          "INSERT INTO transactions (entity_id, contact_id, general_ledger_id, amount, gst_amount, "
          "transaction_type, receipt_number, description, transaction_date, deleted_at) "
          "VALUES (@e, @c::uuid, @g::uuid, @a, 0, @t::transaction_type, @r, 'fee', @d::date, "
          "CASE WHEN @del THEN NOW() END) RETURNING id",
          {
            'e': entityId,
            'c': contactId,
            'g': glId,
            'a': amount,
            't': type,
            'r': 'PT-${++receiptSeq}',
            'd': date,
            'del': deleted,
          },
        );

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
      sut = PostgresMembershipPaymentRepository(pool);
    });

    tearDownAll(() => pool.close());

    test('returns credits on the account and its descendants only', () async {
      // Arrange
      final String parent = await gl('4-2010');
      final String membership = await gl('4-2010-90', parentId: parent);
      final String child = await gl('4-2010-90-10', parentId: membership);
      final String sibling = await gl('4-2010-80', parentId: parent);
      final String david = await contact('David Hobley');
      final String peter = await contact('Peter Walkington');
      await txn(david, membership, '2026-02-01', 6000);
      await txn(peter, child, '2026-12-05', 7000);
      await txn(david, sibling, '2026-03-01', 1111); // other account
      await txn(david, membership, '2026-04-01', 2222, type: 'debit'); // money out
      await txn(david, membership, '2026-05-01', 3333, deleted: true); // deleted
      await txn(peter, parent, '2026-06-01', 4444); // parent, not a descendant

      // Act
      final List<MembershipPayment> result =
          await sut.findPayments(entityId: entityId, glLabel: '4-2010-90');

      // Assert
      expect(
        result.map((p) => (p.contactName, p.transactionDate, p.amountCents)),
        [
          ('David Hobley', DateTime.utc(2026, 2, 1), 6000),
          ('Peter Walkington', DateTime.utc(2026, 12, 5), 7000),
        ],
      );
    });

    test('is scoped to the entity', () async {
      // Arrange / Act
      final List<MembershipPayment> result =
          await sut.findPayments(entityId: '$entityId-other', glLabel: '4-2010-90');

      // Assert
      expect(result, isEmpty);
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);
}
