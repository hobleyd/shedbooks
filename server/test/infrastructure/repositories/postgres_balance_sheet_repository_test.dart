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

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'package:shedbooks_server/application/balance_sheet/get_balance_sheet_use_case.dart';
import 'package:shedbooks_server/application/balance_sheet/save_balance_sheet_items_use_case.dart';
import 'package:shedbooks_server/domain/entities/balance_sheet.dart';
import 'package:shedbooks_server/infrastructure/database/database_migrator.dart';
import 'package:shedbooks_server/infrastructure/encryption/backup_crypto.dart';
import 'package:shedbooks_server/infrastructure/repositories/postgres_balance_sheet_repository.dart';
import 'package:shedbooks_server/presentation/audit_changes.dart';
import 'package:shedbooks_server/presentation/handlers/backup_handler.dart';
import 'package:shedbooks_server/presentation/handlers/balance_sheet_handler.dart';

void main() {
  final String? host = Platform.environment['TEST_DB_HOST'];

  group('Balance sheet against PostgreSQL', () {
    final DateTime yearEnd = DateTime.utc(2025, 12, 31);
    late Pool pool;
    late PostgresBalanceSheetRepository sut;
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
      sut = PostgresBalanceSheetRepository(pool);
    });

    tearDownAll(() => pool.close());
    setUp(() => entityId = 'bs-${const Uuid().v4()}');

    Future<String> insert(String table, Map<String, Object?> values) async {
      final Map<String, Object?> all = {'entity_id': entityId, ...values};
      final String names = all.keys.join(', ');
      final String params = all.entries
          .map((e) => e.key.endsWith('_id') && e.key != 'entity_id'
              ? '@${e.key}::uuid'
              : e.key.endsWith('_date')
                  ? '@${e.key}::date'
                  : e.key.endsWith('_at')
                      ? '@${e.key}::timestamptz'
                      : e.key == 'transaction_type'
                          ? '@${e.key}::transaction_type'
                          : e.key == 'direction'
                              ? '@${e.key}::gl_direction'
                              : e.key == 'contact_type'
                                  ? '@${e.key}::contact_type'
                                  : '@${e.key}')
          .join(', ');
      final Result r = await pool.execute(
          Sql.named('INSERT INTO $table ($names) VALUES ($params) RETURNING id::text AS id'),
          parameters: all);
      return r.first.toColumnMap()['id'] as String;
    }

    Future<String> account(String name, {String? deletedAt}) => insert('bank_accounts', {
          'bank_name': 'CBA',
          'account_name': name,
          'bsb': '062000',
          'account_number': '${name.hashCode.abs() % 100000000}'.padLeft(8, '0'),
          'account_type': 'transaction',
          'deleted_at': deletedAt,
        });
    Future<void> balance(String accountId, String date, int cents) =>
        insert('closing_bank_balances', {
          'bank_account_id': accountId,
          'balance_date': date,
          'balance_cents': cents,
          'statement_period': 'p',
        });

    late String contactId, gstGl, freeGl;
    Future<void> references() async {
      contactId = await insert('contacts',
          {'name': 'Acme', 'contact_type': 'person', 'gst_registered': false});
      gstGl = await insert('general_ledger', {
        'label': 'G1',
        'description': 'GST',
        'gst_applicable': true,
        'direction': 'money_in',
      });
      freeGl = await insert('general_ledger', {
        'label': 'G2',
        'description': 'Free',
        'gst_applicable': false,
        'direction': 'money_in',
      });
    }

    Future<void> transaction(String date, int amount, int gst,
            {bool credit = true, bool cash = false, String receipt = 'R', String? gl}) =>
        insert('transactions', {
          'contact_id': contactId,
          'general_ledger_id': gl ?? gstGl,
          'amount': amount,
          'gst_amount': gst,
          'transaction_type': credit ? 'credit' : 'debit',
          'receipt_number': receipt,
          'description': '',
          'transaction_date': date,
          'is_cash': cash,
        });

    test('bank balances: latest by the date; closed accounts only if stated on it', () async {
      // Arrange
      final String everyday = await account('Everyday');
      await balance(everyday, '2025-11-30', 1);
      await balance(everyday, '2025-12-31', 2);
      await balance(everyday, '2026-01-31', 3);
      await account('New');
      final String closed = await account('Closed later', deletedAt: '2026-02-01');
      await balance(closed, '2025-12-31', 4);
      final String gone = await account('Closed before', deletedAt: '2025-06-01');
      await balance(gone, '2025-05-31', 5);

      // Act
      final List<BankBalanceAt> all = await sut.findBankBalances(yearEnd, entityId: entityId);

      // Assert
      expect({for (final b in all) b.accountName: (b.balanceDate?.month, b.balanceCents)},
          {'Everyday': (12, 2), 'New': (null, 0), 'Closed later': (12, 4)});
    });

    test('cash is a running total up to the date', () async {
      await references();
      expect(await sut.findCashBalance(yearEnd, entityId: entityId), isNull);
      await transaction('2025-12-31', 1000, 100, cash: true);
      await transaction('2025-12-01', 300, 0, cash: true, credit: false);
      await transaction('2026-01-01', 9999, 0, cash: true);
      await transaction('2025-12-01', 7777, 0);

      expect(await sut.findCashBalance(yearEnd, entityId: entityId), 800);
    });

    test('net GST covers the period and GST-applicable accounts only', () async {
      await references();
      await transaction('2025-10-01', 1000, 100);
      await transaction('2025-12-31', 400, 40, credit: false);
      await transaction('2025-09-30', 1000, 500);
      await transaction('2025-11-01', 1000, 500, gl: freeGl);

      expect(
          await sut.findNetGst(DateTime.utc(2025, 10, 1), yearEnd, entityId: entityId), 60);
    });

    test('unpaid invoices go by when the payment arrived, not when it was marked', () async {
      // Arrange
      await references();
      Future<void> invoice(String no, String date, int cents, {String? paidAt}) =>
          insert('invoices', {
            'invoice_number': no,
            'invoice_date': date,
            'contact_id': contactId,
            'total_amount_cents': cents,
            'total_gst_cents': cents ~/ 10,
            'paid_at': paidAt,
          });
      await invoice('unpaid', '2025-12-01', 1000);
      await invoice('next-year', '2026-01-01', 20000);
      // Banked 30 December, marked paid in January: already in the bank.
      await invoice('banked', '2025-12-02', 300000, paidAt: '2026-01-05T00:00:00Z');
      await transaction('2025-12-30', 300000, 30000, receipt: 'banked');
      // Paid in January: still owed at year end.
      await invoice('later', '2025-12-03', 50, paidAt: '2026-01-05T00:00:00Z');
      await transaction('2026-01-04', 50, 5, receipt: 'later');

      // Act / Assert
      expect(await sut.findUnpaidInvoices(yearEnd, entityId: entityId),
          (totalCents: 1155, gstCents: 105));
    });

    test('equipment totals skip deleted assets and count unvalued ones', () async {
      await insert('assets', {
        'asset_no': '1', 'asset_type': 'W', 'estimated_market_value_cents': 3000000000 //
      });
      await insert('assets', {'asset_no': '2', 'asset_type': 'W'});
      await insert('assets', {
        'asset_no': '3', 'asset_type': 'W', 'estimated_market_value_cents': 5,
        'deleted_at': '2025-01-01T00:00:00Z' //
      });

      final EquipmentTotals totals = await sut.findEquipment(entityId: entityId);

      expect((totals.totalCents, totals.unvaluedCount), (3000000000, 1));
    });

    test('saving replaces one date only, is audited, and survives backup and restore',
        () async {
      // Arrange
      final Map<String, Object> auth = {
        'auth.claims': <String, dynamic>{
          'https://shedbooks.com/entity_id': entityId,
          'sub': 'u',
          'email': 'a@example.org',
        },
      };
      final AuditChanges changes = AuditChanges();
      final BalanceSheetHandler handler = BalanceSheetHandler(
        get: GetBalanceSheetUseCase(sut),
        save: SaveBalanceSheetItemsUseCase(sut),
        repository: sut,
      );
      Future<Response> put(String date, Object body) => handler.handleSave(
          Request('PUT', Uri.parse('http://localhost/balance-sheet/$date'),
              body: jsonEncode(body), context: {...auth, 'audit.changes': changes}),
          date);
      Map<String, Object> bill(String d, int cents) =>
          {'category': 'unpaidBills', 'description': d, 'amountCents': cents};
      Future<List<(String, int)>> saved(DateTime date) async =>
          (await sut.findItems(date, entityId: entityId))
              .map((i) => (i.description, i.amountCents))
              .toList();

      // Act
      await put('2024-12-31', {'items': [bill('Last year', 1)]});
      await put('2025-12-31', {'items': [bill('Old', 2)]});
      final Response res =
          await put('2025-12-31', {'items': [bill('Power', 3), bill('Water', 4)]});

      // Assert
      expect(res.statusCode, 200);
      expect((jsonDecode(await res.readAsString()) as Map)['netAssetsCents'], -7);
      expect(await saved(yearEnd), [('Power', 3), ('Water', 4)]);
      expect(await saved(DateTime.utc(2024, 12, 31)), [('Last year', 1)]);
      expect(changes.data!['balanceDate'], '2025-12-31');

      for (final (String date, Object body) in [
        ('2025-06-31', {'items': <Object>[]}),
        ('2025-12-31', {'items': 'no'}),
        ('2025-12-31', {'items': [bill('Neg', -1)]}),
        ('2025-12-31', {'items': [{...bill('X', 1), 'category': 'nope'}]}),
      ]) {
        expect((await put(date, body)).statusCode, 400);
      }

      final BackupHandler backup =
          BackupHandler(pool: pool, crypto: BackupCrypto('test-backup-key-0123456789abcdef'));
      final Response file = await backup.handleBackup(
          Request('GET', Uri.parse('http://localhost/admin/backup'), context: auth));
      final List<int> bytes = await file.read().expand((c) => c).toList();
      await put('2025-12-31', {'items': <Object>[]});
      expect(await saved(yearEnd), isEmpty);
      final Response restored = await backup.handleRestore(Request(
          'POST', Uri.parse('http://localhost/admin/restore'),
          body: bytes, context: auth));
      expect(restored.statusCode, 200, reason: await restored.readAsString());
      expect(await saved(yearEnd), [('Power', 3), ('Water', 4)]);
    });

    test('everyone can read the page but only administrators can write', () async {
      final Result rows = await pool.execute(
          'SELECT role, can_read, can_write FROM role_page_permission_defaults '
          "WHERE page_key = 'reports-balance-sheet' ORDER BY role");

      expect(rows.map((r) => r.toList()), [
        ['administrator', true, true],
        ['contributor', true, false],
        ['viewer', true, false],
      ]);
    });
  }, skip: host == null ? 'TEST_DB_HOST not set — needs a real PostgreSQL database' : null);
}
