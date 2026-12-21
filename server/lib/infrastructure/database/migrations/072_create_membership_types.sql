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

-- Migration: 072_create_membership_types
-- The membership types an entity offers (Ordinary, Active Life, ...), edited
-- on the administrator-only Membership Types admin page, and each member's
-- selected type.
--
-- Parameters: none

CREATE TABLE membership_types (
    -- @param id          UUID primary key, auto-generated
    id          UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
    -- @param entity_id   Owning entity (multi-tenancy scope)
    entity_id   TEXT        NOT NULL,
    -- @param name        Display name, e.g. 'Ordinary'
    name        TEXT        NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 100),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Null when active; set to soft-delete the record
    deleted_at  TIMESTAMPTZ NULL,
    -- Target of members' composite FK, so a member can only reference a
    -- type belonging to its own entity.
    UNIQUE (id, entity_id)
);

-- Names are unique (ignoring case) among an entity's active types.
CREATE UNIQUE INDEX idx_membership_types_entity_name_unique
    ON membership_types (entity_id, lower(name))
    WHERE deleted_at IS NULL;

-- Each member's type; null until one is chosen.
ALTER TABLE members ADD COLUMN membership_type_id UUID NULL;
ALTER TABLE members
    ADD CONSTRAINT fk_members_membership_type
    FOREIGN KEY (membership_type_id, entity_id)
    REFERENCES membership_types (id, entity_id);

CREATE INDEX idx_members_membership_type_id
    ON members (membership_type_id)
    WHERE membership_type_id IS NOT NULL;

-- Seed the starting types for every existing entity.
INSERT INTO membership_types (entity_id, name)
SELECT ed.entity_id, t.name
FROM entity_details ed
CROSS JOIN (VALUES ('Ordinary'), ('Active Life'), ('Non-active Life'),
                   ('Honorary'), ('Associate')) AS t (name);

-- Administrator-only page in the Roles permission matrix (see 062).
INSERT INTO role_page_permission_defaults (page_key, role, can_read, can_write) VALUES
  ('admin-membership-types', 'viewer',        FALSE, FALSE),
  ('admin-membership-types', 'contributor',   FALSE, FALSE),
  ('admin-membership-types', 'administrator', TRUE,  TRUE);
