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

import '../../domain/entities/balance_sheet.dart';
import '../../domain/repositories/i_balance_sheet_repository.dart';

/// PostgreSQL implementation of [IBalanceSheetRepository].
class PostgresBalanceSheetRepository implements IBalanceSheetRepository {
  final Pool _pool;

  /// Creates a repository backed by [_pool].
  const PostgresBalanceSheetRepository(this._pool);

  /// Parameters: @entityId — the authenticated entity; @date — balance date.
  @override
  Future<List<BankBalanceAt>> findBankBalances(DateTime date, {required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT a.id::text AS id, a.account_name, b.balance_date, b.balance_cents
        FROM bank_accounts a
        LEFT JOIN LATERAL (
          SELECT c.balance_date, c.balance_cents
          FROM closing_bank_balances c
          WHERE c.entity_id = a.entity_id
            AND c.bank_account_id = a.id
            AND c.balance_date <= @date::date
          ORDER BY c.balance_date DESC
          LIMIT 1
        ) b ON TRUE
        WHERE a.entity_id = @entityId
          AND a.account_type <> 'cash'
          AND (a.deleted_at IS NULL OR b.balance_date = @date::date)
        ORDER BY a.sort_order, a.account_name
      '''),
      parameters: {'entityId': entityId, 'date': _iso(date)},
    );
    return result.map((r) {
      final Map<String, dynamic> row = r.toColumnMap();
      return BankBalanceAt(
        bankAccountId: row['id'] as String,
        accountName: row['account_name'] as String,
        balanceDate: row['balance_date'] as DateTime?,
        balanceCents: (row['balance_cents'] as int?) ?? 0,
      );
    }).toList();
  }

  /// Parameters: @entityId — the authenticated entity; @date — balance date.
  @override
  Future<int?> findCashBalance(DateTime date, {required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT SUM(CASE WHEN transaction_type = 'credit' THEN 1 ELSE -1 END
                   * (amount + gst_amount))::bigint AS cents
        FROM transactions
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
          AND is_cash
          AND transaction_date <= @date::date
      '''),
      parameters: {'entityId': entityId, 'date': _iso(date)},
    );
    return result.first.toColumnMap()['cents'] as int?;
  }

  /// `paid_at` is when the invoice was marked paid, which can be days after
  /// the money arrived. The payment's own transactions (receipt number =
  /// invoice number) carry the real date, so they decide; otherwise a
  /// payment banked just before the balance date but marked just after would
  /// be counted both in the bank and as still owed.
  ///
  /// Parameters: @entityId — the authenticated entity; @date — balance date.
  @override
  Future<({int totalCents, int gstCents})> findUnpaidInvoices(DateTime date,
      {required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT COALESCE(SUM(i.total_amount_cents + i.total_gst_cents), 0)::bigint AS total,
               COALESCE(SUM(i.total_gst_cents), 0)::bigint AS gst
        FROM invoices i
        WHERE i.entity_id = @entityId
          AND i.invoice_date <= @date::date
          AND (
            i.paid_at IS NULL
            OR COALESCE(
                 (SELECT MIN(t.transaction_date)
                  FROM transactions t
                  WHERE t.entity_id = i.entity_id
                    AND t.receipt_number = i.invoice_number
                    AND t.contact_id = i.contact_id
                    AND t.transaction_type = 'credit'
                    AND t.deleted_at IS NULL),
                 i.paid_at::date
               ) > @date::date
          )
      '''),
      parameters: {'entityId': entityId, 'date': _iso(date)},
    );
    final Map<String, dynamic> row = result.first.toColumnMap();
    return (totalCents: row['total'] as int, gstCents: row['gst'] as int);
  }

  /// Parameters: @entityId — the authenticated entity.
  @override
  Future<EquipmentTotals> findEquipment({required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT COALESCE(SUM(estimated_market_value_cents), 0)::bigint AS total,
               COUNT(*) FILTER (WHERE estimated_market_value_cents IS NULL) AS unvalued
        FROM assets
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'entityId': entityId},
    );
    final Map<String, dynamic> row = result.first.toColumnMap();
    return EquipmentTotals(
        totalCents: row['total'] as int, unvaluedCount: row['unvalued'] as int);
  }

  /// Same rule as the BAS report's 1A less 1B: only accounts flagged
  /// GST-applicable count.
  ///
  /// Parameters: @entityId — the authenticated entity; @from, @to — first and
  /// last transaction date, inclusive.
  @override
  Future<int> findNetGst(DateTime from, DateTime to, {required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT COALESCE(SUM(CASE WHEN t.transaction_type = 'credit' THEN 1 ELSE -1 END
                            * t.gst_amount), 0)::bigint AS cents
        FROM transactions t
        JOIN general_ledger g ON g.id = t.general_ledger_id AND g.entity_id = t.entity_id
        WHERE t.entity_id = @entityId
          AND t.deleted_at IS NULL
          AND g.gst_applicable
          AND t.transaction_date BETWEEN @from::date AND @to::date
      '''),
      parameters: {'entityId': entityId, 'from': _iso(from), 'to': _iso(to)},
    );
    return result.first.toColumnMap()['cents'] as int;
  }

  /// Parameters: @entityId — the authenticated entity; @date — balance date.
  @override
  Future<List<BalanceSheetItem>> findItems(DateTime date, {required String entityId}) async {
    final Result result = await _pool.execute(
      Sql.named('''
        SELECT category, description, amount_cents
        FROM balance_sheet_items
        WHERE entity_id = @entityId
          AND balance_date = @date::date
          AND deleted_at IS NULL
        ORDER BY line_no
      '''),
      parameters: {'entityId': entityId, 'date': _iso(date)},
    );
    return result.map((r) {
      final Map<String, dynamic> row = r.toColumnMap();
      return BalanceSheetItem(
        category: BalanceSheetItemCategory.values.byName(row['category'] as String),
        description: row['description'] as String,
        amountCents: row['amount_cents'] as int,
      );
    }).toList();
  }

  /// Parameters: @entityId — the authenticated entity; @date — balance date;
  /// @category, @description, @amountCents, @lineNo — one figure.
  @override
  Future<void> replaceItems(DateTime date, List<BalanceSheetItem> items,
      {required String entityId}) async {
    await _pool.runTx((tx) async {
      await tx.execute(
        Sql.named('''
          UPDATE balance_sheet_items
          SET deleted_at = NOW()
          WHERE entity_id = @entityId
            AND balance_date = @date::date
            AND deleted_at IS NULL
        '''),
        parameters: {'entityId': entityId, 'date': _iso(date)},
      );
      for (final (int index, BalanceSheetItem item) in items.indexed) {
        await tx.execute(
          Sql.named('''
            INSERT INTO balance_sheet_items
              (entity_id, balance_date, category, description, amount_cents, line_no)
            VALUES
              (@entityId, @date::date, @category, @description, @amountCents, @lineNo)
          '''),
          parameters: {
            'entityId': entityId,
            'date': _iso(date),
            'category': item.category.name,
            'description': item.description.trim(),
            'amountCents': item.amountCents,
            'lineNo': index + 1,
          },
        );
      }
    });
  }

  static String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
}
