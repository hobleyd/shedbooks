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

/// Keeps each active member of an entity tied to its own contact.
///
/// Run inside the same transaction as any write that can add or rename a
/// member, or remove a duplicate contact. The statements mirror the backfill
/// in migration 075 and change nothing when everything is already in step,
/// so they are safe to repeat. Members' `updated_at` and `etag` are left
/// alone, otherwise CardDAV and O365 would see a change that isn't theirs.
abstract final class MemberContactSync {
  static const String _memberName = "btrim(m.first_name || ' ' || m.last_name)";

  /// SQL normalising a name the way MembershipPaymentCalculator.normaliseName
  /// does: trimmed, lower case, single spaces.
  static String _key(String expression) =>
      "lower(regexp_replace(btrim($expression), '\\s+', ' ', 'g'))";

  /// Person contacts of the entity that no active member is linked to.
  static final String _freeContacts = '''
    SELECT c.id, ${_key('c.name')} AS key
    FROM contacts c
    WHERE c.entity_id = @entityId
      AND c.deleted_at IS NULL
      AND c.contact_type = 'person'
      AND NOT EXISTS (
        SELECT 1 FROM members linked
        WHERE linked.contact_id = c.id AND linked.deleted_at IS NULL
      )
  ''';

  /// Serialises writers for [entityId] until the transaction ends, so two of
  /// them can't claim or create the same contact. Call before other writes.
  static Future<void> lock(TxSession tx, String entityId) async {
    await tx.execute(
      Sql.named('SELECT pg_advisory_xact_lock(hashtext(@key))'),
      parameters: {'key': 'member-contacts:$entityId'},
    );
  }

  /// Links, creates and renames contacts so that every active member of
  /// [entityId] has one carrying the member's name. A member stays unlinked
  /// only when several free contacts or unlinked members share the name.
  static Future<void> run(TxSession tx, String entityId) async {
    final Map<String, dynamic> parameters = {'entityId': entityId};

    // Link to the one free contact sharing the name.
    await tx.execute(
      Sql.named('''
        WITH unlinked_members AS (
          SELECT id, key, COUNT(*) OVER (PARTITION BY key) AS n
          FROM (
            SELECT m.id, ${_key(_memberName)} AS key
            FROM members m
            WHERE m.entity_id = @entityId
              AND m.deleted_at IS NULL
              AND m.contact_id IS NULL
          ) u
        ),
        free_contacts AS (
          SELECT id, key, COUNT(*) OVER (PARTITION BY key) AS n
          FROM ($_freeContacts) f
        )
        UPDATE members m
        SET contact_id = c.id
        FROM unlinked_members u
        JOIN free_contacts c ON c.key = u.key
        WHERE m.id = u.id
          AND u.n = 1
          AND c.n = 1
      '''),
      parameters: parameters,
    );

    // Create a contact where no free one shares the name.
    await tx.execute(
      Sql.named('''
        WITH missing AS MATERIALIZED (
          SELECT m.id, uuid_generate_v4() AS new_contact_id,
                 LEFT($_memberName, 500) AS name
          FROM members m
          WHERE m.entity_id = @entityId
            AND m.deleted_at IS NULL
            AND m.contact_id IS NULL
            AND ${_key(_memberName)} NOT IN (SELECT f.key FROM ($_freeContacts) f)
        ),
        created AS (
          INSERT INTO contacts (id, entity_id, name, contact_type)
          SELECT new_contact_id, @entityId, name, 'person' FROM missing
        )
        UPDATE members m
        SET contact_id = missing.new_contact_id
        FROM missing
        WHERE m.id = missing.id
      '''),
      parameters: parameters,
    );

    // The member owns the name.
    await tx.execute(
      Sql.named('''
        UPDATE contacts c
        SET name = LEFT($_memberName, 500),
            updated_at = NOW()
        FROM members m
        WHERE m.contact_id = c.id
          AND m.entity_id = @entityId
          AND m.deleted_at IS NULL
          AND c.name <> LEFT($_memberName, 500)
      '''),
      parameters: parameters,
    );
  }
}
