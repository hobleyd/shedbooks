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

-- Migration: 076_add_gst_confirmed_to_transactions
-- Lets somebody confirm that a purchase with no GST is right, so the BAS
-- Report stops listing it.
--
-- Parameters: none

-- @param transactions.gst_confirmed  TRUE once a Money-Out row with no GST has
--                                    been checked and found correct. Cleared
--                                    when its contact, account, amount, GST or
--                                    direction changes.
ALTER TABLE transactions ADD COLUMN gst_confirmed BOOLEAN NOT NULL DEFAULT FALSE;
