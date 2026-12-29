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
import 'package:uuid/uuid.dart';

import '../../domain/entities/contact.dart';
import '../../domain/exceptions/contact_exception.dart';
import '../../domain/repositories/i_contact_repository.dart';
import '../encryption/field_encryptor.dart';
import 'member_contact_sync.dart';

/// PostgreSQL implementation of [IContactRepository].
class PostgresContactRepository implements IContactRepository {
  final Pool _pool;
  final Uuid _uuid;
  final FieldEncryptor _enc;

  PostgresContactRepository(this._pool, FieldEncryptor encryptor, [Uuid? uuid])
      : _enc = encryptor,
        _uuid = uuid ?? const Uuid();

  static const String _columns = '''
    id, name, contact_type::text, gst_registered, abn, bsb, account_number,
    is_bpay, bpay_biller_code, bpay_reference, address, created_at, updated_at, deleted_at,
    (SELECT m.id::text FROM members m
     WHERE m.contact_id = contacts.id
       AND m.entity_id = contacts.entity_id
       AND m.deleted_at IS NULL) AS member_id
  ''';

  @override
  Future<Contact> create({
    required String entityId,
    required String name,
    required ContactType contactType,
    required bool gstRegistered,
    String? abn,
    String? bsb,
    String? accountNumber,
    bool isBpay = false,
    String? bpayBillerCode,
    String? bpayReference,
    String? address,
  }) async {
    final id = _uuid.v4();
    final result = await _pool.execute(
      Sql.named('''
        INSERT INTO contacts (id, entity_id, name, contact_type, gst_registered, abn, bsb, account_number,
                               is_bpay, bpay_biller_code, bpay_reference, address)
        VALUES (@id::uuid, @entityId, @name, @contactType::contact_type, @gstRegistered, @abn, @bsb, @accountNumber,
                @isBpay, @bpayBillerCode, @bpayReference, @address)
        RETURNING $_columns
      '''),
      parameters: {
        'id': id,
        'entityId': entityId,
        'name': name,
        'contactType': contactType.name,
        'gstRegistered': gstRegistered,
        'abn': abn,
        'bsb': bsb != null ? _enc.encrypt(bsb) : null,
        'accountNumber': accountNumber != null ? _enc.encrypt(accountNumber) : null,
        'isBpay': isBpay,
        'bpayBillerCode': bpayBillerCode != null ? _enc.encrypt(bpayBillerCode) : null,
        'bpayReference': bpayReference != null ? _enc.encrypt(bpayReference) : null,
        'address': address,
      },
    );
    return _mapRow(result.first.toColumnMap());
  }

  @override
  Future<Contact?> findById(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM contacts
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );

    if (result.isEmpty) return null;
    return _mapRow(result.first.toColumnMap());
  }

  @override
  Future<List<Contact>> findAll({required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM contacts
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
        ORDER BY name ASC
      '''),
      parameters: {'entityId': entityId},
    );

    return result.map((row) => _mapRow(row.toColumnMap())).toList();
  }

  @override
  Future<Contact> update({
    required String id,
    required String entityId,
    required String name,
    required ContactType contactType,
    required bool gstRegistered,
    String? abn,
    String? bsb,
    String? accountNumber,
    bool isBpay = false,
    String? bpayBillerCode,
    String? bpayReference,
    String? address,
  }) async {
    final result = await _pool.execute(
      Sql.named('''
        UPDATE contacts
        SET name              = @name,
            contact_type      = @contactType::contact_type,
            gst_registered    = @gstRegistered,
            abn               = @abn,
            bsb               = @bsb,
            account_number    = @accountNumber,
            is_bpay           = @isBpay,
            bpay_biller_code  = @bpayBillerCode,
            bpay_reference    = @bpayReference,
            address           = @address,
            updated_at        = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
        RETURNING $_columns
      '''),
      parameters: {
        'id': id,
        'entityId': entityId,
        'name': name,
        'contactType': contactType.name,
        'gstRegistered': gstRegistered,
        'abn': abn,
        'bsb': bsb != null ? _enc.encrypt(bsb) : null,
        'accountNumber': accountNumber != null ? _enc.encrypt(accountNumber) : null,
        'isBpay': isBpay,
        'bpayBillerCode': bpayBillerCode != null ? _enc.encrypt(bpayBillerCode) : null,
        'bpayReference': bpayReference != null ? _enc.encrypt(bpayReference) : null,
        'address': address,
      },
    );

    if (result.isEmpty) throw ContactNotFoundException(id);
    return _mapRow(result.first.toColumnMap());
  }

  @override
  Future<void> delete(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        UPDATE contacts
        SET deleted_at = NOW(),
            updated_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );

    if (result.affectedRows == 0) throw ContactNotFoundException(id);
  }

  /// Parameters: @entityId — the authenticated entity; @keepId — the surviving
  /// contact; @mergeIds — comma-separated ids merged into it; the rest are the
  /// surviving contact's payment details (encrypted) and address.
  @override
  Future<Contact> merge({
    required String entityId,
    required Contact kept,
    required List<String> mergeIds,
  }) {
    final Map<String, dynamic> ids = {
      'entityId': entityId,
      'keepId': kept.id,
      'mergeIds': mergeIds.join(','),
    };
    return _pool.runTx((TxSession tx) async {
      await MemberContactSync.lock(tx, entityId);

      final Result deleted = await tx.execute(
        Sql.named('''
          UPDATE contacts
          SET deleted_at = NOW(),
              updated_at = NOW()
          WHERE id = ANY(string_to_array(@mergeIds, ',')::uuid[])
            AND entity_id = @entityId
            AND deleted_at IS NULL
        '''),
        parameters: {'entityId': entityId, 'mergeIds': ids['mergeIds']},
      );
      if (deleted.affectedRows != mergeIds.length) {
        throw ContactNotFoundException(mergeIds.join(', '));
      }

      final Result saved = await tx.execute(
        Sql.named('''
          UPDATE contacts
          SET bsb              = @bsb,
              account_number   = @accountNumber,
              is_bpay          = @isBpay,
              bpay_biller_code = @bpayBillerCode,
              bpay_reference   = @bpayReference,
              address          = @address,
              updated_at       = NOW()
          WHERE id = @keepId::uuid
            AND entity_id = @entityId
            AND deleted_at IS NULL
        '''),
        parameters: {
          'keepId': kept.id,
          'entityId': entityId,
          'bsb': _encrypt(kept.bsb),
          'accountNumber': _encrypt(kept.accountNumber),
          'isBpay': kept.isBpay,
          'bpayBillerCode': _encrypt(kept.bpayBillerCode),
          'bpayReference': _encrypt(kept.bpayReference),
          'address': kept.address,
        },
      );
      if (saved.affectedRows == 0) throw ContactNotFoundException(kept.id);

      await tx.execute(
        Sql.named('''
          UPDATE transactions
          SET contact_id = @keepId::uuid,
              updated_at = NOW()
          WHERE contact_id = ANY(string_to_array(@mergeIds, ',')::uuid[])
            AND entity_id = @entityId
            AND deleted_at IS NULL
        '''),
        parameters: ids,
      );
      await tx.execute(
        Sql.named('''
          UPDATE invoices
          SET contact_id = @keepId::uuid,
              updated_at = NOW()
          WHERE contact_id = ANY(string_to_array(@mergeIds, ',')::uuid[])
            AND entity_id = @entityId
        '''),
        parameters: ids,
      );
      await tx.execute(
        Sql.named('''
          UPDATE members
          SET contact_id = @keepId::uuid
          WHERE contact_id = ANY(string_to_array(@mergeIds, ',')::uuid[])
            AND entity_id = @entityId
        '''),
        parameters: ids,
      );
      // Also links a member left unlinked only by the duplicate just merged.
      await MemberContactSync.run(tx, entityId);

      return _readBack(tx, kept.id, entityId);
    });
  }

  /// Parameters: @contactId, @memberId — the pair to link; @entityId — the
  /// authenticated entity.
  @override
  Future<Contact> linkToMember({
    required String entityId,
    required String contactId,
    required String memberId,
  }) {
    return _pool.runTx((TxSession tx) async {
      await MemberContactSync.lock(tx, entityId);
      final Result linked = await tx.execute(
        Sql.named('''
          UPDATE members
          SET contact_id = @contactId::uuid
          WHERE id = @memberId::uuid
            AND entity_id = @entityId
            AND deleted_at IS NULL
            AND contact_id IS NULL
        '''),
        parameters: {'contactId': contactId, 'memberId': memberId, 'entityId': entityId},
      );
      if (linked.affectedRows == 0) {
        throw const ContactMemberConflictException('That member already has a contact');
      }
      await MemberContactSync.run(tx, entityId);
      return _readBack(tx, contactId, entityId);
    });
  }

  Future<Contact> _readBack(TxSession tx, String id, String entityId) async {
    final Result result = await tx.execute(
      Sql.named('''
        SELECT $_columns
        FROM contacts
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );
    if (result.isEmpty) throw ContactNotFoundException(id);
    return _mapRow(result.first.toColumnMap());
  }

  String? _encrypt(String? value) => value != null ? _enc.encrypt(value) : null;

  Contact _mapRow(Map<String, dynamic> row) {
    return Contact(
      id: row['id'].toString(),
      name: row['name'] as String,
      contactType: ContactType.values.byName(row['contact_type'] as String),
      gstRegistered: row['gst_registered'] as bool,
      abn: (row['abn'] as String?)?.trim(),
      bsb: row['bsb'] != null ? _enc.decrypt(row['bsb'] as String) : null,
      accountNumber: row['account_number'] != null
          ? _enc.decrypt(row['account_number'] as String)
          : null,
      isBpay: row['is_bpay'] as bool,
      bpayBillerCode: row['bpay_biller_code'] != null
          ? _enc.decrypt(row['bpay_biller_code'] as String)
          : null,
      bpayReference: row['bpay_reference'] != null
          ? _enc.decrypt(row['bpay_reference'] as String)
          : null,
      address: row['address'] as String?,
      memberId: row['member_id'] as String?,
      createdAt: row['created_at'] as DateTime,
      updatedAt: row['updated_at'] as DateTime,
      deletedAt: row['deleted_at'] as DateTime?,
    );
  }
}
