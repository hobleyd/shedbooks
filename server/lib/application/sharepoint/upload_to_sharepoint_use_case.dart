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
import '../../domain/services/i_sharepoint_service.dart';
import '../../domain/services/sharepoint_paths.dart';
import 'sharepoint_settings_resolver.dart';

/// Uploads PDF files (the monthly report and its bank statements) into one
/// folder of the entity's SharePoint site.
class UploadToSharePointUseCase {
  final IO365SyncSettingsRepository _settings;
  final ISharePointService _sharePoint;

  /// Most files accepted in one upload.
  static const int maxFiles = 20;

  /// Largest combined size accepted in one upload (75 MB).
  static const int maxTotalBytes = 75 * 1024 * 1024;

  const UploadToSharePointUseCase(this._settings, this._sharePoint);

  /// Uploads [files] into [folderPath], replacing same-named files.
  ///
  /// Throws `SharePointValidationException` when the folder or a file name
  /// is invalid, there are no files or too many, two files share a name
  /// (case-insensitively, as SharePoint compares them), a file is not a
  /// PDF, or the upload is too large; `SharePointNotConfiguredException`
  /// when no site is configured; `SharePointServiceException` when the
  /// Graph session fails.
  Future<SharePointUploadResult> execute({
    required String entityId,
    required String folderPath,
    required List<SharePointUploadFile> files,
  }) async {
    final String folder = SharePointPaths.normaliseFolderPath(folderPath);
    if (files.isEmpty) {
      throw const SharePointValidationException('Choose at least one file to upload');
    }
    if (files.length > maxFiles) {
      throw const SharePointValidationException(
          'At most $maxFiles files can be uploaded at once');
    }

    final Set<String> seen = {};
    int totalBytes = 0;
    final List<SharePointUploadFile> normalised = [];
    for (final SharePointUploadFile file in files) {
      final String name = SharePointPaths.normalisePdfFileName(file.name);
      if (!seen.add(name.toLowerCase())) {
        throw SharePointValidationException('Two files are both named "$name"');
      }
      if (!_isPdf(file.bytes)) {
        throw SharePointValidationException('"$name" is not a PDF file');
      }
      totalBytes += file.bytes.length;
      normalised.add(SharePointUploadFile(name: name, bytes: file.bytes));
    }
    if (totalBytes > maxTotalBytes) {
      throw const SharePointValidationException(
          'Files are too large to upload together (75 MB limit)');
    }

    final O365SyncSettings settings =
        await resolveSharePointSettings(_settings, entityId);
    return _sharePoint.uploadFiles(
      settings: settings,
      siteUrl: settings.sharepointSiteUrl!,
      folderPath: folder,
      files: normalised,
    );
  }

  /// PDFs start with `%PDF-`.
  static bool _isPdf(List<int> bytes) =>
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;
}
