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
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../../application/sharepoint/list_sharepoint_folder_use_case.dart';
import '../../application/sharepoint/upload_to_sharepoint_use_case.dart';
import '../../domain/exceptions/sharepoint_exception.dart';
import '../../domain/services/i_sharepoint_service.dart';
import '../audit_changes.dart';
import '../dto/sharepoint_upload_request.dart';
import '../request_identity.dart';

/// Shelf request handlers for /sharepoint — uploading monthly reports to
/// the entity's SharePoint site. Mounted behind the Monthly Report page
/// permission in the router.
class SharePointHandler {
  final ListSharePointFolderUseCase _list;
  final UploadToSharePointUseCase _upload;

  const SharePointHandler({
    required ListSharePointFolderUseCase list,
    required UploadToSharePointUseCase upload,
  })  : _list = list,
        _upload = upload;

  /// GET /sharepoint/folder?path=... — lists the files already in a folder.
  ///
  /// 200 `{ exists, webUrl, fileNames, files: [{ name, webUrl, size,
  /// lastModified }] }`; 409 when SharePoint isn't
  /// configured; 502 when Graph fails.
  Future<Response> handleListFolder(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final String path = request.url.queryParameters['path'] ?? '';
    return _guard(() async {
      final SharePointFolderListing listing =
          await _list.execute(entityId: entityId, folderPath: path);
      return _json(200, {
        'exists': listing.exists,
        'webUrl': listing.webUrl,
        'fileNames': listing.fileNames,
        'files': [
          for (final SharePointFileInfo f in listing.files)
            {
              'name': f.name,
              'webUrl': f.webUrl,
              'size': f.size,
              'lastModified': f.lastModified?.toUtc().toIso8601String(),
            },
        ],
      });
    });
  }

  /// POST /sharepoint/upload — uploads PDFs into a folder, replacing
  /// same-named files.
  ///
  /// 200 `{ folderWebUrl, files: [{ name, webUrl }] }`; 400 on invalid
  /// input; 409 when SharePoint isn't configured; 502 when Graph fails.
  Future<Response> handleUpload(Request request) async {
    final String? entityId = resolveEntityId(request);
    if (entityId == null) return _orgRequired();

    final SharePointUploadRequest dto;
    try {
      final Object? json = jsonDecode(await request.readAsString());
      if (json is! Map<String, dynamic>) {
        return _error(400, 'Request body must be a JSON object');
      }
      dto = SharePointUploadRequest.fromJson(json);
    } on FormatException catch (e) {
      return _error(400, e.message);
    }

    return _guard(() async {
      final SharePointUploadResult result = await _upload.execute(
        entityId: entityId,
        folderPath: dto.folder,
        files: dto.files,
      );
      _auditChanges(request)?.set({
        'folder': dto.folder,
        'files': [
          for (final SharePointUploadFile f in dto.files)
            {'name': f.name, 'bytes': f.bytes.length},
        ],
      });
      return _json(200, {
        'folderWebUrl': result.folderWebUrl,
        'files': [
          for (final SharePointUploadedFile f in result.files)
            {'name': f.name, 'webUrl': f.webUrl},
        ],
      });
    });
  }

  static Future<Response> _guard(Future<Response> Function() body) async {
    try {
      return await body();
    } on SharePointValidationException catch (e) {
      return _error(400, e.message);
    } on SharePointNotConfiguredException catch (e) {
      return _error(409, e.message);
    } on SharePointServiceException catch (e) {
      return _error(502, e.message);
    }
  }

  static AuditChanges? _auditChanges(Request r) =>
      r.context['audit.changes'] as AuditChanges?;

  static Response _orgRequired() =>
      _error(401, 'Organization authentication required');

  static Response _error(int status, String message) =>
      _json(status, {'error': message});

  static Response _json(int status, Map<String, dynamic> body) => Response(
        status,
        body: jsonEncode(body),
        headers: const {HttpHeaders.contentTypeHeader: 'application/json'},
      );
}
