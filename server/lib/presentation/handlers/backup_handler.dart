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

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import '../request_identity.dart';

import '../../infrastructure/encryption/backup_crypto.dart';
import '../../infrastructure/repositories/member_contact_sync.dart';

final _log = Logger('BackupHandler');

/// Handles entity-scoped backup and restore via HTTP.
///
/// Backup exports all rows belonging to the authenticated entity as a
/// structured JSON file. Restore deletes existing entity data and re-inserts
/// from the JSON file, wrapped in a single database transaction.
class BackupHandler {
  final Pool _pool;
  final BackupCrypto _crypto;

  /// [crypto] encrypts new backups with `BACKUP_KEY` and decrypts with it or
  /// any previous key (see bin/server.dart).
  const BackupHandler({required Pool pool, required BackupCrypto crypto})
      : _pool = pool,
        _crypto = crypto;

  static const _jsonbColumns = {'selected_account_pairs', 'changes'};

  /// GET /admin/backup
  ///
  /// Queries every table scoped to the authenticated entity and returns the
  /// result as a downloadable JSON attachment.
  Future<Response> handleBackup(Request request) async {
    if (!_isAuthenticated(request)) return _unauthorized();
    final entityId = _getEntityId(request);
    if (entityId == null) return _forbidden();

    try {
      final gl = await _queryRows('''
        SELECT id::text, entity_id, label, description, gst_applicable,
               direction::text AS direction, parent_id::text,
               created_at, updated_at, deleted_at
        FROM general_ledger WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final gstRates = await _queryRows('''
        SELECT id::text, entity_id, rate::text, effective_from,
               created_at, updated_at, deleted_at
        FROM gst_rates WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final contacts = await _queryRows('''
        SELECT id::text, entity_id, name,
               contact_type::text AS contact_type,
               gst_registered, abn, bsb, account_number,
               is_bpay, bpay_biller_code, bpay_reference, address,
               created_at, updated_at, deleted_at
        FROM contacts WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final transactions = await _queryRows('''
        SELECT id::text, entity_id, contact_id::text, general_ledger_id::text,
               amount, gst_amount,
               transaction_type::text AS transaction_type,
               receipt_number, payment_reference, description, transaction_date, is_cash,
               payment_method, created_at, updated_at, deleted_at, bank_matched,
               bank_account_id::text, split_group_id::text, split_line_no,
               gst_confirmed
        FROM transactions WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final bankAccounts = await _queryRows('''
        SELECT id::text, entity_id, bank_name, account_name, bsb,
               account_number, account_type, currency, is_system, sort_order,
               created_at, updated_at, deleted_at
        FROM bank_accounts WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final closingBalances = await _queryRows('''
        SELECT id::text, entity_id, bank_account_id::text, balance_date,
               balance_cents, statement_period, created_at
        FROM closing_bank_balances WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final lockedMonths = await _queryRows('''
        SELECT id::text, entity_id, month_year, locked_at, bank_account_id::text
        FROM locked_months WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final membershipFees = await _queryRows('''
        SELECT id::text, entity_id, year, fee_cents, created_at, updated_at
        FROM membership_fees WHERE entity_id = @entityId AND deleted_at IS NULL
      ''', {'entityId': entityId});

      final balanceSheetItems = await _queryRows('''
        SELECT id::text, entity_id, balance_date, category, description,
               amount_cents, line_no, created_at
        FROM balance_sheet_items WHERE entity_id = @entityId AND deleted_at IS NULL
      ''', {'entityId': entityId});

      final bankImports = await _queryRows('''
        SELECT id::text, entity_id, process_date, description,
               amount_cents, is_debit, imported_at
        FROM bank_imports WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final dashPrefs = await _queryRows(
        'SELECT entity_id, selected_gl_ids, selected_account_pairs '
        'FROM dashboard_preferences WHERE entity_id = @entityId',
        {'entityId': entityId},
      );

      final entityDetails = await _queryRows(
        'SELECT entity_id, name, abn, incorporation_identifier, '
        'money_in_receipt_format, money_out_receipt_format, apca_id, '
        'invoice_number_format, asset_no_format, '
        'created_at, updated_at FROM entity_details WHERE entity_id = @entityId',
        {'entityId': entityId},
      );

      final auditLog = await _queryRows('''
        SELECT id::text, entity_id, user_id, user_email, ip_address,
               method, path, action, table_name, record_id,
               status_code, changes, created_at
        FROM audit_log WHERE entity_id = @entityId
        ORDER BY created_at
      ''', {'entityId': entityId});

      final budgets = await _queryRows('''
        SELECT id::text, entity_id, year, created_at, updated_at
        FROM budgets WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final budgetLines = await _queryRows('''
        SELECT bl.id::text, bl.budget_id::text, bl.general_ledger_id::text,
               bl.month, bl.amount_cents
        FROM budget_lines bl
        JOIN budgets b ON b.id = bl.budget_id
        WHERE b.entity_id = @entityId
      ''', {'entityId': entityId});

      final budgetGlMappings = await _queryRows('''
        SELECT id::text, entity_id, external_code, external_name,
               general_ledger_id::text
        FROM budget_gl_mappings WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final cashflowManagerGlMappings = await _queryRows('''
        SELECT id::text, external_code, general_ledger_id::text
        FROM cashflow_manager_gl_mappings WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final invoices = await _queryRows('''
        SELECT id::text, entity_id, invoice_number, invoice_date,
               contact_id::text, total_amount_cents, total_gst_cents,
               paid_at, created_at, updated_at
        FROM invoices WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final invoiceLineItems = await _queryRows('''
        SELECT ili.id::text, ili.entity_id, ili.invoice_id::text,
               ili.description, ili.general_ledger_id::text,
               ili.amount_cents, ili.gst_cents, ili.created_at
        FROM invoice_line_items ili
        JOIN invoices i ON i.id = ili.invoice_id
        WHERE i.entity_id = @entityId
      ''', {'entityId': entityId});

      // street_address, email, phone, date_of_birth, emergency_contact_name,
      // emergency_contact_phone, and o365_mailbox_upn are already ciphertext
      // (app-level AES-256-GCM via FieldEncryptor) — round-tripped as opaque
      // strings, no decrypt/re-encrypt. date_of_birth is TEXT (not DATE)
      // since migration 038. `name`/`emergency_contact` are deprecated,
      // nullable legacy columns (migrations 039/040) kept only for history.
      final members = await _queryRows('''
        SELECT id::text, entity_id, name, first_name, last_name, date_joined,
               membership_status, membership_type_id::text, contact_id::text,
               street_address,
               po_box, email, phone,
               date_of_birth, emergency_contact, emergency_contact_name,
               emergency_contact_phone, woodworking_induction,
               metalworking_induction, gym_waiver, etag, o365_contact_id,
               o365_synced_at, o365_sync_failed_at, o365_mailbox_upn,
               o365_mailbox_created_at, shedbooks_app_role,
               shedbooks_app_role_set_at, created_at, updated_at, deleted_at
        FROM members WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      // Soft-deleted types are kept too — soft-deleted members may still
      // reference them.
      final membershipTypes = await _queryRows('''
        SELECT id::text, entity_id, name, created_at, updated_at, deleted_at
        FROM membership_types WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final assets = await _queryRows('''
        SELECT id::text, entity_id, asset_no, asset_type, description,
               brand, identification, serial_no, manufacture_year,
               estimated_market_value_cents, created_at, updated_at, deleted_at
        FROM assets WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final capexRequests = await _queryRows('''
        SELECT id::text, entity_id, request_no, request_date, prepared_by_name,
               description, what_is_requested, need_or_benefit,
               alternatives_considered, purchase_cost_cents, ongoing_costs_cents,
               other_costs_cents, cost_notes, total_amount_cents,
               quotes_received_count, status, decision_by_name, decision_at,
               decision_notes, executed_date, actual_spent_cents, invoice_id::text,
               created_at, updated_at, deleted_at
        FROM capex_requests WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final memberEquipmentTraining = await _queryRows('''
        SELECT id::text, entity_id, member_id::text, asset_id::text,
               trained_on::text AS trained_on, created_at, deleted_at
        FROM member_equipment_training WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      // certificate_pfx / certificate_password are already ciphertext
      // (app-level AES-256-GCM via FieldEncryptor) — pass them through
      // as opaque strings, do not decrypt/re-encrypt.
      final o365SyncSettings = await _queryRows('''
        SELECT entity_id, tenant_id, client_id, certificate_pfx,
               certificate_password, certificate_expires_at,
               initial_sync_completed_at, sharepoint_site_url,
               created_at, updated_at
        FROM o365_sync_settings WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      // Global role_page_permission_defaults / role_action_permission_defaults
      // are deliberately NOT included here — they are the platform-wide
      // baseline, not this entity's data, and must never be touched by
      // restoring one tenant's backup.
      final pagePermissionOverrides = await _queryRows('''
        SELECT entity_id, page_key, role, can_read, can_write
        FROM entity_page_permission_overrides WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final actionPermissionOverrides = await _queryRows('''
        SELECT entity_id, action_key, role, can_perform
        FROM entity_action_permission_overrides WHERE entity_id = @entityId
      ''', {'entityId': entityId});

      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
          '-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';

      final backup = <String, dynamic>{
        'version': 1,
        'entity_id': entityId,
        'exported_at': DateTime.now().toUtc().toIso8601String(),
        'general_ledger': gl,
        'gst_rates': gstRates,
        'contacts': contacts,
        'transactions': transactions,
        'bank_accounts': bankAccounts,
        'closing_bank_balances': closingBalances,
        'locked_months': lockedMonths,
        'membership_fees': membershipFees,
        'balance_sheet_items': balanceSheetItems,
        'bank_imports': bankImports,
        'dashboard_preferences': dashPrefs,
        'entity_details': entityDetails,
        'audit_log': auditLog,
        'budgets': budgets,
        'budget_lines': budgetLines,
        'budget_gl_mappings': budgetGlMappings,
        'cashflow_manager_gl_mappings': cashflowManagerGlMappings,
        'invoices': invoices,
        'invoice_line_items': invoiceLineItems,
        'membership_types': membershipTypes,
        'members': members,
        'assets': assets,
        'capex_requests': capexRequests,
        'member_equipment_training': memberEquipmentTraining,
        'o365_sync_settings': o365SyncSettings,
        'entity_page_permission_overrides': pagePermissionOverrides,
        'entity_action_permission_overrides': actionPermissionOverrides,
      };

      final jsonBytes = Uint8List.fromList(utf8.encode(jsonEncode(backup)));
      final bytes = _crypto.encryptAndCompress(jsonBytes);
      return Response.ok(
        bytes,
        headers: {
          'Content-Type': 'application/octet-stream',
          'Content-Disposition':
              'attachment; filename="shedbooks-backup-$stamp.bak"',
        },
      );
    } catch (e, st) {
      _log.severe('Backup failed for entity $entityId', e, st);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Backup failed: $e'}),
        headers: _jsonHeaders,
      );
    }
  }

  /// POST /admin/restore
  ///
  /// Accepts a JSON backup produced by [handleBackup]. Validates that the
  /// backup's entity_id matches the authenticated user, then within a single
  /// transaction deletes all existing entity data and re-inserts from the
  /// backup.
  Future<Response> handleRestore(Request request) async {
    if (!_isAuthenticated(request)) return _unauthorized();
    final entityId = _getEntityId(request);
    if (entityId == null) return _forbidden();

    final rawBytes =
        Uint8List.fromList(await request.read().expand((c) => c).toList());

    final Map<String, dynamic> backup;
    try {
      final Uint8List jsonBytes;
      if (BackupCrypto.isEncrypted(rawBytes)) {
        jsonBytes = _crypto.decryptAndDecompress(rawBytes);
      } else {
        // Legacy plain-JSON backup (.json files from before encryption).
        jsonBytes = rawBytes;
      }
      backup = jsonDecode(utf8.decode(jsonBytes)) as Map<String, dynamic>;
    } catch (e) {
      return Response(
        400,
        body: jsonEncode({'error': 'Invalid backup file: $e'}),
        headers: _jsonHeaders,
      );
    }

    if ((backup['version'] as int?) != 1) {
      return Response(
        400,
        body: jsonEncode({'error': 'Unsupported backup version'}),
        headers: _jsonHeaders,
      );
    }

    if ((backup['entity_id'] as String?) != entityId) {
      return Response(
        403,
        body: jsonEncode(
            {'error': 'Backup belongs to a different entity'}),
        headers: _jsonHeaders,
      );
    }

    try {
      await _pool.runTx((tx) async {
        // ── Delete existing entity data in reverse FK order ────────────────
        await _del(tx, 'audit_log', entityId);
        await _del(tx, 'budget_gl_mappings', entityId);
        await _del(tx, 'cashflow_manager_gl_mappings', entityId);
        await _del(tx, 'budgets', entityId); // cascades to budget_lines
        await _del(tx, 'transactions', entityId);
        await _del(tx, 'invoices', entityId); // cascades to invoice_line_items
        // Before contacts, which members reference (and before members and
        // assets, which the training rows reference).
        await _del(tx, 'member_equipment_training', entityId);
        await _del(tx, 'members', entityId);
        await _del(tx, 'contacts', entityId);
        await _del(tx, 'general_ledger', entityId);
        await _del(tx, 'gst_rates', entityId);
        await _del(tx, 'closing_bank_balances', entityId);
        await _del(tx, 'locked_months', entityId);
        // Backups taken before migration 071 have no membership_fees key —
        // keep the current fees rather than wiping them.
        if (backup.containsKey('membership_fees')) {
          await _del(tx, 'membership_fees', entityId);
        }
        // Likewise for balance_sheet_items (migration 073).
        if (backup.containsKey('balance_sheet_items')) {
          await _del(tx, 'balance_sheet_items', entityId);
        }
        await _del(tx, 'bank_imports', entityId);
        await _del(tx, 'bank_accounts', entityId);
        // After members, which reference it. Backups taken before migration
        // 072 have no membership_types key — keep the current types.
        if (backup.containsKey('membership_types')) {
          await _del(tx, 'membership_types', entityId);
        }
        await _del(tx, 'assets', entityId);
        await _del(tx, 'capex_requests', entityId);
        await _del(tx, 'o365_sync_settings', entityId);
        await _del(tx, 'entity_page_permission_overrides', entityId);
        await _del(tx, 'entity_action_permission_overrides', entityId);
        await tx.execute(
          Sql.named('DELETE FROM dashboard_preferences WHERE entity_id = @e'),
          parameters: {'e': entityId},
        );
        await tx.execute(
          Sql.named('DELETE FROM entity_details WHERE entity_id = @e'),
          parameters: {'e': entityId},
        );

        // ── Re-insert in FK dependency order ──────────────────────────────

        for (final r in _rows(backup, 'entity_details')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO entity_details
                (entity_id, name, abn, incorporation_identifier,
                 money_in_receipt_format, money_out_receipt_format, apca_id,
                 invoice_number_format, asset_no_format, created_at, updated_at)
              VALUES (
                @e, @name, @abn, @inc,
                @mir, @mor, @apca,
                @inf, @anf,
                @ca::timestamptz, @ua::timestamptz
              )
            '''),
            parameters: {
              'e': entityId,
              'name': r['name'] as String,
              'abn': r['abn'] as String,
              'inc': r['incorporation_identifier'] as String,
              'mir': (r['money_in_receipt_format'] as String?) ?? '',
              'mor': (r['money_out_receipt_format'] as String?) ?? '',
              'apca': r['apca_id'],
              'inf': (r['invoice_number_format'] as String?) ?? 'WMS-YY-###',
              'anf': (r['asset_no_format'] as String?) ?? 'YYYY-{S}-####',
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'dashboard_preferences')) {
          final glIds = r['selected_gl_ids'];
          final glIdsJson = glIds is String ? glIds : jsonEncode(glIds ?? []);
          final pairs = r['selected_account_pairs'];
          final pairsJson =
              pairs is String ? pairs : jsonEncode(pairs ?? []);
          await tx.execute(
            Sql.named('''
              INSERT INTO dashboard_preferences
                (entity_id, selected_gl_ids, selected_account_pairs)
              VALUES (
                @e,
                ARRAY(SELECT jsonb_array_elements_text(@glIds::jsonb)),
                @pairs::jsonb
              )
            '''),
            parameters: {
              'e': entityId,
              'glIds': glIdsJson,
              'pairs': pairsJson,
            },
          );
        }

        for (final r in _rows(backup, 'bank_accounts')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO bank_accounts
                (id, entity_id, bank_name, account_name, bsb, account_number,
                 account_type, currency, is_system, sort_order,
                 created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @bn, @an, @bsb, @anum,
                @at, @cur, @sys, @so,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'bn': r['bank_name'] as String,
              'an': r['account_name'] as String,
              'bsb': r['bsb'] as String,
              'anum': r['account_number'] as String,
              'at': r['account_type'] as String,
              'cur': r['currency'] as String,
              'sys': (r['is_system'] as bool?) ?? false,
              'so': (r['sort_order'] as int?) ?? 0,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        for (final r in _rows(backup, 'gst_rates')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO gst_rates
                (id, entity_id, rate, effective_from, created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @rate::numeric,
                @ef::date,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'rate': r['rate'] as String,
              'ef': _dateString(r['effective_from']),
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        // Insert all GL rows with parent_id = NULL first (self-referencing FK
        // requires parents to exist before children can reference them).
        final glRows = _rows(backup, 'general_ledger');
        for (final r in glRows) {
          await tx.execute(
            Sql.named('''
              INSERT INTO general_ledger
                (id, entity_id, label, description, gst_applicable,
                 direction, created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @lbl, @desc, @gst,
                @dir::gl_direction,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'lbl': r['label'] as String,
              'desc': r['description'] as String,
              'gst': r['gst_applicable'] as bool,
              'dir': r['direction'] as String,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }
        // Second pass: restore parent_id now that all rows exist.
        for (final r in glRows) {
          final parentId = r['parent_id'] as String?;
          if (parentId == null) continue;
          await tx.execute(
            Sql.named('''
              UPDATE general_ledger
              SET parent_id = @pid::uuid
              WHERE id = @id::uuid AND entity_id = @e
            '''),
            parameters: {
              'pid': parentId,
              'id': r['id'] as String,
              'e': entityId,
            },
          );
        }

        for (final r in _rows(backup, 'contacts')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO contacts
                (id, entity_id, name, contact_type, gst_registered, abn,
                 bsb, account_number, is_bpay, bpay_biller_code, bpay_reference,
                 address, created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @name, @ct::contact_type, @gst, @abn,
                @bsb, @anum, @isBpay, @billerCode, @ref, @addr,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'name': r['name'] as String,
              'ct': r['contact_type'] as String,
              'gst': r['gst_registered'] as bool,
              'abn': r['abn'],
              'bsb': r['bsb'],
              'anum': r['account_number'],
              'isBpay': r['is_bpay'] as bool? ?? false,
              'billerCode': r['bpay_biller_code'],
              'ref': r['bpay_reference'],
              'addr': r['address'],
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        for (final r in _rows(backup, 'invoices')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO invoices
                (id, entity_id, invoice_number, invoice_date,
                 contact_id, total_amount_cents, total_gst_cents,
                 paid_at, created_at, updated_at)
              VALUES (
                @id::uuid, @e, @num, @date::date,
                @cid::uuid, @total, @gst,
                @paid::timestamptz, @ca::timestamptz, @ua::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'num': r['invoice_number'] as String,
              'date': _dateString(r['invoice_date']),
              'cid': r['contact_id'] as String,
              'total': r['total_amount_cents'] as int,
              'gst': r['total_gst_cents'] as int,
              'paid': r['paid_at'],
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'invoice_line_items')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO invoice_line_items
                (id, entity_id, invoice_id, description,
                 general_ledger_id, amount_cents, gst_cents, created_at)
              VALUES (
                @id::uuid, @e, @iid::uuid, @desc,
                @glid::uuid, @cents, @gst, @ca::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'iid': r['invoice_id'] as String,
              'desc': r['description'] as String,
              'glid': r['general_ledger_id'] as String,
              'cents': r['amount_cents'] as int,
              'gst': r['gst_cents'] as int,
              'ca': r['created_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'transactions')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO transactions
                (id, entity_id, contact_id, general_ledger_id, amount,
                 gst_amount, transaction_type, receipt_number, payment_reference, description,
                 transaction_date, is_cash, payment_method, created_at, updated_at, deleted_at,
                 bank_matched, bank_account_id, split_group_id, split_line_no,
                 gst_confirmed)
              VALUES (
                @id::uuid, @e, @cid::uuid, @glid::uuid,
                @amt, @gst, @tt::transaction_type,
                @rcpt, @pref, @desc, @td::date, @ic, @pm,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz, @bm,
                @bai::uuid, @sgid::uuid, @sln, @gc
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'cid': r['contact_id'] as String,
              'glid': r['general_ledger_id'] as String,
              'amt': r['amount'] as int,
              'gst': r['gst_amount'] as int,
              'tt': r['transaction_type'] as String,
              'rcpt': r['receipt_number'] as String,
              'pref': r['payment_reference'] as String?,
              'desc': r['description'] as String,
              'td': _dateString(r['transaction_date']),
              'ic': (r['is_cash'] as bool?) ?? false,
              // Backups taken before migration 067 have no payment_method.
              'pm': (r['payment_method'] as String?) ?? 'directDebit',
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
              'bm': (r['bank_matched'] as bool?) ?? false,
              'bai': r['bank_account_id'] as String?,
              'sgid': r['split_group_id'] as String?,
              'sln': r['split_line_no'] as int?,
              // Absent from backups taken before migration 076.
              'gc': (r['gst_confirmed'] as bool?) ?? false,
            },
          );
        }

        for (final r in _rows(backup, 'closing_bank_balances')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO closing_bank_balances
                (id, entity_id, bank_account_id, balance_date,
                 balance_cents, statement_period, created_at)
              VALUES (
                @id::uuid, @e, @baid::uuid, @bd::date,
                @bc, @sp, @ca::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'baid': r['bank_account_id'] as String,
              'bd': _dateString(r['balance_date']),
              'bc': r['balance_cents'] as int,
              'sp': r['statement_period'] as String,
              'ca': r['created_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'locked_months')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO locked_months
                (id, entity_id, month_year, locked_at, bank_account_id)
              VALUES (
                @id::uuid, @e, @my, @la::timestamptz, @baid::uuid
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'my': r['month_year'] as String,
              'la': r['locked_at'] as String,
              'baid': r['bank_account_id'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'membership_fees')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO membership_fees
                (id, entity_id, year, fee_cents, created_at, updated_at)
              VALUES (
                @id::uuid, @e, @y, @fc, @ca::timestamptz, @ua::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'y': r['year'] as int,
              'fc': r['fee_cents'] as int,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'balance_sheet_items')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO balance_sheet_items
                (id, entity_id, balance_date, category, description,
                 amount_cents, line_no, created_at)
              VALUES (
                @id::uuid, @e, @bd::date, @cat, @desc, @ac, @ln, @ca::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'bd': _dateString(r['balance_date']),
              'cat': r['category'] as String,
              'desc': r['description'] as String,
              'ac': r['amount_cents'] as int,
              'ln': r['line_no'] as int,
              'ca': r['created_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'bank_imports')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO bank_imports
                (id, entity_id, process_date, description,
                 amount_cents, is_debit, imported_at)
              VALUES (
                @id::uuid, @e, @pd::date, @desc,
                @ac, @dbt, @ia::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'pd': _dateString(r['process_date']),
              'desc': r['description'] as String,
              'ac': r['amount_cents'] as int,
              'dbt': r['is_debit'] as bool,
              'ia': r['imported_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'audit_log')) {
          final changes = r['changes'];
          final changesJson =
              changes == null ? null : (changes is String ? changes : jsonEncode(changes));
          await tx.execute(
            Sql.named('''
              INSERT INTO audit_log
                (id, entity_id, user_id, user_email, ip_address,
                 method, path, action, table_name, record_id,
                 status_code, changes, created_at)
              VALUES (
                @id::uuid, @e, @uid, @ue, @ip,
                @meth, @path, @act, @tbl, @rid,
                @sc, @chg::jsonb, @ca::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'uid': r['user_id'] as String,
              'ue': r['user_email'] as String,
              'ip': r['ip_address'] as String,
              'meth': r['method'] as String,
              'path': r['path'] as String,
              'act': r['action'] as String,
              'tbl': r['table_name'] as String,
              'rid': r['record_id'],
              'sc': r['status_code'] as int,
              'chg': changesJson,
              'ca': r['created_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'budgets')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO budgets (id, entity_id, year, created_at, updated_at)
              VALUES (
                @id::uuid, @e, @yr,
                @ca::timestamptz, @ua::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'yr': r['year'] as int,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'budget_lines')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO budget_lines
                (id, budget_id, general_ledger_id, month, amount_cents)
              VALUES (
                @id::uuid, @bid::uuid, @glid::uuid, @month, @cents
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'bid': r['budget_id'] as String,
              'glid': r['general_ledger_id'] as String,
              'month': r['month'] as int,
              'cents': r['amount_cents'] as int,
            },
          );
        }

        for (final r in _rows(backup, 'budget_gl_mappings')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO budget_gl_mappings
                (id, entity_id, external_code, external_name, general_ledger_id)
              VALUES (
                @id::uuid, @e, @code, @name, @glid::uuid
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'code': r['external_code'] as String,
              'name': (r['external_name'] as String?) ?? '',
              'glid': r['general_ledger_id'] as String,
            },
          );
        }

        // Absent from backups taken before migration 070.
        for (final r in _rows(backup, 'cashflow_manager_gl_mappings')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO cashflow_manager_gl_mappings
                (id, entity_id, external_code, general_ledger_id)
              VALUES (@id::uuid, @e, @code, @glid::uuid)
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'code': r['external_code'] as String,
              'glid': r['general_ledger_id'] as String,
            },
          );
        }

        // Before members, which reference it.
        for (final r in _rows(backup, 'membership_types')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO membership_types
                (id, entity_id, name, created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @name, @ca::timestamptz, @ua::timestamptz,
                @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'name': r['name'] as String,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        for (final r in _rows(backup, 'members')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO members
                (id, entity_id, name, first_name, last_name, date_joined,
                 membership_status, membership_type_id, contact_id,
                 street_address, po_box,
                 email, phone,
                 date_of_birth, emergency_contact, emergency_contact_name,
                 emergency_contact_phone, woodworking_induction,
                 metalworking_induction, gym_waiver, etag, o365_contact_id,
                 o365_synced_at, o365_sync_failed_at, o365_mailbox_upn,
                 o365_mailbox_created_at, shedbooks_app_role,
                 shedbooks_app_role_set_at, created_at, updated_at,
                 deleted_at)
              VALUES (
                @id::uuid, @e, @name, @fn, @ln, @dj::date,
                @status, @mtid::uuid, @cid::uuid, @addr, @po, @email, @phone,
                @dob, @ec, @ecn,
                @ecp, @wi::date,
                @mi::date, @gw::date, @etag, @ocid,
                @osync::timestamptz, @ofail::timestamptz, @mupn,
                @mcreated::timestamptz, @role, @roleSetAt::timestamptz,
                @ca::timestamptz,
                @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'name': r['name'],
              'fn': r['first_name'] as String,
              'ln': r['last_name'] as String,
              'dj': r['date_joined'] == null
                  ? null
                  : _dateString(r['date_joined']),
              'status': r['membership_status'],
              // Absent from backups taken before migration 072.
              'mtid': r['membership_type_id'],
              // Absent from backups taken before migration 075.
              'cid': r['contact_id'],
              'addr': r['street_address'],
              'po': r['po_box'],
              'email': r['email'],
              'phone': r['phone'],
              // date_of_birth is TEXT (encrypted ciphertext or legacy
              // plaintext "YYYY-MM-DD") since migration 038 — round-tripped
              // as an opaque string, not cast to ::date.
              'dob': r['date_of_birth'],
              'ec': r['emergency_contact'],
              'ecn': r['emergency_contact_name'],
              'ecp': r['emergency_contact_phone'],
              'wi': r['woodworking_induction'] == null
                  ? null
                  : _dateString(r['woodworking_induction']),
              'mi': r['metalworking_induction'] == null
                  ? null
                  : _dateString(r['metalworking_induction']),
              'gw': r['gym_waiver'] == null
                  ? null
                  : _dateString(r['gym_waiver']),
              'etag': r['etag'] as String,
              'ocid': r['o365_contact_id'],
              'osync': r['o365_synced_at'],
              'ofail': r['o365_sync_failed_at'],
              'mupn': r['o365_mailbox_upn'],
              'mcreated': r['o365_mailbox_created_at'],
              'role': r['shedbooks_app_role'],
              'roleSetAt': r['shedbooks_app_role_set_at'],
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        // Backups taken before migration 075 have members without contacts.
        if (_rows(backup, 'members').any((r) => !r.containsKey('contact_id'))) {
          await MemberContactSync.run(tx, entityId);
        }

        for (final r in _rows(backup, 'assets')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO assets
                (id, entity_id, asset_no, asset_type, description, brand,
                 identification, serial_no, manufacture_year,
                 estimated_market_value_cents, created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @no, @type, @desc, @brand,
                @ident, @serial, @myr,
                @val, @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'no': r['asset_no'] as String,
              'type': r['asset_type'] as String,
              'desc': r['description'],
              'brand': r['brand'],
              'ident': r['identification'],
              'serial': r['serial_no'],
              'myr': r['manufacture_year'],
              'val': r['estimated_market_value_cents'],
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        // After members and assets — it references both. Absent from
        // backups taken before migration 066 (_rows then yields nothing).
        for (final r in _rows(backup, 'member_equipment_training')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO member_equipment_training
                (id, entity_id, member_id, asset_id, trained_on,
                 created_at, deleted_at)
              VALUES (
                @id::uuid, @e, @mid::uuid, @aid::uuid, @on::date,
                @ca::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'mid': r['member_id'] as String,
              'aid': r['asset_id'] as String,
              'on': r['trained_on'] as String,
              'ca': r['created_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        for (final r in _rows(backup, 'capex_requests')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO capex_requests
                (id, entity_id, request_no, request_date, prepared_by_name,
                 description, what_is_requested, need_or_benefit,
                 alternatives_considered, purchase_cost_cents, ongoing_costs_cents,
                 other_costs_cents, cost_notes, total_amount_cents,
                 quotes_received_count, status, decision_by_name, decision_at,
                 decision_notes, executed_date, actual_spent_cents, invoice_id,
                 created_at, updated_at, deleted_at)
              VALUES (
                @id::uuid, @e, @no, @date::date, @prep,
                @desc, @what, @need,
                @alt, @purchase, @ongoing,
                @other, @notes, @total,
                @quotes, @status, @decBy, @decAt::timestamptz,
                @decNotes, @execDate::date, @actualSpent, @invoiceId::uuid,
                @ca::timestamptz, @ua::timestamptz, @da::timestamptz
              )
            '''),
            parameters: {
              'id': r['id'] as String,
              'e': entityId,
              'no': r['request_no'] as String,
              'date': _dateString(r['request_date']),
              'prep': r['prepared_by_name'] as String,
              'desc': r['description'] as String,
              'what': r['what_is_requested'] as String,
              'need': r['need_or_benefit'] as String,
              'alt': r['alternatives_considered'],
              'purchase': r['purchase_cost_cents'] as int,
              'ongoing': r['ongoing_costs_cents'],
              'other': r['other_costs_cents'],
              'notes': r['cost_notes'],
              'total': r['total_amount_cents'] as int,
              'quotes': r['quotes_received_count'],
              'status': r['status'] as String,
              'decBy': r['decision_by_name'],
              'decAt': r['decision_at'],
              'decNotes': r['decision_notes'],
              'execDate': r['executed_date'] == null
                  ? null
                  : _dateString(r['executed_date']),
              'actualSpent': r['actual_spent_cents'],
              'invoiceId': r['invoice_id'],
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
              'da': r['deleted_at'],
            },
          );
        }

        // certificate_pfx / certificate_password are round-tripped as the
        // opaque ciphertext produced by FieldEncryptor at backup time — no
        // decrypt/re-encrypt needed here.
        for (final r in _rows(backup, 'o365_sync_settings')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO o365_sync_settings
                (entity_id, tenant_id, client_id, certificate_pfx,
                 certificate_password, certificate_expires_at,
                 initial_sync_completed_at, sharepoint_site_url,
                 created_at, updated_at)
              VALUES (
                @e, @tid, @cid, @pfx,
                @pw, @cexp::timestamptz,
                @isc::timestamptz, @spurl, @ca::timestamptz, @ua::timestamptz
              )
            '''),
            parameters: {
              'e': entityId,
              'tid': r['tenant_id'] as String,
              'cid': r['client_id'] as String,
              'pfx': r['certificate_pfx'] as String,
              'pw': r['certificate_password'] as String,
              'cexp': r['certificate_expires_at'],
              'isc': r['initial_sync_completed_at'],
              // Absent from backups taken before migration 068.
              'spurl': r['sharepoint_site_url'] as String?,
              'ca': r['created_at'] as String,
              'ua': r['updated_at'] as String,
            },
          );
        }

        for (final r in _rows(backup, 'entity_page_permission_overrides')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO entity_page_permission_overrides
                (entity_id, page_key, role, can_read, can_write)
              VALUES (@e, @pageKey, @role, @canRead, @canWrite)
            '''),
            parameters: {
              'e': entityId,
              'pageKey': r['page_key'] as String,
              'role': r['role'] as String,
              'canRead': r['can_read'] as bool,
              'canWrite': r['can_write'] as bool,
            },
          );
        }

        for (final r in _rows(backup, 'entity_action_permission_overrides')) {
          await tx.execute(
            Sql.named('''
              INSERT INTO entity_action_permission_overrides
                (entity_id, action_key, role, can_perform)
              VALUES (@e, @actionKey, @role, @canPerform)
            '''),
            parameters: {
              'e': entityId,
              'actionKey': r['action_key'] as String,
              'role': r['role'] as String,
              'canPerform': r['can_perform'] as bool,
            },
          );
        }
      });

      return Response.ok(
        jsonEncode({'message': 'Restore completed successfully'}),
        headers: _jsonHeaders,
      );
    } catch (e, st) {
      _log.severe('Restore failed for entity $entityId', e, st);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Restore failed: $e'}),
        headers: _jsonHeaders,
      );
    }
  }

  Future<List<Map<String, dynamic>>> _queryRows(
    String sql,
    Map<String, dynamic> params,
  ) async {
    final result = await _pool.execute(Sql.named(sql), parameters: params);
    return result.map((row) => _serialize(row.toColumnMap())).toList();
  }

  static Future<void> _del(TxSession tx, String table, String entityId) =>
      tx.execute(
        Sql.named('DELETE FROM $table WHERE entity_id = @e'),
        parameters: {'e': entityId},
      );

  static Map<String, dynamic> _serialize(Map<String, dynamic> row) {
    return row.map((key, value) {
      if (value is DateTime) return MapEntry(key, value.toIso8601String());
      // JSONB can arrive as a decoded Dart object or a raw JSON string.
      // Decode strings for known JSONB columns so they serialize cleanly.
      if (value is String && _jsonbColumns.contains(key)) {
        try {
          return MapEntry(key, jsonDecode(value));
        } catch (_) {}
      }
      return MapEntry(key, value);
    });
  }

  static List<Map<String, dynamic>> _rows(
          Map<String, dynamic> backup, String table) =>
      ((backup[table] as List?) ?? []).cast<Map<String, dynamic>>();

  /// Returns the date portion of a value that may be an ISO timestamp string
  /// or a DateTime (as serialized by [_serialize]).
  static String _dateString(dynamic value) {
    if (value == null) return '';
    final s = value.toString();
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  static bool _isAuthenticated(Request request) =>
      request.context['auth.claims'] != null;

  static String? _getEntityId(Request request) => resolveEntityId(request);

  static Response _unauthorized() => Response.unauthorized(
        jsonEncode({'error': 'Authentication required'}),
        headers: _jsonHeaders,
      );

  static Response _forbidden() => Response.forbidden(
        jsonEncode({'error': 'No entity ID in token'}),
        headers: _jsonHeaders,
      );

  static const Map<String, String> _jsonHeaders = {
    HttpHeaders.contentTypeHeader: 'application/json',
  };
}
