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
import '../../domain/repositories/i_o365_sync_settings_repository.dart';
import '../../domain/services/i_sharepoint_service.dart';
import '../../domain/services/sharepoint_paths.dart';
import 'sharepoint_settings_resolver.dart';

/// Lists the files already in a SharePoint folder, so the user can confirm
/// the folder (and see which names an upload would replace) before
/// uploading.
class ListSharePointFolderUseCase {
  final IO365SyncSettingsRepository _settings;
  final ISharePointService _sharePoint;

  const ListSharePointFolderUseCase(this._settings, this._sharePoint);

  /// Returns the listing of [folderPath] in [entityId]'s SharePoint site.
  ///
  /// Throws `SharePointValidationException` for an invalid [folderPath],
  /// `SharePointNotConfiguredException` when no site is configured, and
  /// `SharePointServiceException` when the Graph session fails.
  Future<SharePointFolderListing> execute({
    required String entityId,
    required String folderPath,
  }) async {
    final String folder = SharePointPaths.normaliseFolderPath(folderPath);
    final O365SyncSettings settings =
        await resolveSharePointSettings(_settings, entityId);
    return _sharePoint.listFolder(
      settings: settings,
      siteUrl: settings.sharepointSiteUrl!,
      folderPath: folder,
    );
  }
}
