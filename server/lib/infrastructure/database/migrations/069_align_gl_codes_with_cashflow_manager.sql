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

-- Migration: 069_align_gl_codes_with_cashflow_manager
-- One-off renumbering of the Woodgate Mens Shed chart of accounts so its
-- labels line up with the Cashflow Manager (CFM) GL codes, ahead of
-- importing the 2025 CFM transactions. Decisions recorded 2026-11-28 from
-- the gl_code_alignment_draft review:
--   - parent = its family's anchor CFM code, children = anchor-NN
--   - standalone accounts take their own CFM code
--   - 2-7010/7015/7020/7030 are linked under Workshop (6-0140)
--   - four new accounts (6-0150, 6-0395, 6-0110-50, 4-5020-50)
-- Only labels and those parent links change. Every account keeps its id,
-- so transactions, budgets, invoices and reports follow it unchanged.
--
-- Target entity: identified by its chart rather than by name - the entity
-- with an active 2-7015 CNC Machine account. Databases without that chart
-- (dev, test, other entities) match nothing and are left untouched.
--
-- No new label equals any old label, so the relabel is order-independent.
-- No string literal below may contain a semicolon or two dashes - the
-- migrator strips comments and splits statements on semicolons.

CREATE TEMP TABLE gl069_target ON COMMIT DROP AS
SELECT DISTINCT entity_id
FROM general_ledger
WHERE label = '2-7015'
  AND description = 'CNC Machine'
  AND deleted_at IS NULL;

CREATE TEMP TABLE gl069_relabel (
    old_label TEXT PRIMARY KEY,
    new_label TEXT NOT NULL
) ON COMMIT DROP;

INSERT INTO gl069_relabel (old_label, new_label) VALUES
    ('2-1000',    '6-0055'),
    ('2-1010',    '6-0050'),
    ('2-1020',    '6-0020'),
    ('2-1025',    '6-0020-25'),
    ('2-1030',    '6-0040'),
    ('2-1040',    '6-0070'),
    ('2-1050',    '6-0170'),
    ('2-1060',    '6-0510'),
    ('2-1070',    '6-0520'),
    ('2-2000',    '6-0110'),
    ('2-2000-10', '6-0110-10'),
    ('2-2000-20', '6-0110-20'),
    ('2-2000-30', '6-0110-30'),
    ('2-2000-40', '6-0110-40'),
    ('2-3000',    '6-0340'),
    ('2-3000-10', '6-0340-10'),
    ('2-3000-20', '6-0340-20'),
    ('2-3000-30', '6-0340-30'),
    ('2-3000-40', '6-0340-40'),
    ('2-3000-50', '6-0340-50'),
    ('2-3000-60', '6-0340-60'),
    ('2-3000-65', '6-0340-65'),
    ('2-3000-70', '6-0340-70'),
    ('2-4000',    '6-0400'),
    ('2-4000-10', '6-0400-10'),
    ('2-4000-20', '6-0400-20'),
    ('2-4000-30', '6-0400-30'),
    ('2-4000-40', '6-0400-40'),
    ('2-4000-50', '6-0400-50'),
    ('2-5000',    '6-0501'),
    ('2-5000-10', '6-0501-10'),
    ('2-5000-20', '6-0501-20'),
    ('2-5000-30', '6-0501-30'),
    ('2-6000',    '6-0300'),
    ('2-6000-10', '6-0300-10'),
    ('2-6000-20', '6-0300-20'),
    ('2-7000',    '6-0140'),
    ('2-7010',    '6-0140-10'),
    ('2-7015',    '6-0140-15'),
    ('2-7020',    '6-0140-20'),
    ('2-7030',    '6-0140-30'),
    ('4-1000',    '4-1010'),
    ('4-2000',    '4-2010'),
    ('4-2000-10', '4-2010-10'),
    ('4-2000-20', '4-2010-20'),
    ('4-2000-25', '4-2010-25'),
    ('4-2000-30', '4-2010-30'),
    ('4-2000-40', '4-2010-40'),
    ('4-2000-50', '4-2010-50'),
    ('4-2000-60', '4-2010-60'),
    ('4-2000-70', '4-2010-70'),
    ('4-2000-75', '4-2010-75'),
    ('4-2000-80', '4-2010-80'),
    ('4-2000-85', '4-2010-85'),
    ('4-2000-90', '4-2010-90'),
    ('4-3000',    '4-4070'),
    ('4-4000',    '4-5040'),
    ('4-5000',    '4-2070'),
    ('4-5000-10', '4-2070-10'),
    ('4-5000-20', '4-2070-20'),
    ('4-5000-30', '4-2070-30'),
    ('4-9000',    '4-5020'),
    ('4-9000-10', '4-5020-10'),
    ('4-9000-20', '4-5020-20'),
    ('4-9000-30', '4-5020-30'),
    ('4-9000-40', '4-5020-40');

UPDATE general_ledger g
SET label = r.new_label,
    updated_at = NOW()
FROM gl069_relabel r
WHERE g.label = r.old_label
  AND g.deleted_at IS NULL
  AND g.entity_id IN (SELECT entity_id FROM gl069_target);

-- Workshop accounts were never linked to their parent.
UPDATE general_ledger c
SET parent_id = p.id,
    updated_at = NOW()
FROM general_ledger p
WHERE p.entity_id = c.entity_id
  AND p.label = '6-0140'
  AND p.deleted_at IS NULL
  AND c.label IN ('6-0140-10', '6-0140-15', '6-0140-20', '6-0140-30')
  AND c.deleted_at IS NULL
  AND c.entity_id IN (SELECT entity_id FROM gl069_target);

-- New accounts for CFM codes that had no Shedbooks account.
-- @param parent_label  label of the new account's parent, NULL for none
INSERT INTO general_ledger
    (entity_id, label, description, gst_applicable, direction, parent_id)
SELECT t.entity_id, n.label, n.description, n.gst_applicable,
       n.direction::gl_direction,
       (SELECT p.id FROM general_ledger p
         WHERE p.entity_id = t.entity_id
           AND p.label = n.parent_label
           AND p.deleted_at IS NULL)
FROM gl069_target t
CROSS JOIN (VALUES
    ('6-0150',    'Project Sales Expenses', TRUE,  'money_out', NULL),
    ('6-0395',    'Health and Safety',      TRUE,  'money_out', NULL),
    ('6-0110-50', 'Purchases for resale',   TRUE,  'money_out', '6-0110'),
    ('4-5020-50', 'Miscellaneous income',   FALSE, 'money_in',  '4-5020')
) AS n(label, description, gst_applicable, direction, parent_label)
WHERE NOT EXISTS (
    SELECT 1 FROM general_ledger x
    WHERE x.entity_id = t.entity_id
      AND x.label = n.label
      AND x.deleted_at IS NULL
);
