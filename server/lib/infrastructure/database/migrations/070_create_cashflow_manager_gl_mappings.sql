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

-- Migration: 070_create_cashflow_manager_gl_mappings
-- Remembers which GL account each CashFlow Manager (CFM) account code
-- imports into, per entity, so the CFM transaction importer applies the
-- same mapping every time instead of re-guessing from account names.
--
-- @param entity_id          owning entity (all queries scope by it)
-- @param external_code      CFM account code as it appears in the export,
--                           typos included (e.g. 6=0060), or code|name
--                           when one code is used under several CFM account
--                           names (6-0170 is both Building repair and
--                           Cleaning) - the importer tries code|name first
-- @param general_ledger_id  account the code imports into
--
-- Seeded for the Woodgate Mens Shed chart (renumbered by migration 069),
-- identified by its chart: the entity with an active 6-0140-15 CNC Machine
-- account. Decisions recorded 2026-11-28 (see gl_code_alignment review).
-- No string literal below may contain a semicolon or two dashes.

CREATE TABLE cashflow_manager_gl_mappings (
    id                UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_id         TEXT        NOT NULL,
    external_code     TEXT        NOT NULL,
    general_ledger_id UUID        NOT NULL REFERENCES general_ledger(id),
    created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (entity_id, external_code)
);

CREATE INDEX idx_cashflow_manager_gl_mappings_entity
    ON cashflow_manager_gl_mappings (entity_id);

INSERT INTO cashflow_manager_gl_mappings (entity_id, external_code, general_ledger_id)
SELECT g.entity_id, m.code, g.id
FROM (VALUES
    ('4-1010', '4-1010'),
    ('4-2010', '4-2010-10'),
    ('4-2020', '4-2010-20'),
    ('4-2030', '4-2010-30'),
    ('4-2040', '4-2010-75'),
    ('4-2050', '4-2010-60'),
    ('4-2060', '4-2010-70'),
    ('4-3010', '4-2010-80'),
    ('4-4010', '4-2010-40'),
    ('4-4030', '4-5020-40'),
    ('4-4070', '4-4070'),
    ('4-4080', '4-2010-90'),
    ('4-4090', '4-5020-50'),
    ('4-5020', '4-5020-10'),
    ('199',    '4-5020-10'),
    ('4-5035', '4-2010-75'),
    ('4-5040', '4-5040'),
    ('4-5060', '4-5020-20'),
    ('6-0040', '6-0040'),
    ('6-0050', '6-0050'),
    ('6-0060', '6-0300-20'),
    ('6=0060', '6-0300-20'),
    ('6-0070', '6-0070'),
    ('6-0110', '6-0110-20'),
    ('6-0120', '6-0110-30'),
    ('6-0130', '6-0140-20'),
    ('6-0140', '6-0140-10'),
    ('6-0150', '6-0150'),
    ('6-0160', '6-0110-50'),
    ('6-0170', '6-0170'),
    ('6-0170|Building repair and maintenance expenses', '6-0170'),
    ('6-0170|Cleaning Expenses - General', '6-0110-10'),
    ('6=0060|Internal cash transfers - OUT', '6-0300-20'),
    ('6=0060|Internal cash transfers = OUT', '6-0300-20'),
    ('6-0180', '6-0400-30'),
    ('6-0220', '6-0400-50'),
    ('6-0300', '6-0300-10'),
    ('6-0340', '6-0340-10'),
    ('6-0350', '6-0340-30'),
    ('6-0360', '6-0340-20'),
    ('6-0370', '6-0340-40'),
    ('6-0395', '6-0395'),
    ('6-0400', '6-0400-10'),
    ('6-0501', '6-0501-10'),
    ('6-0502', '6-0501-20'),
    ('6-0520', '6-0520'),
    ('6-0550', '6-0400-40'),
    ('6-0620', '6-0400-50')
) AS m(code, label)
JOIN general_ledger g
  ON g.label = m.label
 AND g.deleted_at IS NULL
WHERE g.entity_id IN (
    SELECT entity_id FROM general_ledger
    WHERE label = '6-0140-15'
      AND description = 'CNC Machine'
      AND deleted_at IS NULL
);
