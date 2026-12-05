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

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../utils/sharepoint_paths.dart';

/// A PDF offered for upload in [SharePointUploadDialog].
class SharePointUploadCandidate {
  /// Name the file is given unless the user renames it.
  final String defaultName;

  /// Short label shown under the name, e.g. "Generated report".
  final String description;

  /// File content.
  final Uint8List bytes;

  const SharePointUploadCandidate({
    required this.defaultName,
    required this.description,
    required this.bytes,
  });
}

/// What [SharePointUploadDialog] uploaded.
class SharePointUploadOutcome {
  /// The folder (as sent) the files went into.
  final String folder;

  /// Browser link to that folder.
  final String folderWebUrl;

  /// The files uploaded, in upload order: name as stored and the
  /// candidate's description (e.g. "Generated report").
  final List<({String name, String description})> files;

  const SharePointUploadOutcome({
    required this.folder,
    required this.folderWebUrl,
    required this.files,
  });

  /// Number of files uploaded.
  int get fileCount => files.length;
}

/// Asks the user to confirm the SharePoint folder and file names before
/// uploading [files].
///
/// The folder is checked against SharePoint (exists / will be created, and
/// which names would replace an existing file) and must be re-checked after
/// it is edited before Upload is enabled. Each file can be renamed or left
/// out. Pops with a [SharePointUploadOutcome] after a successful upload, or
/// null when skipped.
class SharePointUploadDialog extends StatefulWidget {
  /// Folder suggested to the user.
  final String initialFolder;

  /// Files offered for upload, in upload order.
  final List<SharePointUploadCandidate> files;

  const SharePointUploadDialog({
    super.key,
    required this.initialFolder,
    required this.files,
  });

  /// Shows the dialog; resolves to the outcome, or null when skipped.
  static Future<SharePointUploadOutcome?> show(
    BuildContext context, {
    required String initialFolder,
    required List<SharePointUploadCandidate> files,
  }) =>
      showDialog<SharePointUploadOutcome>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SharePointUploadDialog(
          initialFolder: initialFolder,
          files: files,
        ),
      );

  @override
  State<SharePointUploadDialog> createState() => _SharePointUploadDialogState();
}

class _FileRow {
  final SharePointUploadCandidate candidate;
  final TextEditingController name;
  bool include = true;

  _FileRow(this.candidate)
      : name = TextEditingController(text: candidate.defaultName);
}

enum _FolderState { checking, checked, notConfigured, failed }

class _SharePointUploadDialogState extends State<SharePointUploadDialog> {
  late final TextEditingController _folder =
      TextEditingController(text: widget.initialFolder);
  late final List<_FileRow> _rows =
      widget.files.map((f) => _FileRow(f)).toList();

  _FolderState _folderState = _FolderState.checking;
  String? _checkedFolder;
  bool _folderExists = false;
  Set<String> _existingNames = {};
  String? _folderMessage;

  bool _uploading = false;
  String? _uploadError;

  @override
  void initState() {
    super.initState();
    _folder.addListener(() => setState(() {}));
    for (final _FileRow row in _rows) {
      row.name.addListener(() => setState(() {}));
    }
    _checkFolder();
  }

  @override
  void dispose() {
    _folder.dispose();
    for (final _FileRow row in _rows) {
      row.name.dispose();
    }
    super.dispose();
  }

  String get _currentFolder => SharePointPaths.normaliseFolder(_folder.text);

  bool get _folderConfirmed =>
      _folderState == _FolderState.checked && _checkedFolder == _currentFolder;

  Future<void> _checkFolder() async {
    final String folder = _currentFolder;
    final String? error = SharePointPaths.folderError(folder);
    if (error != null) {
      setState(() {
        _folderState = _FolderState.failed;
        _folderMessage = error;
      });
      return;
    }
    setState(() {
      _folderState = _FolderState.checking;
      _folderMessage = null;
    });
    try {
      final res = await context
          .read<ApiClient>()
          .get('/sharepoint/folder?path=${Uri.encodeQueryComponent(folder)}');
      if (!mounted) return;
      final Map<String, dynamic> body = _decode(res.body);
      if (res.statusCode == 200) {
        setState(() {
          _folderState = _FolderState.checked;
          _checkedFolder = folder;
          _folderExists = body['exists'] as bool? ?? false;
          _existingNames = ((body['fileNames'] as List?) ?? const [])
              .map((n) => (n as String).toLowerCase())
              .toSet();
        });
      } else {
        setState(() {
          _folderState = res.statusCode == 409
              ? _FolderState.notConfigured
              : _FolderState.failed;
          _folderMessage =
              body['error'] as String? ?? 'Could not check the folder (${res.statusCode})';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _folderState = _FolderState.failed;
        _folderMessage = 'Could not check the folder: $e';
      });
    }
  }

  /// Why the included files can't be uploaded as named, or null.
  String? _nameProblem(_FileRow row) {
    final String? error = SharePointPaths.pdfFileNameError(row.name.text);
    if (error != null) return error;
    final String lower = row.name.text.trim().toLowerCase();
    final int sameName = _rows
        .where((r) => r.include && r.name.text.trim().toLowerCase() == lower)
        .length;
    return sameName > 1 ? 'Another file has this name' : null;
  }

  bool get _canUpload =>
      !_uploading &&
      _folderConfirmed &&
      _rows.any((r) => r.include) &&
      _rows.where((r) => r.include).every((r) => _nameProblem(r) == null);

  Future<void> _upload() async {
    final List<_FileRow> included = _rows.where((r) => r.include).toList();
    setState(() {
      _uploading = true;
      _uploadError = null;
    });
    try {
      final String body = jsonEncode({
        'folder': _currentFolder,
        'files': [
          for (final _FileRow row in included)
            {
              'name': row.name.text.trim(),
              'contentBase64': base64Encode(row.candidate.bytes),
            },
        ],
      });
      final res = await context.read<ApiClient>().post('/sharepoint/upload', body);
      if (!mounted) return;
      final Map<String, dynamic> decoded = _decode(res.body);
      if (res.statusCode == 200) {
        Navigator.of(context).pop(SharePointUploadOutcome(
          folder: _currentFolder,
          folderWebUrl: decoded['folderWebUrl'] as String? ?? '',
          files: [
            for (final _FileRow row in included)
              (name: row.name.text.trim(), description: row.candidate.description),
          ],
        ));
        return;
      }
      setState(() {
        _uploading = false;
        _uploadError = res.statusCode == 413
            ? 'The files are too large to upload together.'
            : decoded['error'] as String? ?? 'Upload failed (${res.statusCode})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadError = 'Upload failed: $e';
      });
    }
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  static String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).ceil()} KB';

  @override
  Widget build(BuildContext context) {
    final bool notConfigured = _folderState == _FolderState.notConfigured;
    return AlertDialog(
      title: const Text('Upload to SharePoint'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: notConfigured
                ? [Text(_folderMessage ?? 'SharePoint upload is not configured.')]
                : [
                    _buildFolderField(),
                    const SizedBox(height: 8),
                    _buildFolderStatus(),
                    const SizedBox(height: 20),
                    Text('Files', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    for (final _FileRow row in _rows) _buildFileRow(row),
                    if (_uploadError != null) ...[
                      const SizedBox(height: 12),
                      Text(_uploadError!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                  ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _uploading ? null : () => Navigator.of(context).pop(),
          child: Text(notConfigured ? 'Close' : 'Skip'),
        ),
        if (!notConfigured)
          FilledButton.icon(
            onPressed: _canUpload ? _upload : null,
            icon: _uploading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.cloud_upload_outlined, size: 18),
            label: Text(_uploading ? 'Uploading…' : 'Upload'),
          ),
      ],
    );
  }

  Widget _buildFolderField() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _folder,
            enabled: !_uploading,
            decoration: const InputDecoration(
              labelText: 'Folder',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onSubmitted: (_) => _checkFolder(),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: _uploading || _folderState == _FolderState.checking
              ? null
              : _checkFolder,
          child: const Text('Check folder'),
        ),
      ],
    );
  }

  Widget _buildFolderStatus() {
    final ThemeData theme = Theme.of(context);
    final (IconData icon, Color color, String text) = switch (_folderState) {
      _FolderState.checking => (Icons.hourglass_empty, Colors.black54, 'Checking SharePoint…'),
      _FolderState.failed => (Icons.error_outline, theme.colorScheme.error,
          _folderMessage ?? 'Could not check the folder'),
      _FolderState.notConfigured => (Icons.error_outline, theme.colorScheme.error, ''),
      _FolderState.checked when !_folderConfirmed => (Icons.info_outline,
          Colors.orange.shade800, 'Folder changed — press Check folder to confirm it.'),
      _FolderState.checked when _folderExists => (Icons.check_circle_outline,
          Colors.green.shade700,
          'Folder exists (${_existingNames.length} file${_existingNames.length == 1 ? '' : 's'}).'),
      _FolderState.checked => (Icons.create_new_folder_outlined, Colors.green.shade700,
          'Folder doesn\'t exist yet — it will be created.'),
    };
    return Row(
      children: [
        if (_folderState == _FolderState.checking)
          const SizedBox(
              width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        else
          Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: color))),
      ],
    );
  }

  Widget _buildFileRow(_FileRow row) {
    final String? problem = row.include ? _nameProblem(row) : null;
    final bool replaces = row.include &&
        problem == null &&
        _folderConfirmed &&
        _existingNames.contains(row.name.text.trim().toLowerCase());
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: row.include,
            onChanged: _uploading ? null : (v) => setState(() => row.include = v ?? false),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: row.name,
              enabled: row.include && !_uploading,
              decoration: InputDecoration(
                labelText: '${row.candidate.description} · ${_size(row.candidate.bytes.length)}',
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: problem,
                helperText: replaces ? 'Replaces the existing file with this name' : null,
                helperStyle: TextStyle(color: Colors.orange.shade800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
