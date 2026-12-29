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

-- Migration: 074_repoint_invoices_of_merged_contacts
-- Merging contacts used to move their transactions but not their invoices,
-- leaving those invoices on a deleted contact. Moves each one to the contact
-- it was merged into, found from the MERGE audit entry written when the
-- contact was deleted. An invoice is left alone when the surviving contact
-- can't be identified for certain.
--
-- Parameters: none

UPDATE invoices i
SET contact_id = kept.id,
    updated_at = NOW()
FROM contacts merged
JOIN audit_log a
  ON a.entity_id = merged.entity_id
 AND a.action = 'MERGE'
 AND a.changes -> 'merged' @> to_jsonb(merged.name::text)
 AND a.created_at BETWEEN merged.deleted_at - INTERVAL '1 minute'
                      AND merged.deleted_at + INTERVAL '1 minute'
JOIN contacts kept
  ON kept.entity_id = merged.entity_id
 AND kept.name = a.changes ->> 'kept'
 AND kept.deleted_at IS NULL
WHERE merged.id = i.contact_id
  AND merged.entity_id = i.entity_id
  AND merged.deleted_at IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM contacts other
    WHERE other.entity_id = kept.entity_id
      AND other.name = kept.name
      AND other.deleted_at IS NULL
      AND other.id <> kept.id
  );
