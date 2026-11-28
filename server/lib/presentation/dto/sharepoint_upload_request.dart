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

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/services/i_sharepoint_service.dart';

/// Request DTO for `POST /sharepoint/upload`:
/// `{ "folder": "...", "files": [{ "name": "...", "contentBase64": "..." }] }`.
class SharePointUploadRequest {
  final String folder;
  final List<SharePointUploadFile> files;

  const SharePointUploadRequest({required this.folder, required this.files});

  /// Parses [json]. Throws [FormatException] when a field is missing, has
  /// the wrong type, or a file's content isn't valid base64.
  factory SharePointUploadRequest.fromJson(Map<String, dynamic> json) {
    final Object? folder = json['folder'];
    final Object? files = json['files'];
    if (folder is! String) {
      throw const FormatException('folder must be a string');
    }
    if (files is! List) {
      throw const FormatException('files must be an array');
    }
    final List<SharePointUploadFile> parsed = [];
    for (final Object? f in files) {
      if (f is! Map<String, dynamic>) {
        throw const FormatException('each file must be an object');
      }
      final Object? name = f['name'];
      final Object? content = f['contentBase64'];
      if (name is! String) {
        throw const FormatException('file name must be a string');
      }
      if (content is! String) {
        throw const FormatException('file contentBase64 must be a string');
      }
      final Uint8List bytes;
      try {
        bytes = base64Decode(content);
      } on FormatException {
        throw FormatException('file "$name" content is not valid base64');
      }
      parsed.add(SharePointUploadFile(name: name, bytes: bytes));
    }
    return SharePointUploadRequest(folder: folder, files: parsed);
  }
}
