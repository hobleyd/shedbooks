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

import '../../domain/entities/o365_sync_settings.dart';
import '../../domain/exceptions/sharepoint_exception.dart';
import '../../domain/repositories/i_o365_sync_settings_repository.dart';

/// Loads the entity's O365 settings, requiring a SharePoint site URL.
///
/// Throws [SharePointNotConfiguredException] when there are no settings or
/// no site URL.
Future<O365SyncSettings> resolveSharePointSettings(
    IO365SyncSettingsRepository repository, String entityId) async {
  final O365SyncSettings? settings = await repository.find(entityId);
  final String? siteUrl = settings?.sharepointSiteUrl;
  if (settings == null || siteUrl == null || siteUrl.isEmpty) {
    throw const SharePointNotConfiguredException();
  }
  return settings;
}
