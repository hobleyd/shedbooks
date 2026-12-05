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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/entities/o365_sync_settings.dart';
import '../../domain/exceptions/sharepoint_exception.dart';
import '../../domain/services/i_sharepoint_service.dart';
import 'process_runner.dart';

/// Lists and uploads SharePoint files via `sharepoint_files.ps1`, under the
/// same certificate-based app-only Microsoft Graph auth as
/// [GraphAppRoleAssignmentService][1].
///
/// [1]: graph_app_role_assignment_service.dart
class GraphSharePointService implements ISharePointService {
  final ProcessRunner _runProcess;
  final String _scriptPath;
  final Duration _listTimeout;
  final Duration _uploadTimeout;

  GraphSharePointService({
    ProcessRunner? runProcess,
    String? scriptPath,
    Duration listTimeout = const Duration(seconds: 60),
    // Graph connect plus several MB per file, chunked — kept inside nginx's
    // 180s proxy_read_timeout for /api/.
    Duration uploadTimeout = const Duration(seconds: 170),
  })  : _runProcess = runProcess ?? Process.run,
        _scriptPath = scriptPath ??
            Platform.environment['SHAREPOINT_FILES_SCRIPT_PATH'] ??
            'scripts/sharepoint_files.ps1',
        _listTimeout = listTimeout,
        _uploadTimeout = uploadTimeout;

  /// Lists the files in [folderPath] of the site at [siteUrl].
  @override
  Future<SharePointFolderListing> listFolder({
    required O365SyncSettings settings,
    required String siteUrl,
    required String folderPath,
  }) async {
    final Map<String, dynamic> result = await _run(
      settings: settings,
      siteUrl: siteUrl,
      folderPath: folderPath,
      action: 'list',
      files: const [],
      timeout: _listTimeout,
    );
    return SharePointFolderListing(
      exists: result['exists'] as bool? ?? false,
      webUrl: result['webUrl'] as String?,
      files: _list(result['files'])
          .cast<Map<String, dynamic>>()
          .map((f) => SharePointFileInfo(
                name: f['name'] as String? ?? '',
                webUrl: f['webUrl'] as String? ?? '',
                size: (f['size'] as num?)?.toInt() ?? 0,
                lastModified: DateTime.tryParse(f['lastModified'] as String? ?? ''),
              ))
          .toList(),
    );
  }

  /// Uploads [files] into [folderPath] of the site at [siteUrl].
  @override
  Future<SharePointUploadResult> uploadFiles({
    required O365SyncSettings settings,
    required String siteUrl,
    required String folderPath,
    required List<SharePointUploadFile> files,
  }) async {
    final Map<String, dynamic> result = await _run(
      settings: settings,
      siteUrl: siteUrl,
      folderPath: folderPath,
      action: 'upload',
      files: files,
      timeout: _uploadTimeout,
    );
    return SharePointUploadResult(
      folderWebUrl: result['folderWebUrl'] as String? ?? '',
      files: _list(result['files'])
          .cast<Map<String, dynamic>>()
          .map((f) => SharePointUploadedFile(
                name: f['name'] as String? ?? '',
                webUrl: f['webUrl'] as String? ?? '',
              ))
          .toList(),
    );
  }

  Future<Map<String, dynamic>> _run({
    required O365SyncSettings settings,
    required String siteUrl,
    required String folderPath,
    required String action,
    required List<SharePointUploadFile> files,
    required Duration timeout,
  }) async {
    final Directory tempDir = await Directory.systemTemp.createTemp('sharepoint-');
    try {
      final String certPath = '${tempDir.path}/cert.pfx';
      final String configPath = '${tempDir.path}/config.json';
      final String outputPath = '${tempDir.path}/results.json';

      await File(certPath).writeAsBytes(base64Decode(settings.certificatePfxBase64));
      await _restrictPermissions(certPath);

      final List<Map<String, String>> fileEntries = [];
      for (int i = 0; i < files.length; i++) {
        // Local names are indexes, never the caller's file name.
        final String localPath = '${tempDir.path}/upload-$i.bin';
        await File(localPath).writeAsBytes(files[i].bytes);
        fileEntries.add({'name': files[i].name, 'path': localPath});
      }

      final Map<String, dynamic> config = {
        'tenantId': settings.tenantId,
        'appId': settings.clientId,
        'certificatePath': certPath,
        'certificatePassword': settings.certificatePassword,
        'siteUrl': siteUrl,
        'folderPath': folderPath,
        'action': action,
        'files': fileEntries,
      };
      await File(configPath).writeAsString(jsonEncode(config));
      await _restrictPermissions(configPath);

      final ProcessResult result;
      try {
        result = await _runProcess('pwsh', [
          '-NoProfile',
          '-NonInteractive',
          '-File', _scriptPath,
          '-ConfigPath', configPath,
          '-OutputPath', outputPath,
        ]).timeout(timeout);
      } on TimeoutException {
        throw SharePointServiceException('SharePoint $action timed out after $timeout');
      } on ProcessException catch (e) {
        throw SharePointServiceException(
            'Failed to launch Graph PowerShell session (PowerShell not available?): ${e.message}');
      }

      if (result.exitCode != 0) {
        throw SharePointServiceException(
            'SharePoint $action failed: ${_snippet(result.stderr.toString().trim())}');
      }

      final File outputFile = File(outputPath);
      if (!await outputFile.exists()) {
        throw SharePointServiceException('SharePoint $action produced no results file');
      }
      return jsonDecode(await outputFile.readAsString()) as Map<String, dynamic>;
    } finally {
      await tempDir.delete(recursive: true).catchError((_) => tempDir);
    }
  }

  /// PowerShell's ConvertTo-Json unwraps a one-element array into a bare
  /// value, and an empty one may come back as null.
  static List<dynamic> _list(Object? value) => switch (value) {
        null => const [],
        List<dynamic> l => l,
        _ => [value],
      };

  Future<void> _restrictPermissions(String path) async {
    final ProcessResult result = await _runProcess('chmod', ['600', path]);
    if (result.exitCode != 0) {
      throw const SharePointServiceException(
          'Failed to restrict permissions on a temporary session file');
    }
  }

  String _snippet(String s) => s.length > 1000 ? '${s.substring(0, 1000)}...' : s;
}
