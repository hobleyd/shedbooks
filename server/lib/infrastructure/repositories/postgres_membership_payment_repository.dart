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

import '../../domain/entities/membership_payment.dart';
import '../../domain/repositories/i_membership_payment_repository.dart';

/// PostgreSQL implementation of [IMembershipPaymentRepository].
class PostgresMembershipPaymentRepository implements IMembershipPaymentRepository {
  final Pool _pool;

  /// Creates a repository backed by [_pool].
  PostgresMembershipPaymentRepository(this._pool);

  /// Parameters: @entityId — the authenticated entity; @glLabel — label of
  /// the root GL account (its active descendants, via parent_id, are
  /// included). Only credits (Money In) count.
  @override
  Future<List<MembershipPayment>> findPayments({
    required String entityId,
    required String glLabel,
  }) async {
    final result = await _pool.execute(
      Sql.named('''
        WITH RECURSIVE gl_tree AS (
          SELECT id
          FROM general_ledger
          WHERE entity_id = @entityId
            AND label = @glLabel
            AND deleted_at IS NULL
          UNION
          SELECT child.id
          FROM general_ledger child
          JOIN gl_tree ON child.parent_id = gl_tree.id
          WHERE child.entity_id = @entityId
            AND child.deleted_at IS NULL
        )
        SELECT t.contact_id::text AS contact_id,
               c.name             AS contact_name,
               t.transaction_date,
               t.amount
        FROM transactions t
        JOIN gl_tree g ON g.id = t.general_ledger_id
        JOIN contacts c ON c.id = t.contact_id AND c.entity_id = t.entity_id
        WHERE t.entity_id = @entityId
          AND t.transaction_type = 'credit'
          AND t.deleted_at IS NULL
        ORDER BY t.transaction_date
      '''),
      parameters: {'entityId': entityId, 'glLabel': glLabel},
    );
    return result.map((row) {
      final Map<String, dynamic> m = row.toColumnMap();
      final DateTime d = m['transaction_date'] as DateTime;
      return MembershipPayment(
        contactId: m['contact_id'] as String,
        contactName: m['contact_name'] as String,
        transactionDate: DateTime.utc(d.year, d.month, d.day),
        amountCents: m['amount'] as int,
      );
    }).toList();
  }
}
