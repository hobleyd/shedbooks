-- Copyright (C) 2026 David Hobley
--
-- This file is part of Shedbooks.
--
-- Shedbooks is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- Shedbooks is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with Shedbooks. If not, see <https://www.gnu.org/licenses/>.

-- Migration: 075_link_members_to_contacts
-- Every member is also a contact: members.contact_id points at the member's
-- own row in contacts, so members can be used on transactions and invoices.
-- The member owns the name and the contact follows it (see
-- member_contact_sync.dart, which holds the per-entity version of the three
-- backfill statements below).
--
-- Parameters: none

-- Target of the composite FK, so a member can only link to a contact
-- belonging to its own entity.
ALTER TABLE contacts ADD CONSTRAINT uq_contacts_id_entity UNIQUE (id, entity_id);

-- @param members.contact_id  The member's contact. Null only while the match
--                            is ambiguous (several contacts or members share
--                            the name) and nobody has resolved it.
ALTER TABLE members ADD COLUMN contact_id UUID NULL;
ALTER TABLE members
    ADD CONSTRAINT fk_members_contact
    FOREIGN KEY (contact_id, entity_id)
    REFERENCES contacts (id, entity_id);

-- A contact belongs to at most one active member.
CREATE UNIQUE INDEX idx_members_contact_id_unique
    ON members (contact_id)
    WHERE deleted_at IS NULL AND contact_id IS NOT NULL;

-- 1. Link members to the one person contact sharing their name (ignoring
--    case and repeated spaces), when no other member or contact shares it.
WITH unlinked_members AS (
    SELECT id, entity_id, key, COUNT(*) OVER (PARTITION BY entity_id, key) AS n
    FROM (
        SELECT id, entity_id,
               lower(regexp_replace(btrim(first_name || ' ' || last_name), '\s+', ' ', 'g')) AS key
        FROM members
        WHERE deleted_at IS NULL
    ) m
),
free_contacts AS (
    SELECT id, entity_id, key, COUNT(*) OVER (PARTITION BY entity_id, key) AS n
    FROM (
        SELECT id, entity_id,
               lower(regexp_replace(btrim(name), '\s+', ' ', 'g')) AS key
        FROM contacts
        WHERE deleted_at IS NULL
          AND contact_type = 'person'
    ) c
)
UPDATE members m
SET contact_id = c.id
FROM unlinked_members u
JOIN free_contacts c ON c.entity_id = u.entity_id AND c.key = u.key
WHERE m.id = u.id
  AND u.n = 1
  AND c.n = 1;

-- 2. Create a contact for each member whose name matches no contact.
WITH missing AS MATERIALIZED (
    SELECT m.id, m.entity_id, uuid_generate_v4() AS new_contact_id,
           LEFT(btrim(m.first_name || ' ' || m.last_name), 500) AS name
    FROM members m
    WHERE m.deleted_at IS NULL
      AND m.contact_id IS NULL
      AND NOT EXISTS (
        SELECT 1 FROM contacts c
        WHERE c.entity_id = m.entity_id
          AND c.deleted_at IS NULL
          AND c.contact_type = 'person'
          AND lower(regexp_replace(btrim(c.name), '\s+', ' ', 'g'))
            = lower(regexp_replace(btrim(m.first_name || ' ' || m.last_name), '\s+', ' ', 'g'))
      )
),
created AS (
    INSERT INTO contacts (id, entity_id, name, contact_type)
    SELECT new_contact_id, entity_id, name, 'person' FROM missing
)
UPDATE members m
SET contact_id = missing.new_contact_id
FROM missing
WHERE m.id = missing.id;

-- 3. Give linked contacts the member's exact spelling.
UPDATE contacts c
SET name = LEFT(btrim(m.first_name || ' ' || m.last_name), 500),
    updated_at = NOW()
FROM members m
WHERE m.contact_id = c.id
  AND m.deleted_at IS NULL
  AND c.name <> LEFT(btrim(m.first_name || ' ' || m.last_name), 500);
