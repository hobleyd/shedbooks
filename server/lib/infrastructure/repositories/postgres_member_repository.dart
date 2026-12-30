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

import '../../domain/entities/member.dart';
import '../../domain/exceptions/member_exception.dart';
import '../../domain/repositories/i_member_repository.dart';
import '../encryption/field_encryptor.dart';
import 'member_contact_sync.dart';

/// PostgreSQL implementation of [IMemberRepository].
///
/// The fields [streetAddress], [email], [phone], [dateOfBirth],
/// [emergencyContactName], and [emergencyContactPhone] are stored encrypted
/// with AES-256-GCM via [FieldEncryptor]. Legacy plaintext rows are returned
/// as-is and re-encrypted on the next write.
class PostgresMemberRepository implements IMemberRepository {
  final Pool _pool;
  final Uuid _uuid;
  final FieldEncryptor _enc;

  PostgresMemberRepository(this._pool, FieldEncryptor encryptor, [Uuid? uuid])
      : _enc = encryptor,
        _uuid = uuid ?? const Uuid();

  static const _columns = '''
    id, entity_id, contact_id, first_name, last_name, date_joined, membership_status,
    membership_type_id, street_address, po_box, email, phone, date_of_birth,
    emergency_contact_name, emergency_contact_phone,
    woodworking_induction, metalworking_induction, gym_waiver,
    etag, o365_contact_id, o365_synced_at, o365_sync_failed_at,
    o365_mailbox_upn, o365_mailbox_created_at,
    shedbooks_app_role, shedbooks_app_role_set_at,
    created_at, updated_at, deleted_at
  ''';

  @override
  Future<Member> create({
    required String entityId,
    required String firstName,
    required String lastName,
    DateTime? dateJoined,
    String? membershipStatus,
    String? membershipTypeId,
    String? streetAddress,
    String? poBox,
    String? email,
    String? phone,
    DateTime? dateOfBirth,
    String? emergencyContactName,
    String? emergencyContactPhone,
    DateTime? woodworkingInduction,
    DateTime? metalworkingInduction,
    DateTime? gymWaiver,
  }) async {
    final id = _uuid.v4();
    return _pool.runTx((TxSession tx) async {
      await MemberContactSync.lock(tx, entityId);
      await tx.execute(
        Sql.named('''
          INSERT INTO members (
            id, entity_id, first_name, last_name, date_joined, membership_status,
            membership_type_id, street_address, po_box, email, phone, date_of_birth,
            emergency_contact_name, emergency_contact_phone,
            woodworking_induction, metalworking_induction, gym_waiver
          ) VALUES (
            @id::uuid, @entityId, @firstName, @lastName, @dateJoined, @membershipStatus,
            @membershipTypeId::uuid, @streetAddress, @poBox, @email, @phone, @dateOfBirth,
            @emergencyContactName, @emergencyContactPhone,
            @woodworkingInduction, @metalworkingInduction, @gymWaiver
          )
        '''),
        parameters: {
          'id': id,
          'entityId': entityId,
          'firstName': firstName,
          'lastName': lastName,
          'dateJoined': dateJoined,
          'membershipStatus': membershipStatus,
          'membershipTypeId': membershipTypeId,
          'streetAddress': _encStr(streetAddress),
          'poBox': poBox,
          'email': _encStr(email),
          'phone': _encStr(phone),
          'dateOfBirth': _encDate(dateOfBirth),
          'emergencyContactName': _encStr(emergencyContactName),
          'emergencyContactPhone': _encStr(emergencyContactPhone),
          'woodworkingInduction': woodworkingInduction,
          'metalworkingInduction': metalworkingInduction,
          'gymWaiver': gymWaiver,
        },
      );
      return (await _syncAndReload(tx, entityId, [id])).single;
    });
  }

  @override
  Future<Member?> findById(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM members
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
  Future<List<Member>> findAll({required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM members
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
        ORDER BY last_name ASC, first_name ASC
      '''),
      parameters: {'entityId': entityId},
    );
    return result.map((row) => _mapRow(row.toColumnMap())).toList();
  }

  @override
  Future<Member> update({
    required String id,
    required String entityId,
    required String firstName,
    required String lastName,
    DateTime? dateJoined,
    String? membershipStatus,
    String? membershipTypeId,
    String? streetAddress,
    String? poBox,
    String? email,
    String? phone,
    DateTime? dateOfBirth,
    String? emergencyContactName,
    String? emergencyContactPhone,
    DateTime? woodworkingInduction,
    DateTime? metalworkingInduction,
    DateTime? gymWaiver,
  }) async {
    return _pool.runTx((TxSession tx) async {
      await MemberContactSync.lock(tx, entityId);
      final result = await tx.execute(
        Sql.named('''
          UPDATE members
          SET first_name               = @firstName,
              last_name                = @lastName,
              date_joined              = @dateJoined,
              membership_status        = @membershipStatus,
              membership_type_id       = @membershipTypeId::uuid,
              street_address           = @streetAddress,
              po_box                   = @poBox,
              email                    = @email,
              phone                    = @phone,
              date_of_birth            = @dateOfBirth,
              emergency_contact_name   = @emergencyContactName,
              emergency_contact_phone  = @emergencyContactPhone,
              woodworking_induction    = @woodworkingInduction,
              metalworking_induction   = @metalworkingInduction,
              gym_waiver               = @gymWaiver,
              etag                     = uuid_generate_v4()::text,
              updated_at               = NOW()
          WHERE id = @id::uuid
            AND entity_id = @entityId
            AND deleted_at IS NULL
        '''),
        parameters: {
          'id': id,
          'entityId': entityId,
          'firstName': firstName,
          'lastName': lastName,
          'dateJoined': dateJoined,
          'membershipStatus': membershipStatus,
          'membershipTypeId': membershipTypeId,
          'streetAddress': _encStr(streetAddress),
          'poBox': poBox,
          'email': _encStr(email),
          'phone': _encStr(phone),
          'dateOfBirth': _encDate(dateOfBirth),
          'emergencyContactName': _encStr(emergencyContactName),
          'emergencyContactPhone': _encStr(emergencyContactPhone),
          'woodworkingInduction': woodworkingInduction,
          'metalworkingInduction': metalworkingInduction,
          'gymWaiver': gymWaiver,
        },
      );
      if (result.affectedRows == 0) throw MemberNotFoundException(id);
      return (await _syncAndReload(tx, entityId, [id])).single;
    });
  }

  @override
  Future<List<Member>> findPendingO365Sync({
    required String entityId,
    required int limit,
  }) async {
    final candidates = await _fetchO365SyncCandidates(entityId);
    return candidates.where((m) => m.hasSyncableEmail).take(limit).toList();
  }

  @override
  Future<int> countPendingO365Sync({required String entityId}) async {
    final candidates = await _fetchO365SyncCandidates(entityId);
    return candidates.where((m) => m.hasSyncableEmail).length;
  }

  @override
  Future<int> countUnsyncableForO365Sync({required String entityId}) async {
    final candidates = await _fetchO365SyncCandidates(entityId);
    return candidates.where((m) => !m.hasSyncableEmail).length;
  }

  /// Fetches every active, not-yet-synced member for [entityId], decrypted
  /// and ordered never-attempted/previously-succeeded first (oldest-first
  /// within that group), then previously-failed members last (also
  /// oldest-first within that group) — shared by all three O365-sync-batch
  /// methods above so they agree on exactly one eligibility definition
  /// ([Member.hasSyncableEmail]) and one ordering.
  ///
  /// The failed-last ordering (`o365_sync_failed_at IS NULL DESC` sorts
  /// true/NULL-is-not-failed before false/has-failed) is what stops a
  /// member stuck failing every attempt from permanently blocking every
  /// healthy member behind it — see [IMemberRepository.findPendingO365Sync].
  ///
  /// Email-format eligibility can't be pushed into the SQL `WHERE` clause:
  /// `email` is stored AES-256-GCM-encrypted for any member created or
  /// edited since encryption was introduced, so a plaintext regex or
  /// equality check against the raw column only works for the dwindling
  /// set of legacy unencrypted rows. Decrypting via [_mapRow] and filtering
  /// in Dart is the only correct option — acceptable at this table's scale
  /// (a club roster, not a large multi-tenant table).
  Future<List<Member>> _fetchO365SyncCandidates(String entityId) async {
    final result = await _pool.execute(
      Sql.named('''
        SELECT $_columns
        FROM members
        WHERE entity_id = @entityId
          AND deleted_at IS NULL
          AND (o365_contact_id IS NULL
               OR o365_synced_at IS NULL
               OR updated_at > o365_synced_at)
        ORDER BY o365_sync_failed_at IS NULL DESC, created_at ASC
      '''),
      parameters: {'entityId': entityId},
    );
    return result.map((row) => _mapRow(row.toColumnMap())).toList();
  }

  @override
  Future<void> markO365Synced({
    required String id,
    required String entityId,
    required String o365ContactId,
  }) async {
    // Deliberately does not touch updated_at or etag — see interface doc.
    // Clears o365_sync_failed_at: a member that previously failed and has
    // now succeeded should no longer be deprioritized by the ORDER BY in
    // _fetchO365SyncCandidates.
    await _pool.execute(
      Sql.named('''
        UPDATE members
        SET o365_contact_id    = @o365ContactId,
            o365_synced_at     = NOW(),
            o365_sync_failed_at = NULL
        WHERE id = @id::uuid
          AND entity_id = @entityId
      '''),
      parameters: {
        'id': id,
        'entityId': entityId,
        'o365ContactId': o365ContactId,
      },
    );
  }

  @override
  Future<void> markO365SyncFailed({
    required String id,
    required String entityId,
  }) async {
    // Deliberately does not touch updated_at or etag — see interface doc.
    await _pool.execute(
      Sql.named('''
        UPDATE members
        SET o365_sync_failed_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );
  }

  @override
  Future<void> markO365MailboxCreated({
    required String id,
    required String entityId,
    required String upn,
  }) async {
    await _pool.execute(
      Sql.named('''
        UPDATE members
        SET o365_mailbox_upn        = @upn,
            o365_mailbox_created_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
      '''),
      parameters: {
        'id': id,
        'entityId': entityId,
        'upn': _encStr(upn),
      },
    );
  }

  @override
  Future<void> setO365MailboxUpn({
    required String id,
    required String entityId,
    required String upn,
  }) async {
    await _pool.execute(
      Sql.named('''
        UPDATE members
        SET o365_mailbox_upn = @upn
        WHERE id = @id::uuid
          AND entity_id = @entityId
      '''),
      parameters: {'id': id, 'entityId': entityId, 'upn': _encStr(upn)},
    );
  }

  @override
  Future<void> setShedbooksAppRole({
    required String id,
    required String entityId,
    required String? role,
  }) async {
    await _pool.execute(
      Sql.named('''
        UPDATE members
        SET shedbooks_app_role        = @role,
            shedbooks_app_role_set_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
      '''),
      parameters: {
        'id': id,
        'entityId': entityId,
        'role': role,
      },
    );
  }

  @override
  Future<void> delete(String id, {required String entityId}) async {
    final result = await _pool.execute(
      Sql.named('''
        UPDATE members
        SET deleted_at = NOW(),
            updated_at = NOW()
        WHERE id = @id::uuid
          AND entity_id = @entityId
          AND deleted_at IS NULL
      '''),
      parameters: {'id': id, 'entityId': entityId},
    );
    if (result.affectedRows == 0) throw MemberNotFoundException(id);
  }

  @override
  Future<List<Member>> importMany({
    required String entityId,
    required List<MemberImportData> members,
  }) async {
    return _pool.runTx((TxSession tx) async {
      await MemberContactSync.lock(tx, entityId);
      final List<String> ids = [];
      for (final m in members) {
        final id = _uuid.v4();
        await tx.execute(
          Sql.named('''
            INSERT INTO members (
              id, entity_id, first_name, last_name, date_joined, membership_status,
              street_address, po_box, email, phone, date_of_birth,
              emergency_contact_name, emergency_contact_phone,
              woodworking_induction, metalworking_induction, gym_waiver
            ) VALUES (
              @id::uuid, @entityId, @firstName, @lastName, @dateJoined, @membershipStatus,
              @streetAddress, @poBox, @email, @phone, @dateOfBirth,
              @emergencyContactName, @emergencyContactPhone,
              @woodworkingInduction, @metalworkingInduction, @gymWaiver
            )
          '''),
          parameters: {
            'id': id,
            'entityId': entityId,
            'firstName': m.firstName,
            'lastName': m.lastName,
            'dateJoined': m.dateJoined,
            'membershipStatus': m.membershipStatus,
            'streetAddress': _encStr(m.streetAddress),
            'poBox': m.poBox,
            'email': _encStr(m.email),
            'phone': _encStr(m.phone),
            'dateOfBirth': _encDate(m.dateOfBirth),
            'emergencyContactName': _encStr(m.emergencyContactName),
            'emergencyContactPhone': _encStr(m.emergencyContactPhone),
            'woodworkingInduction': m.woodworkingInduction,
            'metalworkingInduction': m.metalworkingInduction,
            'gymWaiver': m.gymWaiver,
          },
        );
        ids.add(id);
      }
      return _syncAndReload(tx, entityId, ids);
    });
  }

  /// Brings the entity's contacts in step with its members, then returns the
  /// members in [ids], in that order.
  Future<List<Member>> _syncAndReload(
    TxSession tx,
    String entityId,
    List<String> ids,
  ) async {
    await MemberContactSync.run(tx, entityId);
    final Result result = await tx.execute(
      Sql.named('''
        SELECT $_columns
        FROM members
        WHERE id = ANY(string_to_array(@ids, ',')::uuid[])
          AND entity_id = @entityId
      '''),
      parameters: {'ids': ids.join(','), 'entityId': entityId},
    );
    final Map<String, Member> byId = {
      for (final ResultRow row in result) row.toColumnMap()['id'].toString(): _mapRow(row.toColumnMap()),
    };
    return [for (final String id in ids) byId[id]!];
  }

  Member _mapRow(Map<String, dynamic> row) {
    DateTime? _date(dynamic v) {
      if (v == null) return null;
      if (v is DateTime) return v;
      return DateTime.parse(v.toString());
    }

    return Member(
      id: row['id'].toString(),
      entityId: row['entity_id'] as String,
      contactId: row['contact_id']?.toString(),
      firstName: row['first_name'] as String,
      lastName: row['last_name'] as String,
      dateJoined: _date(row['date_joined']),
      membershipStatus: row['membership_status'] as String?,
      membershipTypeId: row['membership_type_id']?.toString(),
      streetAddress: _decStr(row['street_address']),
      poBox: row['po_box'] as String?,
      email: _decStr(row['email']),
      phone: _decStr(row['phone']),
      dateOfBirth: _decDate(row['date_of_birth']),
      emergencyContactName: _decStr(row['emergency_contact_name']),
      emergencyContactPhone: _decStr(row['emergency_contact_phone']),
      woodworkingInduction: _date(row['woodworking_induction']),
      metalworkingInduction: _date(row['metalworking_induction']),
      gymWaiver: _date(row['gym_waiver']),
      etag: row['etag'] as String,
      o365ContactId: row['o365_contact_id'] as String?,
      o365SyncedAt: row['o365_synced_at'] as DateTime?,
      o365SyncFailedAt: row['o365_sync_failed_at'] as DateTime?,
      o365MailboxUpn: _decStr(row['o365_mailbox_upn']),
      o365MailboxCreatedAt: row['o365_mailbox_created_at'] as DateTime?,
      shedbooksAppRole: row['shedbooks_app_role'] as String?,
      shedbooksAppRoleSetAt: row['shedbooks_app_role_set_at'] as DateTime?,
      createdAt: row['created_at'] as DateTime,
      updatedAt: row['updated_at'] as DateTime,
      deletedAt: row['deleted_at'] as DateTime?,
    );
  }

  String? _decStr(dynamic v) =>
      v != null ? _enc.decrypt(v as String) : null;

  /// Decrypts an encrypted ISO-8601 date string (e.g. "enc:<base64>") and
  /// returns a UTC [DateTime], or decodes a legacy plaintext "YYYY-MM-DD" value
  /// written before encryption was introduced.
  DateTime? _decDate(dynamic v) {
    if (v == null) return null;
    final s = _enc.decrypt(v as String);
    final parts = s.split('-');
    return DateTime.utc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  String? _encStr(String? s) => s != null ? _enc.encrypt(s) : null;

  /// Encrypts a [DateTime] as an ISO-8601 date string ("YYYY-MM-DD").
  String? _encDate(DateTime? d) {
    if (d == null) return null;
    final s =
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return _enc.encrypt(s);
  }
}
