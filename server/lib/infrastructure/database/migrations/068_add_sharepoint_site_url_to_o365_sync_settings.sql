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

-- Migration: 068_add_sharepoint_site_url_to_o365_sync_settings
-- The SharePoint site (e.g. https://club.sharepoint.com/sites/Club) that
-- monthly reports are uploaded to. Uploads authenticate with the same
-- certificate-based app-only credentials as the rest of o365_sync_settings,
-- so the site lives alongside them. NULL means SharePoint upload is off.

ALTER TABLE o365_sync_settings
ADD COLUMN sharepoint_site_url TEXT NULL;
