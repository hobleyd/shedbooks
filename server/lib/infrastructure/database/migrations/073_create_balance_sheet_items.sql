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

-- Migration: 073_create_balance_sheet_items
-- Figures typed in for the Balance Sheet report that Shedbooks doesn't hold
-- itself: the confirmed GST position, unpaid bills, loans, prepayments and
-- so on. Each belongs to one balance date.
--
-- Parameters: none

CREATE TABLE balance_sheet_items (
    -- @param id            UUID primary key, auto-generated
    id            UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
    -- @param entity_id     Owning entity (multi-tenancy scope)
    entity_id     TEXT        NOT NULL,
    -- @param balance_date  Balance sheet date the figure applies to
    balance_date  DATE        NOT NULL,
    -- @param category      Where the figure goes on the balance sheet
    category      TEXT        NOT NULL CHECK (category IN (
        'gstRefundable', 'gstPayable', 'equipment', 'unpaidBills',
        'otherCurrentAsset', 'otherNonCurrentAsset',
        'otherCurrentLiability', 'nonCurrentLiability')),
    -- @param description   Line description shown on the report
    description   TEXT        NOT NULL,
    -- @param amount_cents  Amount in cents, never negative
    amount_cents  BIGINT      NOT NULL CHECK (amount_cents >= 0),
    -- @param line_no       Order the figures were entered in
    line_no       INTEGER     NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Null when active; set to soft-delete the record
    deleted_at    TIMESTAMPTZ NULL
);

CREATE INDEX idx_balance_sheet_items_entity_date
    ON balance_sheet_items (entity_id, balance_date)
    WHERE deleted_at IS NULL;

-- Everyone can read the report (like BAS and P&L), and only administrators
-- can change the typed-in figures (see 062).
INSERT INTO role_page_permission_defaults (page_key, role, can_read, can_write) VALUES
  ('reports-balance-sheet', 'viewer',        TRUE, FALSE),
  ('reports-balance-sheet', 'contributor',   TRUE, FALSE),
  ('reports-balance-sheet', 'administrator', TRUE, TRUE);
