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

import 'dart:typed_data';

import '../entities/o365_sync_settings.dart';

/// One file to upload to SharePoint.
class SharePointUploadFile {
  /// File name within the target folder (already validated).
  final String name;

  /// File content.
  final Uint8List bytes;

  const SharePointUploadFile({required this.name, required this.bytes});
}

/// One file in a SharePoint folder listing.
class SharePointFileInfo {
  /// File name.
  final String name;

  /// Browser link to the file.
  final String webUrl;

  /// Size in bytes.
  final int size;

  /// When it was last changed, if SharePoint said.
  final DateTime? lastModified;

  const SharePointFileInfo({
    required this.name,
    required this.webUrl,
    required this.size,
    this.lastModified,
  });
}

/// What a SharePoint folder currently holds.
class SharePointFolderListing {
  /// Whether the folder exists yet. An upload creates it when it doesn't.
  final bool exists;

  /// Files directly inside the folder (not sub-folders).
  final List<SharePointFileInfo> files;

  /// Browser link to the folder, when it exists.
  final String? webUrl;

  const SharePointFolderListing({
    required this.exists,
    required this.files,
    this.webUrl,
  });

  /// Names of [files].
  List<String> get fileNames => [for (final f in files) f.name];
}

/// One file SharePoint now holds after an upload.
class SharePointUploadedFile {
  /// File name as stored.
  final String name;

  /// Browser link to the file.
  final String webUrl;

  const SharePointUploadedFile({required this.name, required this.webUrl});
}

/// Result of uploading files to one SharePoint folder.
class SharePointUploadResult {
  /// Browser link to the folder the files went into.
  final String folderWebUrl;

  /// The uploaded files, in request order.
  final List<SharePointUploadedFile> files;

  const SharePointUploadResult({required this.folderWebUrl, required this.files});
}

/// Reads and writes files in a SharePoint site's default document library
/// using the entity's certificate-based app-only Microsoft 365 credentials.
abstract interface class ISharePointService {
  /// Lists the files in [folderPath] (relative to the library root) of the
  /// site at [siteUrl].
  ///
  /// Throws `SharePointServiceException` when the Graph session fails.
  Future<SharePointFolderListing> listFolder({
    required O365SyncSettings settings,
    required String siteUrl,
    required String folderPath,
  });

  /// Uploads [files] into [folderPath] (relative to the library root) of
  /// the site at [siteUrl], creating missing folders and replacing any
  /// existing file with the same name.
  ///
  /// Throws `SharePointServiceException` when the Graph session fails.
  Future<SharePointUploadResult> uploadFiles({
    required O365SyncSettings settings,
    required String siteUrl,
    required String folderPath,
    required List<SharePointUploadFile> files,
  });
}
