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

-- Migration: 071_create_membership_fees
-- Stores the annual membership fee per entity and calendar year, edited on
-- the administrator-only Membership Fees admin page.
--
-- Parameters: none

CREATE TABLE membership_fees (
    -- @param id          UUID primary key, auto-generated
    id          UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
    -- @param entity_id   Owning entity (multi-tenancy scope)
    entity_id   TEXT        NOT NULL,
    -- @param year        Calendar year the fee applies to, e.g. 2027
    year        INTEGER     NOT NULL CHECK (year BETWEEN 2000 AND 2100),
    -- @param fee_cents   Annual membership fee in cents, e.g. 7000 = $70.00
    fee_cents   INTEGER     NOT NULL CHECK (fee_cents >= 0),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Null when active; set to soft-delete the record
    deleted_at  TIMESTAMPTZ NULL
);

-- Only one active fee per entity and year.
CREATE UNIQUE INDEX idx_membership_fees_entity_year_unique
    ON membership_fees (entity_id, year)
    WHERE deleted_at IS NULL;

-- Seed the known fees for every existing entity: $60 in 2025 and 2026,
-- $70 from 2027.
INSERT INTO membership_fees (entity_id, year, fee_cents)
SELECT ed.entity_id, fees.year, fees.fee_cents
FROM entity_details ed
CROSS JOIN (VALUES (2025, 6000), (2026, 6000), (2027, 7000)) AS fees (year, fee_cents);

-- Administrator-only page in the Roles permission matrix (see 062).
INSERT INTO role_page_permission_defaults (page_key, role, can_read, can_write) VALUES
  ('admin-membership-fees', 'viewer',        FALSE, FALSE),
  ('admin-membership-fees', 'contributor',   FALSE, FALSE),
  ('admin-membership-fees', 'administrator', TRUE,  TRUE);
